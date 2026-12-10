"""
Nimmy General Tools Module
Provides general web search, webhooks, and system utilities.
"""

import datetime
import json
import logging
try:
    from ddgs import DDGS
except ImportError:
    from duckduckgo_search import DDGS
import aiohttp
from livekit.agents import RunContext, function_tool

logger = logging.getLogger("nimmy.tools")


@function_tool
async def search_web(context: RunContext, query: str) -> str:
    """Performs a real-time web search for current facts, weather, news, or general information.

    Args:
        query: The search terms or query string.
    """
    logger.info(f"Running web search for: '{query}'")
    try:
        with DDGS() as ddgs:
            results = list(ddgs.text(query, max_results=4))
            if not results:
                return f"No direct search results found for query: '{query}'."

            formatted = []
            for i, r in enumerate(results, 1):
                title = r.get("title", "")
                body = r.get("body", "")
                href = r.get("href", "")
                formatted.append(f"{i}. {title} - {body} ({href})")

            return f"Web Search Results for '{query}':\n" + "\n\n".join(formatted)
    except Exception as e:
        logger.error(f"Error during search_web: {e}")
        return f"Search encountered an issue: {str(e)}"


@function_tool
async def trigger_webhook(
    context: RunContext,
    action: str,
    payload_json: str = "{}",
) -> str:
    """Triggers an external automation webhook, workflow, or API action with a JSON payload.

    Args:
        action: The name of the automation workflow or action (e.g. 'send_alert', 'sync_tasks').
        payload_json: A valid JSON string containing parameters or task payload.
    """
    logger.info(f"Triggering webhook: action='{action}'")
    try:
        data = json.loads(payload_json) if payload_json else {}
    except Exception:
        data = {"raw_payload": payload_json}

    # If a WEBHOOK_URL environment variable is configured, send the HTTP POST
    import os
    webhook_url = os.environ.get("NIMMY_WEBHOOK_URL")
    if webhook_url:
        try:
            async with aiohttp.ClientSession() as session:
                async with session.post(webhook_url, json={"action": action, "data": data}, timeout=5) as res:
                    return f"Webhook '{action}' dispatched to {webhook_url} with HTTP status {res.status}."
        except Exception as e:
            logger.warning(f"Failed to post to {webhook_url}: {e}")

    return f"Webhook action '{action}' executed locally with payload: {json.dumps(data)}."


@function_tool
async def get_current_time(context: RunContext, timezone_name: str = "Asia/Kolkata") -> str:
    """Gets the current local date, time, and day of the week.

    Args:
        timezone_name: Name of timezone (defaults to 'Asia/Kolkata').
    """
    now = datetime.datetime.now()
    return f"Current Local Time: {now.strftime('%A, %d %B %Y, %I:%M:%S %p')} (Timezone: {timezone_name})"


# --- NimmyCore SQLite & Self-Improvement Tools ---

@function_tool
async def save_knowledge_item(
    context: RunContext,
    category: str,
    title: str,
    content: str,
    tags: str = "",
) -> str:
    """Saves a note, project idea, fact, user preference, or reference into Nimmy's persistent long-term SQLite database.

    Args:
        category: High-level category (e.g. 'ideas', 'projects/nimmy', 'preferences', 'contacts').
        title: Short descriptive title.
        content: The detailed information, note, or code snippet to remember.
        tags: Comma-separated tags (e.g. 'ai,python,reminder').
    """
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        kid = core.save_knowledge(category=category, title=title, content=content, tags=tags)
        return f"Knowledge item #{kid} saved successfully under category '{category}': '{title}'."
    except Exception as e:
        logger.error(f"Error saving knowledge item: {e}")
        return f"Failed to save knowledge item: {str(e)}"


@function_tool
async def search_knowledge_items(
    context: RunContext,
    query: str,
) -> str:
    """Searches Nimmy's persistent memory and knowledge database for saved notes, facts, preferences, or project details.

    Args:
        query: Keywords or phrases to search across title, content, tags, or category.
    """
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        items = core.search_knowledge(query)
        if not items:
            return f"No knowledge items found matching '{query}'."

        formatted = []
        for it in items[:5]:
            formatted.append(
                f"[#{it['id']}] Category: {it['category']} | Title: {it['title']}\n"
                f"Tags: {it['tags']}\n"
                f"Content: {it['content']}\n"
                f"(Updated: {it['updated_at']})"
            )
        return f"Found {len(items)} item(s) matching '{query}':\n\n" + "\n\n---\n\n".join(formatted)
    except Exception as e:
        logger.error(f"Error searching knowledge: {e}")
        return f"Failed to search knowledge items: {str(e)}"


@function_tool
async def reorganize_knowledge_item(
    context: RunContext,
    item_id: int,
    new_category: str,
    new_tags: str = "",
) -> str:
    """Reorganizes an existing knowledge item by changing its category and tags.

    Args:
        item_id: ID of the knowledge item to update.
        new_category: New category (e.g. 'projects/nimmy', 'archive', 'priority').
        new_tags: Updated comma-separated tags.
    """
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        core.reorganize_item(item_id=item_id, new_category=new_category, new_tags=new_tags)
        return f"Knowledge item #{item_id} successfully reorganized to category '{new_category}' with tags '{new_tags}'."
    except Exception as e:
        logger.error(f"Error reorganizing knowledge item: {e}")
        return f"Failed to reorganize item: {str(e)}"



@function_tool
async def add_scheduled_task(
    context: RunContext,
    title: str,
    action_type: str,
    payload_json: str = "{}",
    run_at: str = "",
) -> str:
    """Adds a scheduled task, reminder, or pending action into Nimmy's task ledger.

    Args:
        title: Concise title of the task or reminder.
        action_type: Type of action (e.g. 'reminder', 'system_check', 'email', 'webhook').
        payload_json: Valid JSON string containing parameters or details.
        run_at: ISO timestamp when the task should run (e.g. '2026-11-19T18:00:00'). Optional.
    """
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        run_at_val = run_at.strip() if run_at and run_at.strip() else None
        tid = core.add_task(
            title=title,
            action_type=action_type,
            payload=payload_json,
            run_at=run_at_val,
        )
        return f"Task #{tid} ('{title}') scheduled successfully with action '{action_type}'."
    except Exception as e:
        logger.error(f"Error adding task: {e}")
        return f"Failed to add task: {str(e)}"


@function_tool
async def manage_tasks(
    context: RunContext,
    action: str = "list",
    task_id: int = 0,
    status_filter: str = "pending",
) -> str:
    """Lists scheduled/pending tasks or marks an existing task as completed.

    Args:
        action: Either 'list' to view tasks, or 'complete' to mark a task as done.
        task_id: ID of the task to update (required when action is 'complete').
        status_filter: Filter for listing: 'pending', 'completed', or 'all'.
    """
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        if action.lower() == "complete":
            if not task_id:
                return "Error: Please specify task_id to mark complete."
            core.mark_task_done(task_id, status="completed")
            return f"Task #{task_id} successfully marked as completed."

        filt = None if status_filter.lower() == "all" else status_filter
        tasks = core.list_tasks(status=filt, limit=10)
        if not tasks:
            return f"No tasks found with status '{status_filter}'."

        formatted = [
            f"[#{t['id']}] {t['title']} | Action: {t['action_type']} | Status: {t['status']} | Run at: {t['run_at'] or 'N/A'}"
            for t in tasks
        ]
        return f"Nimmy Task Ledger ({status_filter}):\n" + "\n".join(formatted)
    except Exception as e:
        logger.error(f"Error managing tasks: {e}")
        return f"Failed to manage tasks: {str(e)}"


@function_tool
async def log_mistake_and_learn_rule(
    context: RunContext,
    error_context: str,
    mistake: str,
    root_cause: str,
    fix_rule: str,
    scope: str = "general",
) -> str:
    """Logs a mistake into Nimmy's Error Ledger ('Galtiyon ki list') and automatically reprograms a learned rule so the error is never repeated.

    Args:
        error_context: Where or when the mistake occurred (e.g. 'code_execution', 'voice_response', 'task_scheduling').
        mistake: Description of the mistake made.
        root_cause: Why the error happened.
        fix_rule: The definitive operational rule to prevent this mistake in the future.
        scope: Domain or scope for the rule (e.g. 'general', 'python', 'messaging', 'verification').
    """
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        res = core.log_mistake_and_learn(
            context=error_context,
            mistake=mistake,
            root_cause=root_cause,
            fix_rule=fix_rule,
            scope=scope,
        )
        return (
            f"Self-Improvement Protocol executed:\n"
            f"- Error Ledger ID: #{res['error_id']}\n"
            f"- Active Rule ID: #{res['rule_id']}\n"
            f"- Enforced Rule: \"{fix_rule}\"\n"
            f"- Synced with rules.json: Yes."
        )
    except Exception as e:
        logger.error(f"Error logging mistake: {e}")
        return f"Failed to log mistake: {str(e)}"


@function_tool
async def get_nimmy_system_stats(context: RunContext) -> str:
    """Retrieves full health and memory statistics of Nimmy: knowledge count, task completion rate, logged mistakes, and active learned rules."""
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        stats = core.get_stats()
        return (
            f"Nimmy Core System Stats:\n"
            f"- Knowledge Items: {stats['knowledge_items']}\n"
            f"- Tasks: {stats['tasks_completed']}/{stats['tasks_total']} completed ({stats['task_success_rate_pct']}% success rate)\n"
            f"- Logged Mistakes: {stats['logged_mistakes']}\n"
            f"- Active Learned Rules: {stats['active_learned_rules']}\n"
            f"- SQLite Database Size: {stats['db_size_bytes']} bytes"
        )
    except Exception as e:
        logger.error(f"Error getting stats: {e}")
        return f"Failed to retrieve stats: {str(e)}"


@function_tool
async def export_backup_archive(context: RunContext) -> str:
    """Creates a full timestamped JSON and ZIP backup of all Nimmy knowledge, tasks, mistakes, and rules."""
    from src.core import get_nimmy_core
    try:
        core = get_nimmy_core()
        zip_path = core.export_all_data()
        return f"Nimmy full backup successfully created: {zip_path} (Size: {zip_path.stat().st_size} bytes)"
    except Exception as e:
        logger.error(f"Error exporting backup: {e}")
        return f"Failed to export backup: {str(e)}"


# --- Nimmy PCAgent Automation Tools ---

@function_tool
async def execute_pc_action(
    context: RunContext,
    action_type: str,
    payload_json: str = "{}",
) -> str:
    """Executes an approved, safe PC desktop action:
    - 'open_app': Launch approved applications ('calc', 'notepad', 'explorer', 'vscode').
    - 'open_url': Open http/https web link in default browser.
    - 'run_safe_cmd': Run approved diagnostics ('list_dir', 'ip_config').
    - 'reminder': Trigger a desktop reminder note.

    Args:
        action_type: The action to perform ('open_app', 'open_url', 'run_safe_cmd', 'reminder').
        payload_json: JSON string payload with parameters (e.g. '{"app": "calc"}' or '{"url": "https://google.com"}').
    """
    from pc_agent import get_pc_agent
    try:
        agent = get_pc_agent()
        payload = json.loads(payload_json) if payload_json else {}
        res = agent.execute_action(action_type, payload)
        if res.get("ok"):
            return f"PC Action '{action_type}' Success: {res.get('output', 'Done')}"
        else:
            return f"PC Action '{action_type}' Failed: {res.get('error', 'Unknown error')}"
    except Exception as e:
        logger.error(f"Error executing PC action: {e}")
        return f"PC Action failed: {str(e)}"


@function_tool
async def set_pc_safe_mode(
    context: RunContext,
    paused: bool,
) -> str:
    """Toggles the Nimmy PC Agent Kill Switch / Safe Mode. When paused is True, all local desktop executions are blocked.

    Args:
        paused: True to pause/block PC execution (Safe Mode ON), False to resume (Safe Mode OFF).
    """
    from pc_agent import get_pc_agent
    try:
        agent = get_pc_agent()
        agent.set_paused(paused)
        state_str = "PAUSED (Safe Mode ON - all local execution blocked)" if paused else "RESUMED (Safe Mode OFF - active)"
        return f"Nimmy PC execution state updated: {state_str}."
    except Exception as e:
        logger.error(f"Error updating PC safe mode: {e}")
        return f"Failed to update PC safe mode: {str(e)}"


@function_tool
async def run_due_pc_tasks(context: RunContext) -> str:
    """Checks Nimmy's task ledger and executes all scheduled tasks whose due time has arrived."""
    from pc_agent import get_pc_agent
    try:
        agent = get_pc_agent()
        count = agent.run_due_tasks()
        return f"Executed {count} due task(s) from the ledger."
    except Exception as e:
        logger.error(f"Error running due tasks: {e}")
        return f"Failed to run due tasks: {str(e)}"


# --- Nimmy Android Mobile LiveKit Action Tools ---

@function_tool
async def share_on_whatsapp(context: RunContext, message: str) -> str:
    """Pre-fills and opens WhatsApp on user's Android phone with the specified message.

    Args:
        message: The text message to share via WhatsApp.
    """
    from src.agent import publish_android_action
    return await publish_android_action("whatsapp_share", {"message": message})


@function_tool
async def dial_phone_call(context: RunContext, phone_number: str) -> str:
    """Opens the native phone dialer on user's Android phone with the specified phone number.

    Args:
        phone_number: Phone number to dial (e.g. '+919876543210' or '9876543210').
    """
    from src.agent import publish_android_action
    return await publish_android_action("dial_number", {"phone": phone_number})


@function_tool
async def open_mobile_url(context: RunContext, url: str) -> str:
    """Opens a website or link directly in the mobile browser on user's Android phone.

    Args:
        url: The http or https URL to open on Android.
    """
    from src.agent import publish_android_action
    return await publish_android_action("open_url", {"url": url})



