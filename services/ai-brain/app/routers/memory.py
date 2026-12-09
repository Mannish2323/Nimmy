"""
🟣 NIMMY AI Brain — Memory Router
===================================
"""

from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query

from ..schemas import MemoryCategory, MemoryCreate, MemoryItem, MemoryUpdate
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.memory_vault import memory_vault

router = APIRouter()


@router.post("", response_model=MemoryItem)
async def create_memory(
    item: MemoryCreate,
    auth: AuthContext = Depends(resolve_auth_context),
) -> MemoryItem:
    """Store a new user-scoped semantic memory node in the vault."""
    try:
        return memory_vault.add_memory(item, user_id=auth.user_id)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.get("", response_model=List[MemoryItem])
async def get_memories(
    query: Optional[str] = Query(None, description="Search query for semantic similarity"),
    category: Optional[str] = Query(None, description="Filter by category"),
    limit: int = Query(20, ge=1, le=100),
    auth: AuthContext = Depends(resolve_auth_context),
) -> List[MemoryItem]:
    """List or search user-scoped memory nodes in the semantic vault."""
    cat = MemoryCategory(category) if category in {c.value for c in MemoryCategory} else None
    if query:
        return memory_vault.search(query=query, limit=limit, category=cat, user_id=auth.user_id)
    return memory_vault.list_all(
        limit=limit,
        user_id=auth.user_id,
        category=cat.value if cat else None,
    )


@router.patch("/{memory_id}", response_model=MemoryItem)
async def update_memory(
    memory_id: str,
    patch: MemoryUpdate,
    auth: AuthContext = Depends(resolve_auth_context),
) -> MemoryItem:
    """Update a user-scoped memory node preserving version history."""
    updated = memory_vault.update_memory(memory_id, patch, user_id=auth.user_id)
    if not updated:
        raise HTTPException(status_code=404, detail="Memory node not found")
    return updated


@router.delete("/{memory_id}")
async def delete_memory(
    memory_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
):
    """Delete a user-scoped memory node by ID."""
    deleted = memory_vault.delete(memory_id, user_id=auth.user_id)
    if not deleted:
        raise HTTPException(status_code=404, detail="Memory node not found")
    return {"status": "success", "deleted_id": memory_id}
