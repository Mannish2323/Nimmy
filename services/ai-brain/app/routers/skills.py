"""
Nimmy AI Brain — Skills Router
================================
New AI capabilities: day planning, daily briefing, smart suggestions, mood detection.
All logic is deterministic and heuristic so it works offline without external API requirements.
"""

from __future__ import annotations
import random
from datetime import datetime
from typing import List, Optional
from fastapi import APIRouter
from pydantic import BaseModel, Field

router = APIRouter()

# ── Schemas ──────────────────────────────────────────────────────────────────

class PlanDayRequest(BaseModel):
    user_id: str = "local-user"
    date: Optional[str] = None  # YYYY-MM-DD or None for today
    tasks: List[dict] = []
    reminders: List[dict] = []
    events: List[dict] = []

class DayBlock(BaseModel):
    time: str
    type: str  # task | reminder | event | break
    title: str
    priority: str = "medium"

class PlanDayResponse(BaseModel):
    date: str
    blocks: List[DayBlock]
    summary: str
    total_items: int
    generated_at: str = Field(default_factory=lambda: datetime.utcnow().isoformat())

class DailyBriefingRequest(BaseModel):
    user_id: str = "local-user"
    pending_tasks: List[dict] = []
    upcoming_reminders: List[dict] = []
    memories_count: int = 0

class DailyBriefingResponse(BaseModel):
    greeting: str
    task_summary: str
    reminder_alert: str
    motivational_note: str
    generated_at: str = Field(default_factory=lambda: datetime.utcnow().isoformat())

class SmartSuggestRequest(BaseModel):
    user_id: str = "local-user"
    context: str = ""
    recent_commands: List[str] = []

class SmartSuggestion(BaseModel):
    action: str
    reason: str
    command: str

class SmartSuggestResponse(BaseModel):
    suggestions: List[SmartSuggestion]
    generated_at: str = Field(default_factory=lambda: datetime.utcnow().isoformat())

class MoodCheckRequest(BaseModel):
    text: str
    session_id: Optional[str] = "default"

class MoodCheckResponse(BaseModel):
    mood: str
    confidence: float
    suggestion: str
    emoji: str
    generated_at: str = Field(default_factory=lambda: datetime.utcnow().isoformat())

class LanguageTutorRequest(BaseModel):
    target_language: str  # "japanese", "french", "hindi", "hinglish"
    topic_or_phrase: str
    user_proficiency: str = "beginner"  # "beginner", "intermediate", "advanced"

class LanguageTutorResponse(BaseModel):
    language: str
    phrase_native: str
    phrase_phonetic: str
    translation: str
    grammar_note: str
    practice_tip: str
    example_conversation: List[dict] = []
    generated_at: str = Field(default_factory=lambda: datetime.utcnow().isoformat())

# ── Helpers ───────────────────────────────────────────────────────────────────

def _time_slots():
    return [
        "7:00 AM", "8:00 AM", "9:00 AM", "10:00 AM", "11:00 AM",
        "12:00 PM", "1:00 PM", "2:00 PM", "3:00 PM", "4:00 PM",
        "5:00 PM", "6:00 PM", "7:00 PM", "8:00 PM"
    ]

# ── Endpoints ─────────────────────────────────────────────────────────────────

@router.post("/plan-day", response_model=PlanDayResponse)
async def plan_day(request: PlanDayRequest) -> PlanDayResponse:
    target_date = request.date or datetime.utcnow().strftime("%Y-%m-%d")
    slots = _time_slots()
    blocks: List[DayBlock] = []
    slot_index = 2  # start at 9:00 AM

    blocks.append(DayBlock(time="8:00 AM", type="break", title="Morning routine & planning", priority="low"))

    # Priority 1: Events
    for ev in request.events[:3]:
        if slot_index < len(slots):
            blocks.append(DayBlock(time=slots[slot_index], type="event", title=ev.get("title", "Event"), priority="high"))
            slot_index += 1

    # Priority 2: Reminders
    for rem in request.reminders[:3]:
        if slot_index < len(slots):
            blocks.append(DayBlock(time=slots[slot_index], type="reminder", title=rem.get("title", "Reminder"), priority="high"))
            slot_index += 1

    # Priority 3: Tasks
    for task in request.tasks[:5]:
        if slot_index < len(slots):
            priority = task.get("priority", "medium")
            blocks.append(DayBlock(time=slots[slot_index], type="task", title=task.get("title", "Task"), priority=priority))
            slot_index += 2 if priority == "high" else 1

    if not any(b.time == "1:00 PM" for b in blocks):
        blocks.append(DayBlock(time="1:00 PM", type="break", title="Lunch & break", priority="low"))

    blocks.append(DayBlock(time="6:00 PM", type="break", title="Daily review & wind down", priority="low"))

    blocks.sort(key=lambda b: slots.index(b.time) if b.time in slots else 99)
    total = len(request.tasks) + len(request.reminders) + len(request.events)
    summary = (
        f"Your day on {target_date} has {len(request.tasks)} tasks, "
        f"{len(request.reminders)} reminders, and {len(request.events)} events scheduled."
        if total > 0 else
        "Your day looks clear — ready for you to schedule focused work or new goals."
    )

    return PlanDayResponse(date=target_date, blocks=blocks, summary=summary, total_items=total)


@router.post("/daily-briefing", response_model=DailyBriefingResponse)
async def daily_briefing(request: DailyBriefingRequest) -> DailyBriefingResponse:
    hour = datetime.utcnow().hour
    if hour < 12:
        greeting = "Good morning! Nimmy is ready. Let's make today productive."
    elif hour < 17:
        greeting = "Good afternoon! Here's how your day is shaping up."
    else:
        greeting = "Good evening! Time to review accomplishments and wrap up."

    task_count = len(request.pending_tasks)
    task_summary = (
        f"You have {task_count} pending task{'s' if task_count != 1 else ''}."
        if task_count > 0 else "No pending tasks — everything is up to date!"
    )

    rem_count = len(request.upcoming_reminders)
    if rem_count > 0:
        next_rem = request.upcoming_reminders[0].get("title", "a reminder")
        reminder_alert = f"Upcoming: '{next_rem}' and {rem_count - 1} more reminder{'s' if rem_count > 1 else ''}." if rem_count > 1 else f"Upcoming: '{next_rem}'."
    else:
        reminder_alert = "No active reminders. Add one anytime: 'Nimmy, remind me to...'"

    notes = [
        "Small steps every day build major momentum.",
        "Focus on your top priority first — Nimmy handles the rest.",
        "One task at a time leads to high quality outcomes.",
        "Consistency always beats intensity.",
        "Your AI OS is running and watching your back today.",
    ]
    motivational_note = random.choice(notes)

    return DailyBriefingResponse(
        greeting=greeting,
        task_summary=task_summary,
        reminder_alert=reminder_alert,
        motivational_note=motivational_note,
    )


@router.post("/smart-suggest", response_model=SmartSuggestResponse)
async def smart_suggest(request: SmartSuggestRequest) -> SmartSuggestResponse:
    context = request.context.lower()
    recent = " ".join(request.recent_commands).lower()

    suggestions: List[SmartSuggestion] = []

    if "remind" in context or "reminder" in recent:
        suggestions.append(SmartSuggestion(
            action="Review upcoming reminders",
            reason="You recently created a reminder — verify your schedule.",
            command="Show my reminders"
        ))
    if "task" in context or "task" in recent:
        suggestions.append(SmartSuggestion(
            action="Check priority tasks",
            reason="You have tasks in flight — keep the workflow moving.",
            command="What are my top tasks?"
        ))
    if "memory" in context or "remember" in recent:
        suggestions.append(SmartSuggestion(
            action="Recall recent memories",
            reason="Search the knowledge vault for related saved context.",
            command="What did I note recently?"
        ))

    if len(suggestions) < 3:
        suggestions.append(SmartSuggestion(
            action="Plan your day",
            reason="Organize tasks and events into a structured schedule.",
            command="Nimmy, plan my day"
        ))
    if len(suggestions) < 3:
        suggestions.append(SmartSuggestion(
            action="Morning briefing",
            reason="Get an instant overview of pending tasks and alerts.",
            command="Give me my daily briefing"
        ))

    return SmartSuggestResponse(suggestions=suggestions[:3])


@router.post("/mood-check", response_model=MoodCheckResponse)
async def mood_check(request: MoodCheckRequest) -> MoodCheckResponse:
    text = request.text.lower()

    positive_words = ["happy", "great", "amazing", "excellent", "love", "excited", "wonderful", "fantastic", "good", "nice", "thank", "perfect", "badhiya", "shandar", "achha"]
    negative_words = ["sad", "bad", "terrible", "awful", "hate", "angry", "frustrated", "tired", "stressed", "worried", "fail", "kharab", "pareshan"]
    stressed_words = ["deadline", "urgent", "hurry", "rush", "asap", "late", "overdue", "overwhelmed", "jaldi", "musibat"]
    focused_words = ["focus", "concentrate", "work", "study", "plan", "organize", "schedule", "productive", "goal", "kaam", "dhyan"]

    pos = sum(1 for w in positive_words if w in text)
    neg = sum(1 for w in negative_words if w in text)
    stress = sum(1 for w in stressed_words if w in text)
    focus = sum(1 for w in focused_words if w in text)

    if stress > 0:
        mood, emoji, confidence = "stressed", "😰", min(0.95, 0.6 + stress * 0.1)
        suggestion = "Take a breath. Break your workload into bite-sized actions — Nimmy can help schedule them."
    elif neg > pos:
        mood, emoji, confidence = "negative", "😔", min(0.95, 0.5 + (neg - pos) * 0.1)
        suggestion = "Rough patch? Nimmy is here. Ask: 'What should I do now?' to refocus."
    elif focus > 0:
        mood, emoji, confidence = "focused", "🎯", min(0.95, 0.6 + focus * 0.1)
        suggestion = "You're locked in. Focus mode engaged — distractions silenced."
    elif pos > neg:
        mood, emoji, confidence = "positive", "😊", min(0.95, 0.5 + (pos - neg) * 0.1)
        suggestion = "Great energy! Let's leverage it — say 'Nimmy, plan my day'."
    else:
        mood, emoji, confidence = "neutral", "😐", 0.5
        suggestion = "Steady and grounded. Ready whenever you are."

    return MoodCheckResponse(mood=mood, confidence=round(confidence, 2), suggestion=suggestion, emoji=emoji)


@router.post("/language-tutor", response_model=LanguageTutorResponse)
async def language_tutor(request: LanguageTutorRequest) -> LanguageTutorResponse:
    target = request.target_language.lower().strip()
    topic = request.topic_or_phrase.strip()

    if "japan" in target:
        return LanguageTutorResponse(
            language="Japanese (日本語)",
            phrase_native="こんにちは、お元気ですか？",
            phrase_phonetic="Konnichiwa, o-genki desu ka?",
            translation="Hello, how are you?",
            grammar_note="The particle 'ka' (か) at the end turns any statement into a polite question.",
            practice_tip="Pronounce each mora clearly with even pitch: kon-ni-chi-wa.",
            example_conversation=[
                {"speaker": "A", "line": "こんにちは！ (Konnichiwa!)", "meaning": "Hello!"},
                {"speaker": "B", "line": "はい、元気です！ (Hai, genki desu!)", "meaning": "Yes, I am fine!"}
            ]
        )
    elif "french" in target or "français" in target:
        return LanguageTutorResponse(
            language="French (Français)",
            phrase_native="Bonjour, comment allez-vous aujourd'hui ?",
            phrase_phonetic="Bohn-zhoor, koh-mahn tah-lay voo oh-zhoor-dwee?",
            translation="Hello, how are you doing today?",
            grammar_note="'Comment allez-vous' is the formal polite form using 'vous'. Use 'Comment ça va ?' with friends.",
            practice_tip="Keep the nasal sounds soft: 'bon' sounds like 'bohn' without fully pronouncing the 'n'.",
            example_conversation=[
                {"speaker": "A", "line": "Bonjour ! Ça va ?", "meaning": "Hi! How's it going?"},
                {"speaker": "B", "line": "Très bien, merci !", "meaning": "Very well, thank you!"}
            ]
        )
    elif "hindi" in target:
        return LanguageTutorResponse(
            language="Hindi (हिन्दी)",
            phrase_native="नमस्ते! आप कैसे हैं?",
            phrase_phonetic="Namaste! Aap kaise hain?",
            translation="Hello! How are you?",
            grammar_note="'Aap' (आप) is the respectful polite pronoun. 'Kaise' is used for masculine/general, 'Kaisi' for feminine.",
            practice_tip="Join your hands and greet with a warm, steady 'Namaste'.",
            example_conversation=[
                {"speaker": "A", "line": "नमस्ते! सब ठीक है?", "meaning": "Hello! Is everything good?"},
                {"speaker": "B", "line": "हाँ, सब बढ़िया है!", "meaning": "Yes, everything is great!"}
            ]
        )
    else:  # Hinglish or default
        return LanguageTutorResponse(
            language="Hinglish",
            phrase_native="Kaisa chal raha hai sab kuch?",
            phrase_phonetic="Kaisa chal raha hai sab kuch?",
            translation="How is everything going?",
            grammar_note="Hinglish naturally blends Hindi syntax with English vocabulary for fluid daily conversation.",
            practice_tip="Keep it relaxed and conversational — great for day-to-day chat.",
            example_conversation=[
                {"speaker": "A", "line": "Kya chal raha hai?", "meaning": "What's going on?"},
                {"speaker": "B", "line": "Sab mast, aap batao!", "meaning": "All good, you tell!"}
            ]
        )
