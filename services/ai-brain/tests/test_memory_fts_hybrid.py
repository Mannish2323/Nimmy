"""Tests for SQLite FTS5 indexing, RRF hybrid retrieval, and document chunking."""

from __future__ import annotations

import pytest

from app.schemas import MemoryCategory, MemoryCreate, ProvenanceSource
from app.services.intelligence.chunking import ChunkConfig, chunk_text
from app.services.memory_vault import memory_vault, reciprocal_rank_fusion
from app.services.storage_store import nimmy_store


def test_fts5_stemming_delete_sync_and_user_isolation():
    m1 = memory_vault.add_memory(
        MemoryCreate(
            category=MemoryCategory.GOAL,
            content="Training for a half marathon in Bengaluru",
            tags=["fitness", "running"],
        ),
        user_id="fts-user-a",
    )
    memory_vault.add_memory(
        MemoryCreate(
            category=MemoryCategory.GOAL,
            content="User B marathon secret plan",
        ),
        user_id="fts-user-b",
    )

    # Porter stemmer matches "run" -> "running" and "marathons" -> "marathon"
    hits_a = memory_vault.search("run marathons", user_id="fts-user-a")
    assert any(h.id == m1.id for h in hits_a)
    assert all("User B" not in h.content for h in hits_a)

    # Delete trigger removes index entry cleanly
    assert memory_vault.delete(m1.id, user_id="fts-user-a") is True
    assert nimmy_store.search_memories_fts("fts-user-a", "marathon") == []
    assert memory_vault.search("marathon", user_id="fts-user-a") == []


def test_reciprocal_rank_fusion_merges_and_prioritizes_shared_hits():
    a = memory_vault.add_memory(
        MemoryCreate(category=MemoryCategory.KNOWLEDGE, content="Alpha architectural note"),
        user_id="rrf-user",
        allow_conflict_evolution=False,
    )
    b = memory_vault.add_memory(
        MemoryCreate(category=MemoryCategory.KNOWLEDGE, content="Beta roadmap item"),
        user_id="rrf-user",
        allow_conflict_evolution=False,
    )
    c = memory_vault.add_memory(
        MemoryCreate(category=MemoryCategory.KNOWLEDGE, content="Gamma sync check"),
        user_id="rrf-user",
        allow_conflict_evolution=False,
    )

    fused = reciprocal_rank_fusion([[a, b], [b, c]])
    assert fused[0].id == b.id
    assert {m.id for m in fused} == {a.id, b.id, c.id}


def test_chunk_text_and_ingest_document_respects_confirmation_gate():
    long_text = (
        "Paragraph one covers Nimmy voice architecture and local SQLite persistence.\n\n"
        + " ".join(f"word{i}" for i in range(45))
        + "\n\nFinal paragraph describes offline sync recovery."
    )
    chunks = chunk_text(
        long_text,
        source="arch_notes.md",
        config=ChunkConfig(chunk_size=20, chunk_overlap=4, min_chunk_size=5),
    )
    assert len(chunks) >= 3
    assert chunks[0].source == "arch_notes.md"
    assert [c.index for c in chunks] == list(range(len(chunks)))

    stored = memory_vault.ingest_document(
        long_text,
        user_id="doc-user",
        source_name="arch_notes.md",
        chunk_size=20,
        chunk_overlap=4,
    )
    assert len(stored) >= 3
    assert any("sync recovery" in m.content for m in memory_vault.search("offline sync", user_id="doc-user"))

    # Unconfirmed external document chunks cannot become permanent memory facts
    with pytest.raises(ValueError):
        memory_vault.ingest_document(
            "Unverified scraped rumor",
            user_id="doc-user",
            source_name="untrusted.txt",
            user_confirmed=False,
        )
