"""Document chunking with configurable size and overlap, adapted from OpenJarvis."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional


@dataclass(slots=True)
class ChunkConfig:
    """Parameters controlling paragraph-aware text chunking."""

    chunk_size: int = 256
    chunk_overlap: int = 32
    min_chunk_size: int = 24

    def __post_init__(self) -> None:
        self.validate()

    def validate(self) -> None:
        if (
            isinstance(self.chunk_size, bool)
            or not isinstance(self.chunk_size, int)
            or self.chunk_size < 1
        ):
            raise ValueError("chunk_size must be an integer >= 1")
        if (
            isinstance(self.chunk_overlap, bool)
            or not isinstance(self.chunk_overlap, int)
            or self.chunk_overlap < 0
        ):
            raise ValueError("chunk_overlap must be an integer >= 0")


@dataclass(slots=True)
class Chunk:
    """A single chunk produced by the chunking pipeline."""

    content: str
    source: str = ""
    offset: int = 0
    index: int = 0
    metadata: Dict[str, Any] = field(default_factory=dict)


def chunk_text(
    text: str,
    *,
    source: str = "",
    config: Optional[ChunkConfig] = None,
) -> List[Chunk]:
    """Split *text* into bounded overlapping chunks respecting paragraph breaks."""
    cfg = config or ChunkConfig()
    cfg.validate()

    if not text or not text.strip():
        return []

    paragraphs = [p.strip() for p in text.split("\n\n") if p.strip()]
    chunks: List[Chunk] = []
    current_words: List[str] = []
    current_offset = 0
    chunk_start_offset = 0

    def _emit(consumed_offset: int) -> None:
        nonlocal current_words, chunk_start_offset
        if not current_words:
            return
        chunks.append(
            Chunk(
                content=" ".join(current_words),
                source=source,
                offset=chunk_start_offset,
                index=len(chunks),
            )
        )
        overlap = min(cfg.chunk_overlap, max(0, len(current_words) - 1))
        if overlap > 0:
            current_words = current_words[-overlap:]
            chunk_start_offset = max(0, consumed_offset - overlap)
        else:
            current_words = []
            chunk_start_offset = consumed_offset

    for para in paragraphs:
        words = para.split()
        if not words:
            continue
        if len(current_words) + len(words) <= cfg.chunk_size:
            if not current_words:
                chunk_start_offset = current_offset
            current_words.extend(words)
            current_offset += len(words)
            continue

        # Flush current buffer if substantial before starting large paragraph
        if len(current_words) >= cfg.min_chunk_size:
            _emit(current_offset)

        for word in words:
            if not current_words:
                chunk_start_offset = current_offset
            current_words.append(word)
            current_offset += 1
            if len(current_words) >= cfg.chunk_size:
                _emit(current_offset)

    if current_words:
        chunks.append(
            Chunk(
                content=" ".join(current_words),
                source=source,
                offset=chunk_start_offset,
                index=len(chunks),
            )
        )

    return chunks
