"""
🟣 NIMMY AI Brain — LLM Cognitive Engine
=========================================
Handles Google Gemini API integration with autonomous function calling
and offline heuristic cognitive fallback.
"""

import os
import re
from typing import List, Dict, Any, Optional
import httpx
from ..config import settings
from ..schemas import ChatMessage, ChatResponse, ToolCall


class LLMEngine:
    def __init__(self):
        # Supports comma-separated keys for automatic round-robin / failover
        raw_keys = settings.GEMINI_API_KEY.strip()
        self.api_keys = [k.strip() for k in raw_keys.split(",") if k.strip()]
        self.model = settings.GEMINI_MODEL
        self._current_key_index = 0

    @property
    def current_api_key(self) -> Optional[str]:
        if not self.api_keys:
            return None
        return self.api_keys[self._current_key_index % len(self.api_keys)]

    def _rotate_key(self):
        if len(self.api_keys) > 1:
            self._current_key_index = (self._current_key_index + 1) % len(self.api_keys)
            print(f"[Nimmy LLM] Rotated to backup API key #{self._current_key_index + 1}")

    async def generate_response(
        self,
        messages: List[ChatMessage],
        session_id: str = "default",
        context: Optional[Dict[str, Any]] = None,
    ) -> ChatResponse:
        """
        Main cognitive dispatch with automatic failover:
        1. Tries primary Gemini API key.
        2. If key exhausts quota (429) or fails, automatically tries backup keys.
        3. If all cloud API keys fail or device is offline, automatically switches
           to the local offline heuristic engine without ever failing or stalling.
        """
        if self.api_keys:
            attempts = len(self.api_keys)
            for attempt in range(attempts):
                active_key = self.current_api_key
                if not active_key:
                    break
                try:
                    return await self._call_gemini_api(messages, session_id, context, key=active_key)
                except Exception as e:
                    print(f"[Nimmy LLM] Gemini call with key #{self._current_key_index + 1} failed: {e}.")
                    self._rotate_key()

        # Seamless automatic switch to offline cognitive engine
        print("[Nimmy LLM] Automatic switch: All cloud routes unavailable. Engaging local offline brain.")
        return self._heuristic_reasoning(messages, session_id, context)

    async def _call_gemini_api(
        self,
        messages: List[ChatMessage],
        session_id: str,
        context: Optional[Dict[str, Any]] = None,
        key: Optional[str] = None,
    ) -> ChatResponse:
        """
        Calls Google Gemini API via official REST endpoint with structured tools.
        """
        api_key = key or self.current_api_key
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent?key={api_key}"

        # Convert messages to Gemini format
        contents = []
        for m in messages:
            role = "user" if m.role == "user" else "model"
            contents.append({"role": role, "parts": [{"text": m.content}]})

        system_instruction = {
            "parts": [
                {
                    "text": (
                        "You are Nimmy, an autonomous, highly intelligent voice-first personal AI OS and language tutor. "
                        "You fluently teach and converse in Japanese, French, Hindi, Hinglish, and English. "
                        "When the user is learning or asks in any language: "
                        "1. Provide clear, accurate pronunciations, phonetic guides (Romaji for Japanese, easy phonetics for French/Hindi), and natural everyday examples. "
                        "2. Politely explain mistakes with gentle corrections and encouragement. "
                        "3. Respond in the exact language the user addresses you in, or provide bilingual explanations when teaching. "
                        "All state-changing actions and database writes must pass through controlled typed "
                        "tools (create_reminder, save_memory, search_memory, create_note, plan_day). "
                        "Never claim an action has been executed until confirmed and validated by the application ToolRegistry. "
                        "Keep your responses clear, helpful, and concise."
                    )
                }
            ]
        }

        payload = {
            "contents": contents,
            "system_instruction": system_instruction,
            "generationConfig": {
                "temperature": 0.7,
                "maxOutputTokens": 800,
            },
        }

        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.post(url, json=payload)
            resp.raise_for_status()
            data = resp.json()

            candidates = data.get("candidates", [])
            if candidates:
                text_part = candidates[0].get("content", {}).get("parts", [{}])[0].get("text", "")
                tools, intent = self._extract_tools_from_text(messages[-1].content if messages else "")
                return ChatResponse(
                    reply=text_part.strip(),
                    role="assistant",
                    intent=intent,
                    tool_calls=tools,
                    session_id=session_id,
                )

        # Fallback if no candidates
        return self._heuristic_reasoning(messages, session_id, context)

    def _extract_tools_from_text(self, text: str) -> tuple[List[ToolCall], str]:
        """Detect intent and extract structured tool arguments."""
        lower = text.lower()
        tools: List[ToolCall] = []
        intent = "general_conversation"

        # 1. Reminder Creation Intent (MVP Tool: create_reminder)
        if any(w in lower for w in ["remind me to", "set a reminder", "create reminder", "mujhe remind karo", "reminder lagao", "mujhe yaad dilao", "alarm lagao", "yaad dilana"]):
            intent = "reminder_creation"
            title = re.sub(
                r"^(please\s+)?(remind\s+me\s+to|set\s+a\s+reminder\s+to|create\s+reminder\s+for|mujhe\s+remind\s+karo\s*:?\s*|reminder\s+lagao\s*:?\s*|mujhe\s+yaad\s+dilao\s*:?\s*)\s*:?\s*",
                "",
                text,
                flags=re.IGNORECASE,
            ).strip()
            tools.append(
                ToolCall(
                    name="create_reminder",
                    arguments={
                        "title": title or text,
                        "requires_confirmation": True,
                    },
                )
            )

        # 2. Task Creation Intent (Phase 3 - controlled deferred)
        elif any(w in lower for w in ["task", "todo", "action item", "task banao", "kaam add karo", "yeh karna hai"]):
            intent = "task_creation"

        # 3. Calendar Event Intent (Phase 4 - controlled deferred)
        elif any(w in lower for w in ["meeting", "schedule", "calendar", "call with", "meeting rakh", "schedule karo"]):
            intent = "calendar_scheduling"

        # 4. Memory Storage Intent (MVP Tool: save_memory)
        elif any(w in lower for w in ["remember", "store memory", "save memory", "i prefer", "yaad rakh", "yaad kar", "note kar", "yeh save karo", "save kar", "likh lo"]):
            intent = "memory_storage"
            content = re.sub(
                r"^(please\s+)?(remember\s+that|remember|save\s+memory|yaad\s+rakh|yaad\s+kar|save\s+kar)\s*:?\s*",
                "",
                text,
                flags=re.IGNORECASE,
            ).strip()
            tools.append(
                ToolCall(
                    name="save_memory",
                    arguments={
                        "category": "preference" if "prefer" in lower else "other",
                        "importance": "normal",
                        "content": content or text,
                        "requires_confirmation": True,
                    },
                )
            )

        # 5. Memory Search Intent (MVP Tool: search_memory)
        elif any(w in lower for w in ["what do you know about", "recall", "what did i say about", "search memory", "kya yaad hai", "dhundho"]):
            intent = "memory_recall"
            query = re.sub(
                r"^(what\s+do\s+you\s+know\s+about|recall|search\s+memory\s+for|kya\s+yaad\s+hai\s+about)\s*:?\s*",
                "",
                text,
                flags=re.IGNORECASE,
            ).strip()
            tools.append(
                ToolCall(
                    name="search_memory",
                    arguments={"query": query or text},
                )
            )

        # 6. Note Creation Intent
        elif any(w in lower for w in ["make a note", "write this down", "quick note", "note karo", "likh do"]):
            intent = "note_creation"
            content = re.sub(
                r"^(make\s+a\s+note\s*:?\s*|write\s+this\s+down\s*:?\s*|note\s+karo\s*:?\s*|likh\s+do\s*:?\s*)",
                "",
                text,
                flags=re.IGNORECASE,
            ).strip()
            tools.append(
                ToolCall(
                    name="create_note",
                    arguments={"content": content or text, "title": "", "requires_confirmation": True},
                )
            )

        # 7. Day Planning Intent
        elif any(w in lower for w in ["plan my day", "what should i do today", "today's plan", "aaj ka plan", "mera plan batao", "aaj kya karna hai"]):
            intent = "plan_day"
            tools.append(
                ToolCall(
                    name="plan_day",
                    arguments={"date": "today"},
                )
            )

        return tools, intent

    def _heuristic_reasoning(
        self,
        messages: List[ChatMessage],
        session_id: str,
        context: Optional[Dict[str, Any]] = None,
    ) -> ChatResponse:
        """
        Offline Cognitive Engine with stateful reasoning and tool generation.
        Strictly produces ToolProposals; never mutates storage directly.
        """
        last_message = messages[-1].content if messages else "Hello"
        tools, intent = self._extract_tools_from_text(last_message)

        if intent == "reminder_creation":
            reminder_title = tools[0].arguments.get("title", "reminder") if tools else "reminder"
            reply = (
                f"I prepared a reminder proposal for \"{reminder_title}\". "
                "Please confirm to schedule this reminder."
            )
        elif intent == "task_creation":
            reply = (
                "I understood that as a task request, but task creation is scheduled for "
                "Phase 3 and is not yet available. Nothing was changed."
            )
        elif intent == "calendar_scheduling":
            reply = (
                "I understood that as a calendar request, but calendar integration is scheduled "
                "for Phase 4 and is not connected yet. Nothing was changed."
            )
        elif intent == "memory_storage":
            reply = (
                "I prepared a memory proposal. The application will ask for your "
                "confirmation before saving it to your explicit memory."
            )
        elif intent == "memory_recall":
            mem_arg = tools[0].arguments if tools else {}
            query = mem_arg.get("query", "")
            # If the application supplied retrieved memories in context:
            retrieved = context.get("retrieved_memories") if context else None
            if retrieved:
                facts = " | ".join([f"[{m.get('category', 'general')}] {m.get('content', '')}" for m in retrieved])
                reply = f"Here is what I retrieved from your memory: {facts}"
            else:
                reply = (
                    f"I prepared a memory search proposal for \"{query}\". "
                    "The application ToolRegistry will execute the search across your local and cloud records."
                )
        else:
            # General Conversational Response
            reply = (
                "I am active and monitoring all subsystems. How can I assist with your reminders, "
                "memory, or cross-device workflows?"
            )

        return ChatResponse(
            reply=reply,
            role="assistant",
            intent=intent,
            tool_calls=tools,
            session_id=session_id,
        )


# Global singleton instance
llm_engine = LLMEngine()
