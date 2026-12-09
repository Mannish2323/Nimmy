"""Phase 10 Automation Scheduler, TOML Skill Loader, and SSRF-guarded MCP bridge."""

from .mcp_adapter import MCPDiscoveryError, MCPHttpClient, propose_mcp_tool_call
from .scheduler import AutomationEngine, automation_engine, compute_next_run
from .skills_loader import SkillManifest, SkillStep, execute_skill_manifest, parse_skill_toml

__all__ = [
    "AutomationEngine",
    "MCPDiscoveryError",
    "MCPHttpClient",
    "SkillManifest",
    "SkillStep",
    "automation_engine",
    "compute_next_run",
    "execute_skill_manifest",
    "parse_skill_toml",
    "propose_mcp_tool_call",
]
