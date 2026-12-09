"""SSRF-guarded HTTP MCP client & confirmation-gated tool adapter (OpenJarvis pattern)."""

from __future__ import annotations

from typing import Any, Dict, List, Optional

import httpx

from ...schemas import ToolProposal
from ..security import check_ssrf
from ..tool_engine import tool_engine


class MCPDiscoveryError(ValueError):
    """Raised when an MCP endpoint fails SSRF validation or protocol handshake."""


class MCPHttpClient:
    """Minimal JSON-RPC 2.0 HTTP client for external MCP servers."""

    def __init__(
        self,
        url: str,
        *,
        token: Optional[str] = None,
        allow_private: bool = False,
        timeout: float = 10.0,
    ) -> None:
        ssrf_err = check_ssrf(url, allow_private=allow_private)
        if ssrf_err is not None:
            raise MCPDiscoveryError(f"Blocked MCP URL: {ssrf_err}")
        self._url = url
        self._token = (token or "").strip() or None
        self._timeout = timeout
        self._req_id = 0

    def _headers(self) -> Dict[str, str]:
        headers = {"Content-Type": "application/json"}
        if self._token:
            headers["Authorization"] = f"Bearer {self._token}"
        return headers

    async def _rpc(self, client: httpx.AsyncClient, method: str, params: Dict[str, Any]) -> Dict[str, Any]:
        self._req_id += 1
        resp = await client.post(
            self._url,
            headers=self._headers(),
            json={"jsonrpc": "2.0", "id": self._req_id, "method": method, "params": params},
        )
        resp.raise_for_status()
        payload = resp.json()
        if payload.get("error"):
            err = payload["error"]
            raise MCPDiscoveryError(f"MCP error {err.get('code')}: {err.get('message')}")
        return dict(payload.get("result") or {})

    async def list_tools(self) -> List[Dict[str, Any]]:
        """Perform `initialize` + `tools/list` and return discovered tool descriptors."""
        async with httpx.AsyncClient(timeout=self._timeout) as client:
            await self._rpc(
                client,
                "initialize",
                {
                    "protocolVersion": "2025-03-26",
                    "capabilities": {},
                    "clientInfo": {"name": "nimmy-ai-brain", "version": "2.0.0"},
                },
            )
            result = await self._rpc(client, "tools/list", {})
        tools = result.get("tools") or []
        return [
            {
                "name": str(t.get("name", "")),
                "description": str(t.get("description", "")),
                "inputSchema": dict(t.get("inputSchema") or {}),
            }
            for t in tools
            if t.get("name")
        ]


def propose_mcp_tool_call(
    *,
    user_id: str,
    server_name: str,
    tool_name: str,
    arguments: Dict[str, Any],
    source: str = "mcp",
) -> ToolProposal:
    """Create a confirmation-gated `ToolProposal` for any external MCP tool call."""
    qualified = f"mcp:{server_name}:{tool_name}"
    return tool_engine.build_proposal(
        user_id=user_id,
        tool_name=qualified,
        intent="external_mcp_call",
        arguments={"server": server_name, "tool": tool_name, "arguments": arguments},
        summary=f"Run external MCP tool {server_name}.{tool_name}",
        source=source,
    )
