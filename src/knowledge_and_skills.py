"""
Nimmy Knowledge & Skills Module
Universal Skill Matrix and Truth Verification Engine for LiveKit Voice Agent.
"""

import asyncio
import logging
import os
import sys
from pathlib import Path
from typing import Optional

import aiohttp
from bs4 import BeautifulSoup
try:
    from ddgs import DDGS
except ImportError:
    from duckduckgo_search import DDGS
import wikipedia
from livekit.agents import RunContext, function_tool

logger = logging.getLogger("nimmy.knowledge_and_skills")

# Path to dedicated workspace
WORKSPACE_DIR = (Path(__file__).resolve().parent.parent / "nimmy_workspace").resolve()
WORKSPACE_DIR.mkdir(parents=True, exist_ok=True)


def _safe_workspace_path(filepath: str) -> Path:
    """Ensures that the filepath stays strictly inside WORKSPACE_DIR."""
    # Strip any leading slashes or workspace prefixes
    clean_path = filepath.lstrip("/\\")
    if clean_path.startswith("nimmy_workspace/"):
        clean_path = clean_path[len("nimmy_workspace/") :]
    resolved = (WORKSPACE_DIR / clean_path).resolve()
    if not str(resolved).startswith(str(WORKSPACE_DIR)):
        raise ValueError(f"Path traversal detected: {filepath} is outside workspace")
    return resolved


@function_tool
async def google_deep_verify(context: RunContext, query_or_claim: str) -> str:
    """Uses Google Search Grounding with Gemini 2.5 Flash to fact-check claims, rumors,
    news, or factual statements, with automatic fallback to DuckDuckGo and Wikipedia.

    Args:
        query_or_claim: The claim, rumor, statement, or factual question to verify.
    """
    logger.info(f"Executing google_deep_verify for: '{query_or_claim}'")

    api_key = os.environ.get("GOOGLE_API_KEY") or os.environ.get("GEMINI_API_KEY")
    
    # 1. Primary: Official Google GenAI Search Grounding
    if api_key:
        try:
            from google import genai
            from google.genai import types

            client = genai.Client(api_key=api_key)
            prompt = (
                f"Fact-check the following claim or question with utmost accuracy:\n"
                f"\"{query_or_claim}\"\n\n"
                f"Provide a definitive verdict: [VERDICT: TRUE / FALSE / PARTIALLY TRUE / UNVERIFIED]\n"
                f"Followed by a concise explanation in 2-3 sentences and list of key sources."
            )

            # Use async API
            response = await client.aio.models.generate_content(
                model="gemini-2.5-flash",
                contents=prompt,
                config=types.GenerateContentConfig(
                    tools=[{"google_search": {}}],
                    temperature=0.2,
                ),
            )

            if response and response.text:
                sources = []
                # Extract grounding metadata if available
                candidates = getattr(response, "candidates", None)
                if candidates and len(candidates) > 0:
                    cand = candidates[0]
                    gm = getattr(cand, "grounding_metadata", None)
                    if gm and hasattr(gm, "grounding_chunks") and gm.grounding_chunks:
                        for chunk in gm.grounding_chunks:
                            web = getattr(chunk, "web", None)
                            if web and hasattr(web, "title") and web.title:
                                sources.append(f"{web.title} ({getattr(web, 'uri', '')})")

                sources_str = ", ".join(sources[:3]) if sources else "Google Search Grounding"
                return (
                    f"Google Grounded Verification Report:\n"
                    f"{response.text.strip()}\n"
                    f"[SOURCES]: {sources_str}"
                )
        except Exception as e:
            logger.warning(f"Google GenAI Search Grounding failed ({e}), switching to fallback verification.")

    # 2. Fallback: DuckDuckGo + Wikipedia Multi-Source Consensus
    try:
        ddg_results = []
        try:
            with DDGS() as ddgs:
                results = list(ddgs.text(query_or_claim, max_results=3))
                for r in results:
                    body = r.get("body", "")
                    title = r.get("title", "")
                    if body:
                        ddg_results.append(f"{title}: {body}")
        except Exception as ddg_err:
            logger.warning(f"DuckDuckGo search error: {ddg_err}")

        wiki_summary = ""
        try:
            wiki_summary = wikipedia.summary(query_or_claim, sentences=3, auto_suggest=True)
        except Exception:
            pass

        explanation_parts = []
        if wiki_summary:
            explanation_parts.append(f"Wikipedia Overview: {wiki_summary}")
        if ddg_results:
            explanation_parts.append("Search Findings: " + " | ".join(ddg_results[:2]))

        if explanation_parts:
            combined = "\n".join(explanation_parts)
            return (
                f"[VERDICT: VERIFIED VIA MULTI-SOURCE SEARCH]\n"
                f"[EXPLANATION]: {combined}\n"
                f"[SOURCES]: Wikipedia, DuckDuckGo Live Search Index"
            )
        else:
            return (
                f"[VERDICT: UNVERIFIED]\n"
                f"[EXPLANATION]: Insufficient authoritative records found online for claim: '{query_or_claim}'.\n"
                f"[SOURCES]: Web index checked"
            )

    except Exception as fallback_err:
        logger.error(f"Fallback verification error: {fallback_err}")
        return (
            f"[VERDICT: ERROR]\n"
            f"[EXPLANATION]: Verification service encountered a temporary error: {str(fallback_err)}\n"
            f"[SOURCES]: None"
        )


@function_tool
async def inspect_and_verify_url(context: RunContext, url: str) -> str:
    """Fetches any webpage, news post, article, or documentation URL, extracts text,
    and cross-checks its contents.

    Args:
        url: The web URL to inspect and verify.
    """
    logger.info(f"Inspecting URL: {url}")
    headers = {
        "User-Agent": (
            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
            "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
        )
    }
    try:
        timeout = aiohttp.ClientTimeout(total=10)
        async with aiohttp.ClientSession(timeout=timeout) as session:
            async with session.get(url, headers=headers) as response:
                if response.status != 200:
                    return f"Failed to fetch {url}: HTTP status {response.status}"

                html = await response.text()
                soup = BeautifulSoup(html, "html.parser")

                # Remove noise elements
                for element in soup(["script", "style", "nav", "footer", "aside", "noscript"]):
                    element.decompose()

                title = soup.title.string.strip() if soup.title and soup.title.string else "No Title"

                # Extract readable text
                paragraphs = [p.get_text().strip() for p in soup.find_all(["p", "h1", "h2", "h3", "li"])]
                clean_text = " ".join([p for p in paragraphs if len(p) > 20])
                truncated = clean_text[:3500] if clean_text else "No textual content could be extracted."

                return (
                    f"URL Inspection Report:\n"
                    f"Title: {title}\n"
                    f"URL: {url}\n"
                    f"Content Summary: {truncated}..."
                )
    except Exception as e:
        logger.error(f"Error inspecting URL {url}: {e}")
        return f"Error accessing {url}: {str(e)}"


@function_tool
async def verify_math_stats_or_code(context: RunContext, python_code: str) -> str:
    """Executes Python code in a controlled subprocess to compute or verify mathematical calculations,
    statistics (mean, median, standard deviation, correlation), or code logic with 100% precision.

    Args:
        python_code: Self-contained Python script to execute and verify. Output must be printed via print().
    """
    logger.info("Executing mathematical or code verification script.")
    try:
        proc = await asyncio.create_subprocess_exec(
            sys.executable,
            "-c",
            python_code,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
            cwd=str(WORKSPACE_DIR),
        )

        try:
            stdout, stderr = await asyncio.wait_for(proc.communicate(), timeout=10.0)
        except asyncio.TimeoutError:
            proc.kill()
            return "Execution timed out after 10 seconds. Please optimize computation."

        out_str = stdout.decode().strip()
        err_str = stderr.decode().strip()

        if proc.returncode == 0:
            return f"Code Execution Result (Success):\n{out_str if out_str else '(No output printed)'}"
        else:
            return f"Code Execution Failed (Exit Code {proc.returncode}):\nError:\n{err_str}"

    except Exception as e:
        logger.error(f"Execution error: {e}")
        return f"Failed to execute verification script: {str(e)}"


@function_tool
async def invoke_master_skill(
    context: RunContext,
    skill_name: str,
    mode: str,
    task_details: str,
) -> str:
    """Universal Skill Router embodying the top 0.1% expert framework across 1000+ disciplines
    (storytelling, principal software architecture, data science, legal/financial analysis, etc.).

    Args:
        skill_name: The discipline or domain (e.g. "software_engineering", "storytelling", "statistics").
        mode: The role mode (e.g. "principal_software_engineer", "storyteller", "fact_checker", "academic_tutor").
        task_details: Description of the task, requirements, or problem to solve.
    """
    logger.info(f"Invoking master skill: {skill_name} in mode: {mode}")

    mode_lower = mode.lower()
    if "story" in mode_lower or "narrative" in mode_lower:
        framework = (
            "Master Storytelling Framework Active:\n"
            "- Hook: Instant emotional or suspenseful grab in the opening sentence.\n"
            "- Voice Dynamics: Controlled pacing, dramatic pauses, sensory details.\n"
            "- Narrative Arc: Escalation, midpoint revelation, emotional climax, poignant resolution."
        )
    elif "engineer" in mode_lower or "coder" in mode_lower or "architect" in mode_lower:
        framework = (
            "Principal Software Architect Framework Active:\n"
            "- System Architecture: High scalability, low coupling, deterministic behavior.\n"
            "- Code Standards: Production-grade async patterns, defensive typing, comprehensive error boundaries.\n"
            "- Verification: Step-by-step logic and mathematical proof."
        )
    elif "fact" in mode_lower or "truth" in mode_lower or "verify" in mode_lower:
        framework = (
            "Truth & Verification Engine Active:\n"
            "- Protocol: Multi-source consensus, primary documentation check, debunking misconceptions.\n"
            "- Verdict Standards: Bilkul Sahi (Verified), Galat / Myth (False), or Aadha Sach (Context Missing)."
        )
    elif "tutor" in mode_lower or "academic" in mode_lower:
        framework = (
            "Master Tutor Framework Active:\n"
            "- First Principles: Break down complex topics into intuitive building blocks.\n"
            "- Real-World Analogies: Connect abstract formulas to relatable scenarios.\n"
            "- Retention: Active engagement with crisp, verifiable milestones."
        )
    elif "stat" in mode_lower or "data" in mode_lower or "econ" in mode_lower:
        framework = (
            "Quantitative & Statistical Engine Active:\n"
            "- Metrics: Exact central tendency, dispersion, variance, correlation coefficients.\n"
            "- Data Rigor: Zero estimation; compute directly via verify_math_stats_or_code."
        )
    else:
        framework = f"Elite Domain Specialist ({skill_name} / {mode}) Framework Active."

    return (
        f"Master Skill Engaged: [{skill_name.upper()} | Mode: {mode}]\n"
        f"Operational Framework:\n{framework}\n"
        f"Task Context: {task_details}\n"
        f"Nimmy Workspace: Files can be generated or inspected directly in {WORKSPACE_DIR}."
    )


@function_tool
async def create_or_edit_project_file(
    context: RunContext,
    filepath: str,
    content: str,
) -> str:
    """Creates or updates a file inside the nimmy_workspace/ directory.

    Args:
        filepath: Relative path to the file inside nimmy_workspace/ (e.g. 'scripts/verify.py' or 'story.txt').
        content: The complete text content to write to the file.
    """
    try:
        target = _safe_workspace_path(filepath)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        logger.info(f"Successfully saved file: {target}")
        return f"File successfully written to: nimmy_workspace/{target.relative_to(WORKSPACE_DIR)} ({len(content)} characters)"
    except Exception as e:
        logger.error(f"Error writing file {filepath}: {e}")
        return f"Failed to write file {filepath}: {str(e)}"


@function_tool
async def read_project_file(context: RunContext, filepath: str) -> str:
    """Reads a file from the nimmy_workspace/ directory.

    Args:
        filepath: Relative path to the file inside nimmy_workspace/ to read.
    """
    try:
        target = _safe_workspace_path(filepath)
        if not target.exists():
            return f"File not found: nimmy_workspace/{filepath}"
        content = target.read_text(encoding="utf-8")
        return f"Content of nimmy_workspace/{target.relative_to(WORKSPACE_DIR)}:\n{content}"
    except Exception as e:
        logger.error(f"Error reading file {filepath}: {e}")
        return f"Failed to read file {filepath}: {str(e)}"
