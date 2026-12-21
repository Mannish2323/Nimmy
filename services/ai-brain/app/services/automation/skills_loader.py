"""TOML skill manifest loader & controlled executor adapted from OpenJarvis."""

from __future__ import annotations

import json
import tomllib
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional

from ...schemas import ToolProposal
from ..security import injection_scanner
from ..tool_engine import ToolEngine, requires_confirmation, tool_engine


@dataclass(slots=True)
class SkillStep:
    """Single step inside an OpenJarvis-compatible TOML skill manifest."""

    tool_name: str
    arguments_template: str = "{}"
    output_key: str = ""


@dataclass(slots=True)
class SkillManifest:
    """Parsed skill manifest."""

    name: str
    version: str = "0.1.0"
    description: str = ""
    author: str = ""
    steps: List[SkillStep] = field(default_factory=list)
    tags: List[str] = field(default_factory=list)


def parse_skill_toml(toml_text: str) -> SkillManifest:
    """Parse and security-scan an OpenJarvis-format TOML skill manifest."""
    data = tomllib.loads(toml_text)
    skill = data.get("skill")
    if not isinstance(skill, dict) or not str(skill.get("name", "")).strip():
        raise ValueError("Invalid skill manifest: missing [skill].name")

    desc = str(skill.get("description", ""))
    if not injection_scanner.scan(desc).is_clean:
        raise ValueError("Skill description flagged by prompt-injection scanner")

    steps: List[SkillStep] = []
    for raw_step in skill.get("steps", []):
        if not isinstance(raw_step, dict):
            continue
        tool_name = str(raw_step.get("tool_name", "")).strip()
        if not tool_name:
            raise ValueError("Skill step missing tool_name")
        tmpl = str(raw_step.get("arguments_template", "{}"))
        if not injection_scanner.scan(tmpl).is_clean:
            raise ValueError(f"Skill step '{tool_name}' template flagged by security scanner")
        steps.append(
            SkillStep(
                tool_name=tool_name,
                arguments_template=tmpl,
                output_key=str(raw_step.get("output_key", "")).strip(),
            )
        )

    return SkillManifest(
        name=str(skill["name"]).strip(),
        version=str(skill.get("version", "0.1.0")),
        description=desc,
        author=str(skill.get("author", "")),
        steps=steps,
        tags=[str(t) for t in skill.get("tags", [])],
    )


def _render_args(template: str, variables: Dict[str, Any]) -> Dict[str, Any]:
    # The documented/default empty JSON object is a literal, not an unnamed
    # positional str.format field. Existing escaped templates still work.
    if template.strip() == "{}":
        return {}
    safe_vars = {k: str(v) for k, v in variables.items()}
    try:
        rendered = template.format(**safe_vars)
    except KeyError as exc:
        raise ValueError(f"Missing variable {exc} for skill template") from exc
    except (IndexError, ValueError) as exc:
        raise ValueError("Invalid skill argument template; use named variables and escaped JSON braces") from exc
    parsed = json.loads(rendered)
    if not isinstance(parsed, dict):
        raise ValueError("Skill arguments_template must render to a JSON object")
    return parsed


def execute_skill_manifest(
    manifest: SkillManifest,
    variables: Optional[Dict[str, Any]] = None,
    *,
    user_id: str,
    source: str = "skill",
    executor: Optional[ToolEngine] = None,
) -> Dict[str, Any]:
    """Run read-only steps immediately and convert mutations into `ToolProposal`s."""
    executor = executor or tool_engine
    env: Dict[str, Any] = dict(variables or {})
    outputs: Dict[str, Any] = {}
    proposals: List[ToolProposal] = []

    deferred_steps = []
    for index, step in enumerate(manifest.steps):
        args = _render_args(step.arguments_template, env)
        if not requires_confirmation(step.tool_name):
            result = executor.execute_read_only(
                user_id=user_id,
                tool_name=step.tool_name,
                arguments=args,
            )
            key = step.output_key or step.tool_name
            outputs[key] = result
            env[key] = json.dumps(result, default=str)
        else:
            proposal = executor.build_proposal(
                user_id=user_id,
                tool_name=step.tool_name,
                intent=f"skill:{manifest.name}",
                arguments=args,
                summary=f"[{manifest.name}] {step.tool_name}({args})",
                source=source,
            )
            proposals.append(proposal)
            deferred_steps = [s.tool_name for s in manifest.steps[index + 1:]]
            break

    return {
        "skill": manifest.name,
        "outputs": outputs,
        "tool_proposals": [p.model_dump() for p in proposals],
        "requires_confirmation": len(proposals) > 0,
        "deferred_steps": deferred_steps,
        "continuation": "manual_review_required" if proposals else "finished_reads",
    }
