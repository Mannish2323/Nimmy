"""
🟣 NIMMY AI Brain — Skills Router
====================================
Day planning, daily briefing, contextual smart suggestions, mood check,
and dynamic multilingual language tutoring backed by user-scoped DB state.
"""

from __future__ import annotations

import json
import logging
import re
from datetime import datetime, timezone
from typing import List, Optional

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from ..config import settings
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.storage_store import nimmy_store
from ..services.tool_engine import tool_engine

logger = logging.getLogger(__name__)

router = APIRouter()


class PlanDayRequest(BaseModel):
    user_id: Optional[str] = None
    date: Optional[str] = None
    tasks: List[dict] = Field(default_factory=list)
    reminders: List[dict] = Field(default_factory=list)
    events: List[dict] = Field(default_factory=list)


class DayBlock(BaseModel):
    time: str
    type: str
    title: str
    priority: str = "medium"


class PlanDayResponse(BaseModel):
    date: str
    blocks: List[DayBlock]
    summary: str
    total_items: int
    generated_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat())


class DailyBriefingRequest(BaseModel):
    user_id: Optional[str] = None
    pending_tasks: List[dict] = Field(default_factory=list)
    upcoming_reminders: List[dict] = Field(default_factory=list)
    memories_count: Optional[int] = None


class DailyBriefingResponse(BaseModel):
    greeting: str
    task_summary: str
    reminder_alert: str
    motivational_note: str
    generated_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat())


class SmartSuggestRequest(BaseModel):
    user_id: Optional[str] = None
    context: str = ""
    recent_commands: List[str] = Field(default_factory=list)


class SmartSuggestion(BaseModel):
    action: str
    reason: str
    command: str


class SmartSuggestResponse(BaseModel):
    suggestions: List[SmartSuggestion]
    generated_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat())


class MoodCheckRequest(BaseModel):
    text: str
    session_id: Optional[str] = "default"


class MoodCheckResponse(BaseModel):
    mood: str
    confidence: float
    suggestion: str
    emoji: str
    generated_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat())


class LanguageTutorRequest(BaseModel):
    target_language: str = Field(min_length=1, max_length=80)
    topic_or_phrase: str = Field(max_length=2000)
    user_proficiency: str = Field(default="beginner", max_length=80)


class LanguageTutorResponse(BaseModel):
    provider: str = "offline_template"
    is_fallback: bool = True
    warning: Optional[str] = "A fixed offline example, not a generated translation of your exact phrase."
    language: str
    phrase_native: str
    phrase_phonetic: str
    translation: str
    grammar_note: str
    practice_tip: str
    example_conversation: List[dict] = Field(default_factory=list)
    generated_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat())


@router.post("/plan-day", response_model=PlanDayResponse)
async def plan_day(
    request: PlanDayRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> PlanDayResponse:
    plan = tool_engine.build_day_plan(
        user_id=auth.user_id,
        target_date=request.date,
        extra_tasks=request.tasks or None,
        extra_reminders=request.reminders or None,
        extra_events=request.events or None,
    )
    return PlanDayResponse(
        date=plan["date"],
        blocks=[DayBlock(**b) for b in plan["blocks"]],
        summary=plan["summary"],
        total_items=plan["total_items"],
    )


@router.post("/daily-briefing", response_model=DailyBriefingResponse)
async def daily_briefing(
    request: DailyBriefingRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> DailyBriefingResponse:
    brief = tool_engine.build_daily_briefing(
        user_id=auth.user_id,
        extra_tasks=request.pending_tasks or None,
        extra_reminders=request.upcoming_reminders or None,
        extra_memories_count=request.memories_count,
    )
    return DailyBriefingResponse(**brief)


@router.post("/smart-suggest", response_model=SmartSuggestResponse)
async def smart_suggest(
    request: SmartSuggestRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> SmartSuggestResponse:
    tasks = nimmy_store.list_tasks(auth.user_id, limit=20)
    reminders = nimmy_store.list_reminders(auth.user_id, limit=10)
    pending_tasks = [t for t in tasks if t.get("status") != "done"]

    suggestions: List[SmartSuggestion] = []
    if pending_tasks:
        top = pending_tasks[0]
        suggestions.append(
            SmartSuggestion(
                action=f"Finish '{top['title']}'",
                reason=f"Priority is {top['priority'].upper()} in your active task queue.",
                command=f"Mark {top['title']} done",
            )
        )
    if reminders:
        suggestions.append(
            SmartSuggestion(
                action="Review upcoming reminder",
                reason=f"Next scheduled: {reminders[0]['title']}.",
                command="What happened today?",
            )
        )

    context_lower = (request.context + " " + " ".join(request.recent_commands)).lower()
    if "memory" in context_lower or "remember" in context_lower:
        suggestions.append(
            SmartSuggestion(
                action="Search your memory vault",
                reason="Review saved context and confirm accuracy.",
                command="What do you know about my preferences?",
            )
        )

    if len(suggestions) < 3:
        suggestions.append(
            SmartSuggestion(
                action="Plan your day",
                reason="Organize pending tasks and calendar blocks.",
                command="Nimmy, plan my day",
            )
        )
    if len(suggestions) < 3:
        suggestions.append(
            SmartSuggestion(
                action="Retrospective timeline",
                reason="See everything completed and logged today.",
                command="Nimmy, what happened today?",
            )
        )

    return SmartSuggestResponse(suggestions=suggestions[:3])


@router.post("/mood-check", response_model=MoodCheckResponse)
async def mood_check(
    request: MoodCheckRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> MoodCheckResponse:
    text = request.text.lower()
    positive_words = ["happy", "great", "amazing", "excellent", "love", "excited", "wonderful", "good", "badhiya", "shandar", "achha"]
    negative_words = ["sad", "bad", "terrible", "awful", "hate", "angry", "frustrated", "tired", "worried", "fail", "kharab", "pareshan"]
    stressed_words = ["deadline", "urgent", "hurry", "rush", "asap", "late", "overdue", "overwhelmed", "jaldi", "musibat"]
    focused_words = ["focus", "concentrate", "work", "study", "plan", "organize", "schedule", "productive", "goal", "kaam", "dhyan"]

    pos = sum(1 for w in positive_words if w in text)
    neg = sum(1 for w in negative_words if w in text)
    stress = sum(1 for w in stressed_words if w in text)
    focus = sum(1 for w in focused_words if w in text)

    if stress > 0:
        mood, emoji, confidence = "stressed", "😰", min(0.95, 0.6 + stress * 0.1)
        suggestion = "Ask 'What should I do now?' so Nimmy picks your single highest-impact step."
    elif neg > pos:
        mood, emoji, confidence = "negative", "😔", min(0.95, 0.5 + (neg - pos) * 0.1)
        suggestion = "Take a pause. Tell Nimmy to reschedule non-urgent tasks to tomorrow."
    elif focus > 0:
        mood, emoji, confidence = "focused", "🎯", min(0.95, 0.6 + focus * 0.1)
        suggestion = "Locked in. Ask Nimmy to plan your next focus block."
    elif pos > neg:
        mood, emoji, confidence = "positive", "😊", min(0.95, 0.5 + (pos - neg) * 0.1)
        suggestion = "Great momentum! Say 'Nimmy, plan my day' to channel it."
    else:
        mood, emoji, confidence = "neutral", "😐", 0.5
        suggestion = "Ready whenever you are."

    return MoodCheckResponse(mood=mood, confidence=round(confidence, 2), suggestion=suggestion, emoji=emoji)


@router.post("/language-tutor", response_model=LanguageTutorResponse)
async def language_tutor(
    request: LanguageTutorRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> LanguageTutorResponse:
    target = request.target_language.strip()
    topic = request.topic_or_phrase.strip() or "greetings"
    level = request.user_proficiency.strip() or "beginner"

    # Try live Gemini tutoring when configured
    raw_keys = settings.GEMINI_API_KEY.strip()
    first_key = next((k.strip() for k in raw_keys.split(",") if k.strip()), None)
    if first_key:
        try:
            url = f"https://generativelanguage.googleapis.com/v1beta/models/{settings.GEMINI_MODEL}:generateContent"
            prompt = (
                f"Create a concise {level} language lesson for {target} focused on '{topic}'. "
                "Return strict JSON with keys: language, phrase_native, phrase_phonetic, translation, grammar_note, practice_tip, "
                "example_conversation (list of {speaker, line, meaning})."
            )
            async with httpx.AsyncClient(timeout=12.0) as client:
                resp = await client.post(
                    url,
                    headers={"x-goog-api-key": first_key},
                    json={
                        "contents": [{"role": "user", "parts": [{"text": prompt}]}],
                        "generationConfig": {"responseMimeType": "application/json", "temperature": 0.4},
                    },
                )
                resp.raise_for_status()
                raw_json = resp.json()["candidates"][0]["content"]["parts"][0]["text"]
                parsed = json.loads(raw_json)
                parsed.update(provider="gemini", is_fallback=False, warning=None)
                return LanguageTutorResponse(**parsed)
        except Exception as exc:
            status = exc.response.status_code if isinstance(exc, httpx.HTTPStatusError) else None
            logger.warning("tutor_provider_failed provider=gemini error_type=%s status=%s", type(exc).__name__, status)

    lower_target = target.lower()
    lower_topic = topic.lower()
    greeting = any(k in lower_topic for k in ("greet", "hello", "hi", "namaste", "bonjour", "konnichiwa"))
    thanks = any(k in lower_topic for k in ("thank", "dhanyawad", "shukriya", "merci"))
    food = any(k in lower_topic for k in ("food", "eat", "khana", "restaurant", "order", "coffee"))
    help_topic = any(k in lower_topic for k in ("help", "madad"))
    supported = (("japan" in lower_target and (greeting or thanks or food or help_topic)) or
                 (("french" in lower_target or "français" in lower_target) and (greeting or thanks or food)) or
                 ("hindi" in lower_target and (greeting or thanks or help_topic)))
    if not supported:
        raise HTTPException(status_code=503, detail={"code": "tutor_unavailable", "message": "Custom translation is unavailable. Only fixed offline greetings, thanks, food or help examples are supported for selected languages."})

    if "japan" in lower_target:
        if any(k in lower_topic for k in ("thank", "dhanyawad", "shukriya")):
            native, phonetic, trans = "ありがとうございます。", "Arigatō gozaimasu.", "Thank you very much."
            grammar = "'Gozaimasu' raises politeness for strangers, elders, and workplaces."
        elif any(k in lower_topic for k in ("food", "eat", "khana", "restaurant", "order")):
            native, phonetic, trans = "これをください。", "Kore o kudasai.", "Please give me this."
            grammar = "The particle 'o' (を) marks the direct object before 'kudasai' (please give me)."
        elif any(k in lower_topic for k in ("help", "madad")):
            native, phonetic, trans = "手伝ってください。", "Tetsudatte kudasai.", "Please help me."
            grammar = "Te-form verb + 'kudasai' forms a polite request."
        else:
            native, phonetic, trans = "こんにちは、お元気ですか？", "Konnichiwa, o-genki desu ka?", f"Hello, how are you?"
            grammar = "The particle 'ka' (か) turns a statement into a polite question."
        return LanguageTutorResponse(
            language="Japanese (日本語)",
            phrase_native=native,
            phrase_phonetic=phonetic,
            translation=trans,
            grammar_note=f"[{level.title()}] {grammar}",
            practice_tip=f"Say '{phonetic}' aloud 3 times slowly for '{topic}'.",
            example_conversation=[
                {"speaker": "You", "line": f"{native} ({phonetic})", "meaning": trans},
                {"speaker": "Nimmy", "line": "はい、いいですよ！(Hai, ii desu yo!)", "meaning": "Yes, of course!"},
            ],
        )

    if "french" in lower_target or "français" in lower_target:
        if any(k in lower_topic for k in ("thank", "merci")):
            native, phonetic, trans = "Merci beaucoup !", "Mehr-see boh-koo!", "Thank you very much!"
            grammar = "'Beaucoup' intensifies 'merci'; use 'de rien' to reply 'you're welcome'."
        elif any(k in lower_topic for k in ("food", "order", "coffee", "khana")):
            native, phonetic, trans = "Je voudrais un café, s'il vous plaît.", "Zhuh voo-dreh uhn kah-fay, seel voo pleh.", "I would like a coffee, please."
            grammar = "'Je voudrais' (conditional polite) is much softer than 'je veux' (I want)."
        else:
            native, phonetic, trans = "Bonjour, comment allez-vous ?", "Bohn-zhoor, koh-mahn tah-lay voo?", f"Hello, how are you?"
            grammar = "Use 'vous' for formal situations and 'tu' for friends."
        return LanguageTutorResponse(
            language="French (Français)",
            phrase_native=native,
            phrase_phonetic=phonetic,
            translation=trans,
            grammar_note=f"[{level.title()}] {grammar}",
            practice_tip=f"Practice soft nasal vowels on '{topic}': {phonetic}",
            example_conversation=[
                {"speaker": "You", "line": native, "meaning": trans},
                {"speaker": "Nimmy", "line": "Avec plaisir !", "meaning": "With pleasure!"},
            ],
        )

    if "hindi" in lower_target:
        if any(k in lower_topic for k in ("thank", "shukriya")):
            native, phonetic, trans = "बहुत धन्यवाद!", "Bahut dhanyavaad!", "Thank you very much!"
            grammar = "'Dhanyavaad' is formal Hindi; 'Shukriya' is common in everyday Hindustani."
        elif any(k in lower_topic for k in ("help", "madad")):
            native, phonetic, trans = "कृपया मेरी मदद करें।", "Kripaya meri madad karein.", "Please help me."
            grammar = "'Karein' is the respectful imperative form paired with 'aap'."
        else:
            native, phonetic, trans = "नमस्ते! आप कैसे हैं?", "Namaste! Aap kaise hain?", f"Hello! How are you?"
            grammar = "'Aap' (आप) is respectful; 'kaise' changes to 'kaisi' for feminine."
        return LanguageTutorResponse(
            language="Hindi (हिन्दी)",
            phrase_native=native,
            phrase_phonetic=phonetic,
            translation=trans,
            grammar_note=f"[{level.title()}] {grammar}",
            practice_tip=f"Focus on clear aspirated consonants when practicing '{topic}'.",
            example_conversation=[
                {"speaker": "You", "line": native, "meaning": trans},
                {"speaker": "Nimmy", "line": "जी, बिल्कुल!", "meaning": "Yes, certainly!"},
            ],
        )

    raise HTTPException(status_code=503, detail="This offline lesson is unavailable.")
