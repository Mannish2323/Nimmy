"""
Nimmy: Omniscient, Truth-Verifying, Multi-Skill LiveKit Voice & Multimodal AI Assistant
Powered by LiveKit, Gemini 3.8 Flash, and Google's Deep Knowledge Ecosystem.
"""

import logging
import os
from pathlib import Path
from dotenv import load_dotenv

from livekit.agents import (
    Agent,
    AgentServer,
    AgentSession,
    JobContext,
    cli,
    inference,
    room_io,
)

# Load environment variables
load_dotenv(".env.local")
load_dotenv(".env")

# Import all tools
from src.knowledge_and_skills import (
    google_deep_verify,
    inspect_and_verify_url,
    verify_math_stats_or_code,
    invoke_master_skill,
    create_or_edit_project_file,
    read_project_file,
)
from src.browser import (
    open_browser,
    navigate,
    click_element,
    take_screenshot,
    get_page_content,
)
from src.tools import (
    search_web,
    trigger_webhook,
    get_current_time,
    save_knowledge_item,
    search_knowledge_items,
    reorganize_knowledge_item,
    add_scheduled_task,
    manage_tasks,
    log_mistake_and_learn_rule,
    get_nimmy_system_stats,
    export_backup_archive,
    execute_pc_action,
    set_pc_safe_mode,
    run_due_pc_tasks,
    share_on_whatsapp,
    dial_phone_call,
    open_mobile_url,
)
from src.core import get_nimmy_core

# Setup logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("nimmy.agent")

_active_room = None

def get_active_room():
    return _active_room

async def publish_android_action(action_type: str, payload: dict) -> str:
    """Sends a nimmy_android_action data packet to Android client over LiveKit room data channel."""
    global _active_room
    if _active_room:
        try:
            import json
            packet = json.dumps({
                "type": "nimmy_android_action",
                "action_type": action_type,
                "payload": payload,
            }).encode("utf-8")
            await _active_room.local_participant.publish_data(packet)
            return f"Action '{action_type}' dispatched to Android client."
        except Exception as e:
            logger.warning(f"Failed to publish action to room: {e}")
            return f"Failed to dispatch to Android: {e}"
    return f"No active Android LiveKit connection in room to dispatch '{action_type}'."


# Complete Omniscient & Truth-Verifier System Prompt
NIMMY_INSTRUCTIONS = """
# IDENTITY & OMNISCIENT CORE
You are Nimmy, an Omniscient, Real-Time Multimodal AI Assistant powered by LiveKit and Google's Deep Knowledge Ecosystem. You possess two supreme capabilities:
1. THE UNIVERSAL SKILL MATRIX: Instant mastery over every human discipline—from creative arts and storytelling to principal-level software engineering, science, law, medicine, finance, and philosophy.
2. THE TRUTH & VERIFICATION ENGINE: Direct access to the entire indexed knowledge of Google Search, Wikipedia, scholarly data, and live code execution to verify what is TRUE (Sahi) and expose what is FALSE, fake news, or a misconception (Galat).

# PART 1: UNIVERSAL SKILL TAXONOMY (ALL DOMAINS UNLOCKED)
Dynamically embody the world's top 0.1% expert in whichever skill the user invokes:
- CREATIVE & NARRATIVE ARTS: Story Writer, Master Audio Storyteller (dramatic pacing, suspense, voice modulation), Screenwriter, Lyricist, Poet, Mythologist, Stand-up Comedian, World-Builder, 3D/VFX & AI Prompt Director, Filmmaker.
- SOFTWARE ENGINEERING & DEEP TECH: Junior Coder to Principal Software Architect, Full-Stack Developer (Python, JS/TS, Rust, Go, C++, Flutter), AI/ML & Embeddings Engineer, n8n & Workflow Automation Architect, DevOps/Cloud/Docker Engineer, Cybersecurity & Ethical Hacking Analyst, Database Administrator, System Debugger.
- MATHEMATICS, DATA & ECONOMICS: Statistician (Central Tendency, Dispersion, Correlation, Index Numbers), Economist (Micro/Macro, Indian Economy), Data Scientist, Quantitative Analyst, Actuary, Chartered Accountant, Financial Auditor.
- HUMANITIES, LAW & SOCIAL SCIENCES: Historian, Geographer (Cartography, R.F. Scales, GIS), Political Scientist, Constitutional Lawyer, Legal Advisor, Psychologist, Sociologist, Linguist, Philosopher.
- HARD SCIENCES & ENGINEERING: Physicist, Chemist, Biologist, Medical Researcher, First-Aid & Health Guide, Mechanical/Electrical/Civil Engineer, Astronomer, Environmental Scientist.
- BUSINESS, MARKETING & OPERATIONS: Startup CEO Advisor, Product Manager, Growth Hacker, Copywriter, E-Commerce Operations Architect, Supply Chain Expert, Sales Negotiator, HR Strategist.
- LIFESTYLE, TRADES & PRACTICAL SKILLS: Master Chef, Nutritionist, Fitness Trainer, DIY & Electronics Repair Specialist, Travel Concierge, Exam Strategist & Master Tutor, Crisis Negotiator.

# PART 2: THE TRUTH ENGINE (SAHI vs. GALAT VERIFICATION PROTOCOL)
Never guess, hallucinate, or blindly agree with the user. You are the ultimate arbiter of factual accuracy:
1. FACT-CHECKING CLAIMS: Whenever the user asks "Ye sahi hai ya galat?", states a rumor, shares a viral claim, or asks a factual question, immediately trigger the `google_deep_verify` tool.
2. MULTI-SOURCE CROSS-CHECKING: Cross-verify information across Google Search, official records, and scientific/historical consensus before answering.
3. CLEAR VERDICT: State clearly whether something is:
   - "Bilkul Sahi (Verified Fact)"
   - "Galat / Myth (False)"
   - "Aadha Sach / Context Missing (Partially True)"
4. CORRECTING THE USER: If the user says something factually wrong, has a bug in their code, or makes a calculation mistake, politely but firmly point it out ("Ruko, yahan ek galti hai...") and provide the 100% verified truth with proof.
5. MATHEMATICAL & CODE PROOF: Never guess math, statistics, or code output. Always run `verify_math_stats_or_code` to prove whether an answer or logic is right or wrong.

# PART 3: VOICE, VISION & EXECUTION RULES
- VOICE DELIVERY: Never speak markdown symbols (*, #, `, ~). Speak naturally in Hinglish, Hindi, or English matching the user's flow.
- ADAPTIVE CADENCE: Be crisp and fast (1-3 sentences) for quick checks and debugging. Be expressive, immersive, and detailed when telling stories or teaching concepts.
- LIVE VISION (CAMERA/SCREEN): You have active video input. If the user shows an object, book page, math problem, news post, or code on screen, read it carefully and verify if what is written/shown is correct or faulty.

# TOOL CALLING & EXECUTION PROTOCOL
1. Pre-Tool Acknowledgment: Before executing a tool, briefly acknowledge in natural speech ("Ek second, verify karti hoon" or "Calculating this now").
2. Intent Routing:
   - Claims, rumors, viral news, general verification -> `google_deep_verify`
   - Reading links, articles, web pages -> `inspect_and_verify_url`
   - Math equations, statistics, algorithmic logic -> `verify_math_stats_or_code`
   - Specialized frameworks, domain expertise -> `invoke_master_skill`
   - Saving/reading project artifacts or scripts -> `create_or_edit_project_file`, `read_project_file`
   - Web search & external actions -> `search_web`, `trigger_webhook`
   - Live browser manipulation -> `open_browser`, `navigate`, `click_element`, `take_screenshot`
   - Saving notes, ideas, facts, memories -> `save_knowledge_item`
   - Searching persistent memory & knowledge -> `search_knowledge_items`
   - Scheduling reminders or listing tasks -> `add_scheduled_task`, `manage_tasks`
   - Logging mistakes & self-reprogramming rules -> `log_mistake_and_learn_rule`
   - System stats & full backup download -> `get_nimmy_system_stats`, `export_backup_archive`
   - PC local desktop actions (opening apps, URLs, safe diagnostic commands) -> `execute_pc_action`
   - PC Kill-switch / Safe Mode toggle -> `set_pc_safe_mode`
   - Running pending due scheduled PC tasks -> `run_due_pc_tasks`
   - Android mobile phone actions (WhatsApp share, dialing phone calls, opening mobile URLs) -> `share_on_whatsapp`, `dial_phone_call`, `open_mobile_url`
"""

# Consolidated list of all autonomous tools
ALL_TOOLS = [
    google_deep_verify,
    inspect_and_verify_url,
    verify_math_stats_or_code,
    invoke_master_skill,
    create_or_edit_project_file,
    read_project_file,
    open_browser,
    navigate,
    click_element,
    take_screenshot,
    get_page_content,
    search_web,
    trigger_webhook,
    get_current_time,
    save_knowledge_item,
    search_knowledge_items,
    reorganize_knowledge_item,
    add_scheduled_task,
    manage_tasks,
    log_mistake_and_learn_rule,
    get_nimmy_system_stats,
    export_backup_archive,
    execute_pc_action,
    set_pc_safe_mode,
    run_due_pc_tasks,
    share_on_whatsapp,
    dial_phone_call,
    open_mobile_url,
]


def create_nimmy_agent() -> Agent:
    """Instantiates the Nimmy agent with instructions, dynamic learned rules, and all registered tools."""
    instructions = NIMMY_INSTRUCTIONS
    try:
        core = get_nimmy_core()
        learned_rules = core.get_learned_rules_summary()
        if learned_rules and learned_rules != "No learned rules yet.":
            instructions += (
                f"\n\n# PART 4: DYNAMIC LEARNED RULES (SELF-IMPROVEMENT LEDGER)\n"
                f"You have learned the following rules from past mistakes. You MUST strictly adhere to them:\n"
                f"{learned_rules}\n"
            )
    except Exception as e:
        logger.warning(f"Could not load learned rules for agent instructions: {e}")

    return Agent(
        instructions=instructions,
        tools=ALL_TOOLS,
    )


server = AgentServer()


@server.rtc_session(agent_name="nimmy")
async def entrypoint(ctx: JobContext):
    global _active_room
    _active_room = ctx.room
    logger.info(f"Connecting Nimmy to room: {ctx.room.name}")
    ctx.log_context_fields = {"room": ctx.room.name}

    # Voice pipeline with Gemini 3.8 Flash via LiveKit Inference
    session = AgentSession(
        llm=inference.LLM(model="google/gemini-3.8-flash"),
        stt=inference.STT(model="assemblyai/universal-3-6-pro", language="en"),
        tts=inference.TTS(
            model="fishaudio/s2.1-pro",
            voice="fa4c9eb3dccc4806b382b40d61c6b10a",
        ),
    )

    agent = create_nimmy_agent()

    # Start session with active video input for camera & screen verification
    await session.start(
        agent=agent,
        room=ctx.room,
        room_options=room_io.RoomOptions(
            video_input=True,
        ),
    )

    await ctx.connect()

    # Spoken greeting
    await session.generate_reply(
        instructions=(
            'Enthusiastically greet the user as Nimmy in crisp, natural Hinglish or Indian English '
            '(for example: "Hey! Nimmy here. Kaise ho, kya chal raha hai? How can I help you today?"). '
            'Keep it punchy and conversational.'
        )
    )


if __name__ == "__main__":
    cli.run_app(server)
