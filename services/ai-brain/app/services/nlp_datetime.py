"""
🟣 NIMMY AI Brain — Multilingual Date, Time & Entity Parser
===========================================================
Parses English, Hindi, and Hinglish relative/absolute time expressions
("tomorrow at 9 AM", "kal subah 9 baje", "in 30 minutes", "30 minute baad",
"aaj shaam 6 baje", "every Monday at 8 AM") into timezone-aware UTC ISO strings,
detecting ambiguous AM/PM cases so Nimmy asks for clarification instead of guessing.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Optional
from zoneinfo import ZoneInfo


@dataclass
class ParsedSchedule:
    scheduled_at_utc: Optional[str] = None
    recurrence: Optional[str] = None
    cleaned_title: str = ""
    clarification: Optional[str] = None


_WEEKDAYS = {
    "monday": 0, "somwar": 0,
    "tuesday": 1, "mangalwar": 1,
    "wednesday": 2, "budhwar": 2,
    "thursday": 3, "guruwar": 3,
    "friday": 4, "shukrawar": 4,
    "saturday": 5, "shaniwar": 5,
    "sunday": 6, "raviwar": 6,
}

_KNOWN_APPS = {
    "youtube": ("YouTube", "com.google.android.youtube"),
    "whatsapp": ("WhatsApp", "com.whatsapp"),
    "camera": ("Camera", "com.android.camera"),
    "settings": ("Settings", "com.android.settings"),
    "chrome": ("Google Chrome", "com.android.chrome"),
    "browser": ("Browser", "com.android.chrome"),
    "spotify": ("Spotify", "com.spotify.music"),
    "music": ("Music", "com.spotify.music"),
    "calculator": ("Calculator", "com.google.android.calculator"),
    "photos": ("Google Photos", "com.google.android.apps.photos"),
    "gallery": ("Gallery", "com.google.android.apps.photos"),
    "maps": ("Google Maps", "com.google.android.apps.maps"),
    "gmail": ("Gmail", "com.google.android.gm"),
    "mail": ("Gmail", "com.google.android.gm"),
    "phone": ("Phone", "com.google.android.dialer"),
    "dialer": ("Phone", "com.google.android.dialer"),
    "messages": ("Messages", "com.google.android.apps.messaging"),
    "sms": ("Messages", "com.google.android.apps.messaging"),
    "telegram": ("Telegram", "org.telegram.messenger"),
    "instagram": ("Instagram", "com.instagram.android"),
}


def get_zone(tz_name: Optional[str]) -> ZoneInfo:
    try:
        return ZoneInfo(tz_name or "Asia/Kolkata")
    except Exception:
        return ZoneInfo("UTC")


def resolve_app_package(text: str) -> tuple[str, str]:
    lower = text.lower().strip()
    for key, pair in _KNOWN_APPS.items():
        if key in lower:
            return pair
    cleaned = re.sub(r"[^a-zA-Z0-9._ ]", "", text).strip() or "App"
    pkg = cleaned.lower() if "." in cleaned else f"com.{cleaned.lower().replace(' ', '')}"
    return cleaned.title(), pkg


def _infer_meridiem_from_hindi(period: Optional[str], hour: int) -> Optional[str]:
    if not period:
        return None
    p = period.lower()
    if p in ("subah", "morning", "savere"):
        return "am"
    if p in ("dopahar", "afternoon"):
        return "am" if hour == 12 else "pm"
    if p in ("shaam", "evening", "raat", "night"):
        return "pm"
    return None


def parse_schedule_expression(
    text: str,
    *,
    tz_name: str = "Asia/Kolkata",
    now_local: Optional[datetime] = None,
) -> ParsedSchedule:
    zone = get_zone(tz_name)
    now = now_local or datetime.now(zone)
    if now.tzinfo is None:
        now = now.replace(tzinfo=zone)

    working = text.strip()

    # 1. Relative: "in 30 minutes", "in 2 hours", "30 minute baad", "2 ghante baad"
    rel_en = re.search(r"\bin\s+(\d+)\s+(minutes?|mins?|hours?|hrs?|days?)\b", working, re.I)
    rel_hi = re.search(r"\b(\d+)\s+(minutes?|mins?|minute|hours?|ghante|ghanta|din)\s+(?:baad|mein|me)\b", working, re.I)
    rel = rel_en or rel_hi
    if rel:
        amount = int(rel.group(1))
        unit = rel.group(2).lower()
        if unit.startswith(("min",)):
            delta = timedelta(minutes=amount)
        elif unit.startswith(("h", "ghant")):
            delta = timedelta(hours=amount)
        else:
            delta = timedelta(days=amount)
        target = (now + delta).astimezone(timezone.utc)
        cleaned = (working[: rel.start()] + " " + working[rel.end() :]).strip()
        return ParsedSchedule(scheduled_at_utc=target.isoformat(), cleaned_title=cleaned)

    # 2. Recurring weekday: "every Monday at 9 AM"
    rec_match = re.search(
        r"\bevery\s+(monday|tuesday|wednesday|thursday|friday|saturday|sunday|somwar|mangalwar|budhwar|guruwar|shukrawar|shaniwar|raviwar)\s*(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b",
        working,
        re.I,
    )
    if rec_match:
        day_name = rec_match.group(1).lower()
        hour = int(rec_match.group(2))
        minute = int(rec_match.group(3) or 0)
        mer = rec_match.group(4).lower() if rec_match.group(4) else None
        if mer is None and hour <= 12:
            return ParsedSchedule(
                clarification="I’m not sure whether you mean AM or PM. Which one should I use?"
            )
        if mer == "pm" and hour != 12:
            hour += 12
        elif mer == "am" and hour == 12:
            hour = 0
        if hour > 23 or minute > 59:
            return ParsedSchedule(clarification="That time looks invalid. Please specify a valid hour and minute.")
        weekday = _WEEKDAYS[day_name]
        days_ahead = (weekday - now.weekday()) % 7
        candidate = now.replace(hour=hour, minute=minute, second=0, microsecond=0) + timedelta(days=days_ahead)
        if candidate <= now:
            candidate += timedelta(days=7)
        cleaned = (working[: rec_match.start()] + " " + working[rec_match.end() :]).strip()
        return ParsedSchedule(
            scheduled_at_utc=candidate.astimezone(timezone.utc).isoformat(),
            recurrence=f"weekly:{day_name}",
            cleaned_title=cleaned,
        )

    # 3. Day offset + time (English & Hinglish)
    day_offset: Optional[int] = None
    day_pattern = re.search(r"\b(day\s+after\s+tomorrow|parso|tomorrow|kal|today|aaj)\b", working, re.I)
    if day_pattern:
        token = day_pattern.group(1).lower()
        if "after" in token or token == "parso":
            day_offset = 2
        elif token in ("tomorrow", "kal"):
            day_offset = 1
        else:
            day_offset = 0
        working_no_day = (working[: day_pattern.start()] + " " + working[day_pattern.end() :]).strip()
    else:
        working_no_day = working

    # Match time: "(subah|shaam|raat|dopahar|morning|evening|night)? (at)? HH(:MM)? (am|pm|baje)?"
    time_match = re.search(
        r"\b(?:(subah|shaam|raat|dopahar|morning|afternoon|evening|night)\s+)?(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm|baje)?\b",
        working_no_day,
        re.I,
    )

    if time_match and (time_match.group(1) or time_match.group(4) or "at " in time_match.group(0).lower() or time_match.group(3)):
        period = time_match.group(1)
        hour = int(time_match.group(2))
        minute = int(time_match.group(3) or 0)
        suffix = time_match.group(4).lower() if time_match.group(4) else None

        meridiem: Optional[str] = suffix if suffix in ("am", "pm") else _infer_meridiem_from_hindi(period, hour)
        if meridiem is None and hour <= 12:
            return ParsedSchedule(
                clarification="I’m not sure whether you mean AM or PM. Which one should I use?"
            )
        if meridiem == "pm" and hour < 12:
            hour += 12
        elif meridiem == "am" and hour == 12:
            hour = 0
        if hour > 23 or minute > 59:
            return ParsedSchedule(clarification="That time looks invalid. Please give a valid time.")

        offset = day_offset if day_offset is not None else 0
        candidate = (now + timedelta(days=offset)).replace(hour=hour, minute=minute, second=0, microsecond=0)
        if day_offset is None and candidate <= now:
            candidate += timedelta(days=1)
        if day_offset == 0 and candidate <= now:
            return ParsedSchedule(
                clarification="That time today has already passed. What future time should I use?"
            )

        cleaned = (working_no_day[: time_match.start()] + " " + working_no_day[time_match.end() :]).strip()
        return ParsedSchedule(
            scheduled_at_utc=candidate.astimezone(timezone.utc).isoformat(),
            cleaned_title=cleaned,
        )

    return ParsedSchedule(cleaned_title=working)
