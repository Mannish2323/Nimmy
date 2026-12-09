"""
🟣 NIMMY AI Brain — Persistent Semantic Memory Vault
=====================================================
User-scoped persistent memory vault backed by `nimmy_store`.
Combines word-token Jaccard/BM25-style overlap with character 3-gram cosine
similarity so multilingual (English/Hinglish) and minor spelling variants
retrieve accurately, while enforcing deterministic confidence tiers and
conflict version history.
"""

from __future__ import annotations

import math
import re
import uuid
from collections import Counter
from datetime import datetime, timezone
from typing import Dict, List, Optional

from ..schemas import (
    ConfidenceTier,
    MemoryCategory,
    MemoryCreate,
    MemoryItem,
    MemoryStatus,
    MemoryUpdate,
    ProvenanceSource,
)
from .intelligence.chunking import ChunkConfig, chunk_text
from .intelligence.confidence_engine import confidence_engine
from .intelligence.conflict_resolver import conflict_resolver
from .security import injection_scanner, redact_sensitive_text
from .storage_store import NimmyStore, nimmy_store


def reciprocal_rank_fusion(
    ranked_lists: List[List[MemoryItem]],
    *,
    k: int = 60,
    weights: Optional[List[float]] = None,
) -> List[MemoryItem]:
    """Fuse ranked MemoryItem lists via Reciprocal Rank Fusion (OpenJarvis pattern)."""
    if not ranked_lists:
        return []
    if weights is None:
        weights = [1.0] * len(ranked_lists)

    scores: Dict[str, float] = {}
    items_by_id: Dict[str, MemoryItem] = {}
    for weight, items in zip(weights, ranked_lists):
        for rank, mem in enumerate(items):
            scores[mem.id] = scores.get(mem.id, 0.0) + (weight / (k + rank + 1))
            if mem.id not in items_by_id:
                items_by_id[mem.id] = mem

    ordered_ids = sorted(scores.keys(), key=lambda mid: scores[mid], reverse=True)
    return [items_by_id[mid] for mid in ordered_ids]

_STOP_WORDS = {
    "the", "a", "an", "is", "in", "at", "of", "on", "and", "to", "with", "for",
    "my", "me", "i", "that", "this", "it", "be", "are", "was", "hai", "ka", "ki",
    "ke", "ko", "mein", "se", "aur", "kya", "ho",
}


class SemanticMemoryVault:
    def __init__(self, store: Optional[NimmyStore] = None) -> None:
        self._store = store if store is not None else NimmyStore(":memory:")

    def _tokenize(self, text: str) -> set[str]:
        words = re.findall(r"\b\w+\b", text.lower())
        return {w for w in words if w not in _STOP_WORDS and len(w) > 1}

    def _char_trigrams(self, text: str) -> Counter[str]:
        cleaned = re.sub(r"\s+", " ", text.lower()).strip()
        if len(cleaned) < 3:
            return Counter({cleaned: 1}) if cleaned else Counter()
        padded = f" {cleaned} "
        return Counter(padded[i : i + 3] for i in range(len(padded) - 2))

    def _cosine_trigram(self, a: str, b: str) -> float:
        va = self._char_trigrams(a)
        vb = self._char_trigrams(b)
        if not va or not vb:
            return 0.0
        dot = sum(va[k] * vb[k] for k in va.keys() & vb.keys())
        norm_a = math.sqrt(sum(v * v for v in va.values()))
        norm_b = math.sqrt(sum(v * v for v in vb.values()))
        if norm_a == 0.0 or norm_b == 0.0:
            return 0.0
        return dot / (norm_a * norm_b)

    def _compute_similarity(self, query: str, document: str, confidence: float = 0.9) -> float:
        q_lower = query.lower().strip()
        d_lower = document.lower()
        q_tokens = self._tokenize(q_lower)
        d_tokens = self._tokenize(d_lower)

        token_score = 0.0
        if q_tokens and d_tokens:
            overlap = q_tokens & d_tokens
            union = q_tokens | d_tokens
            jaccard = len(overlap) / len(union)
            coverage = len(overlap) / len(q_tokens)
            token_score = 0.55 * coverage + 0.45 * jaccard

        trigram_score = self._cosine_trigram(q_lower, d_lower)
        substring_boost = 0.25 if (len(q_lower) >= 3 and q_lower in d_lower) else 0.0
        confidence_factor = 0.85 + 0.15 * max(0.0, min(1.0, confidence))

        combined = (0.55 * token_score + 0.35 * trigram_score + substring_boost) * confidence_factor
        return min(1.0, combined)

    def _dict_to_item(self, data: Dict) -> MemoryItem:
        return MemoryItem(
            id=data["id"],
            user_id=data.get("user_id"),
            request_id=data.get("request_id"),
            category=MemoryCategory(data["category"]),
            content=data["content"],
            previous_value=data.get("previous_value"),
            confidence=float(data.get("confidence", 0.95)),
            confidence_tier=ConfidenceTier(data.get("confidence_tier", "high")),
            source_type=ProvenanceSource(data.get("source_type", "user_explicit")),
            source_name=data.get("source_name"),
            source_url=data.get("source_url"),
            user_confirmed=bool(data.get("user_confirmed", True)),
            status=MemoryStatus(data.get("status", "active")),
            tags=data.get("tags", []),
            version_history=data.get("version_history", []),
            created_at=data["created_at"],
            updated_at=data.get("updated_at"),
        )

    def add_memory(
        self,
        item: MemoryCreate,
        *,
        user_id: str = "local-default",
        allow_conflict_evolution: bool = True,
    ) -> MemoryItem:
        req_id = item.request_id
        if req_id:
            existing_req = self._store.find_memory_by_request_id(user_id, req_id)
            if existing_req:
                return self._dict_to_item(existing_req)

        if item.confidence is not None:
            score = max(0.0, min(1.0, float(item.confidence)))
            tier = (
                ConfidenceTier.VERY_HIGH
                if score >= 0.99
                else ConfidenceTier.HIGH
                if score >= 0.90
                else ConfidenceTier.MEDIUM
                if score >= 0.70
                else ConfidenceTier.INFERENCE
            )
        else:
            score, tier = confidence_engine.evaluate(
                source=item.source_type,
                is_user_confirmed=item.user_confirmed,
            )

        # Prevent silent fact storage for unconfirmed AI inferences
        if not item.user_confirmed and not confidence_engine.can_store_as_fact(score, tier):
            raise ValueError(
                "AI inference cannot be stored as permanent fact without user confirmation."
            )

        now_iso = datetime.now(timezone.utc).isoformat()
        if allow_conflict_evolution:
            existing_in_cat = self._store.list_memories(
                user_id, limit=25, category=item.category.value
            )
            for candidate_dict in existing_in_cat:
                candidate = self._dict_to_item(candidate_dict)
                # Evolve only when high token overlap suggests an update of the same subject
                sim = self._compute_similarity(item.content, candidate.content, candidate.confidence)
                if sim >= 0.45 and candidate.content.lower().strip() != item.content.lower().strip():
                    resolution = conflict_resolver.resolve_instruction_vs_memory(
                        current_instruction=item.content,
                        candidate_memory=candidate,
                    )
                    if resolution.conflict_detected:
                        conflict_resolver.evolve_memory(
                            candidate,
                            item.content,
                            new_source_name=item.source_name or "User update",
                        )
                        candidate.updated_at = now_iso
                        self._store.upsert_memory(
                            {
                                **candidate.model_dump(),
                                "user_id": user_id,
                                "category": candidate.category.value,
                                "confidence_tier": candidate.confidence_tier.value,
                                "source_type": candidate.source_type.value,
                                "status": candidate.status.value,
                            }
                        )
                        return candidate

        new_id = f"mem-{uuid.uuid4()}"
        record = {
            "id": new_id,
            "user_id": user_id,
            "request_id": req_id,
            "category": item.category.value,
            "content": item.content.strip(),
            "previous_value": None,
            "confidence": score,
            "confidence_tier": tier.value,
            "source_type": item.source_type.value,
            "source_name": item.source_name or "Direct Input",
            "source_url": item.source_url,
            "user_confirmed": item.user_confirmed,
            "status": MemoryStatus.ACTIVE.value,
            "tags": item.tags,
            "version_history": [],
            "created_at": now_iso,
            "updated_at": now_iso,
        }
        self._store.upsert_memory(record)
        return self._dict_to_item(record)

    def update_memory(
        self,
        memory_id: str,
        patch: MemoryUpdate,
        *,
        user_id: str = "local-default",
    ) -> Optional[MemoryItem]:
        existing = self._store.get_memory(user_id, memory_id)
        if not existing:
            return None
        mem = self._dict_to_item(existing)
        now_iso = datetime.now(timezone.utc).isoformat()

        if patch.content is not None and patch.content.strip() and patch.content.strip() != mem.content:
            conflict_resolver.evolve_memory(
                mem,
                patch.content.strip(),
                new_source_name="User edit",
            )
        if patch.category is not None:
            mem.category = patch.category
        if patch.tags is not None:
            mem.tags = patch.tags
        if patch.user_confirmed is not None:
            mem.user_confirmed = patch.user_confirmed
            if patch.user_confirmed:
                mem.confidence = max(mem.confidence, 0.95)
                mem.confidence_tier = ConfidenceTier.HIGH
        if patch.status is not None:
            mem.status = patch.status
        mem.updated_at = now_iso

        self._store.upsert_memory(
            {
                **mem.model_dump(),
                "user_id": user_id,
                "category": mem.category.value,
                "confidence_tier": mem.confidence_tier.value,
                "source_type": mem.source_type.value,
                "status": mem.status.value,
            }
        )
        return mem

    def search(
        self,
        query: str,
        limit: int = 5,
        category: Optional[MemoryCategory] = None,
        *,
        user_id: str = "local-default",
    ) -> List[MemoryItem]:
        cat_val = category.value if isinstance(category, MemoryCategory) else category
        # 1. Sparse FTS5 BM25 retrieval (with automatic prefix/porter stemming)
        fts_rows = self._store.search_memories_fts(
            user_id, query, limit=max(limit * 4, 20), category=cat_val
        )
        fts_items = [self._dict_to_item(r) for r in fts_rows]

        # 2. Token + char-trigram similarity ranking (catches Hinglish/fuzzy variants)
        rows = self._store.list_memories(user_id, limit=250, category=cat_val)
        scored: list[tuple[float, MemoryItem]] = []
        for r in rows:
            mem = self._dict_to_item(r)
            doc = f"{mem.category.value} {mem.content} {' '.join(mem.tags)}"
            score = self._compute_similarity(query, doc, mem.confidence)
            if score >= 0.12:
                scored.append((score, mem))
        scored.sort(key=lambda x: x[0], reverse=True)
        fuzzy_items = [m for _s, m in scored[: max(limit * 4, 20)]]

        if fts_items and fuzzy_items:
            fused = reciprocal_rank_fusion([fts_items, fuzzy_items], weights=[1.1, 1.0])
            return fused[:limit]
        return (fts_items or fuzzy_items)[:limit]

    def ingest_document(
        self,
        text: str,
        *,
        user_id: str = "local-default",
        category: MemoryCategory = MemoryCategory.KNOWLEDGE,
        source_name: str = "Document",
        chunk_size: int = 256,
        chunk_overlap: int = 32,
        user_confirmed: bool = True,
    ) -> List[MemoryItem]:
        """Chunk a long document/note and store chunks into the user's memory vault."""
        if not user_confirmed:
            raise ValueError(
                "Document ingestion into permanent memory requires user confirmation."
            )
        clean_text = redact_sensitive_text(text)
        chunks = chunk_text(
            clean_text,
            source=source_name,
            config=ChunkConfig(chunk_size=chunk_size, chunk_overlap=chunk_overlap),
        )
        stored: List[MemoryItem] = []
        for chunk in chunks:
            if not injection_scanner.scan(chunk.content).is_clean:
                raise ValueError(
                    "Document chunk flagged by prompt-injection scanner and quarantined."
                )
            item = MemoryCreate(
                category=category,
                content=chunk.content,
                source_type=ProvenanceSource.USER_EXPLICIT,
                source_name=f"{source_name}#chunk-{chunk.index}",
                user_confirmed=True,
                tags=["document_chunk", source_name.lower().replace(" ", "_")],
            )
            stored.append(
                self.add_memory(item, user_id=user_id, allow_conflict_evolution=False)
            )
        return stored

    def list_all(
        self,
        limit: int = 50,
        include_superseded: bool = False,
        *,
        user_id: str = "local-default",
        category: Optional[str] = None,
    ) -> List[MemoryItem]:
        rows = self._store.list_memories(
            user_id,
            limit=limit,
            include_superseded=include_superseded,
            category=category,
        )
        return [self._dict_to_item(r) for r in rows]

    def delete(self, memory_id: str, *, user_id: str = "local-default") -> bool:
        return self._store.delete_memory(user_id, memory_id)


memory_vault = SemanticMemoryVault(store=nimmy_store)
