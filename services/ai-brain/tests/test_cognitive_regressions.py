"""Chronological source events and correction-ledger outcome regressions."""

from fastapi.testclient import TestClient

from app.main import app
from app.services.intelligence.what_happened_engine import what_happened_engine
from app.services.storage_store import nimmy_store


def test_clock_only_timeline_orders_midnight_noon_and_evening():
    timeline = what_happened_engine.synthesize_timeline(
        target_date="2026-02-01", user_events=[], user_tasks=[
            {"title": "Afternoon", "time": "01:00 PM"},
            {"title": "Evening", "time": "10:00 PM"},
            {"title": "Morning", "time": "09:00 AM"},
            {"title": "Noon", "time": "12:00 PM"},
            {"title": "Unknown", "time": "Time unavailable"},
            {"title": "Midnight", "time": "12:00 AM"},
        ],
    )
    assert [event.title for event in timeline.events] == [
        "Midnight", "Morning", "Noon", "Afternoon", "Evening", "Unknown",
    ]


def test_timeline_orders_actual_instants_across_offsets():
    timeline = what_happened_engine.synthesize_timeline(
        target_date="2026-02-01", user_tasks=[], user_events=[
            {"title": "UTC five", "start_time": "2026-02-01T05:00:00Z"},
            {"title": "India nine", "start_time": "2026-02-01T09:00:00+05:30"},
            {"title": "UTC eight", "start_time": "2026-02-01T08:00:00Z"},
        ],
    )
    assert [event.title for event in timeline.events] == ["India nine", "UTC five", "UTC eight"]
    assert timeline.events[0].time == "09:00 AM"  # Display contract stays intact.


def test_persisted_timeline_uses_timestamps_and_owner_scope():
    for index, (owner, title, created) in enumerate([
        ("timeline-owner", "Afternoon", "2026-02-01T13:00:00+00:00"),
        ("timeline-owner", "Morning", "2026-02-01T09:00:00+00:00"),
        ("other-owner", "Private other note", "2026-02-01T06:00:00+00:00"),
    ]):
        nimmy_store.upsert_note({
            "id": f"timeline-note-{index}", "user_id": owner, "title": title,
            "content": "Fixture", "created_at": created, "updated_at": created,
        })
    timeline = what_happened_engine.synthesize_timeline(
        target_date="2026-02-01", user_id="timeline-owner"
    )
    assert [event.title for event in timeline.events] == ["Note: Morning", "Note: Afternoon"]


def test_correction_acknowledges_ledger_without_claiming_task_mutation():
    client = TestClient(app)
    headers = {"X-Nimmy-Device-Id": "correction-fixture"}
    task = client.post("/api/v1/tasks", headers=headers, json={"title": "Original title"}).json()
    response = client.post("/api/v1/intelligence/correct", headers=headers, json={
        "original_data": "Original title", "corrected_data": "Corrected title", "context": "task title",
    })
    assert response.status_code == 200
    acknowledgement = response.json()["response"]
    assert "recorded your correction" in acknowledgement
    assert "separate review" in acknowledgement
    assert "I updated" not in acknowledgement
    assert nimmy_store.get_task("local-correction-fixture", task["id"])["title"] == "Original title"
    assert len(nimmy_store.list_corrections("local-correction-fixture")) == 1
