# Nimmy Master Control

**Scope:** Android application control panel, reached from Home or More at
`/control`. This centralizes existing capabilities in the primary Flutter app.
Feature status remains **IN_PROGRESS** until the applicable software and
physical-device gates are recorded.

## Purpose

The app previously spread daily tools across Home, the five bottom tabs, More,
Settings and Bubble Studio. Master Control provides one searchable directory
and direct access to effective preferences, without changing how an owner
session authorizes a tool or Android grants a permission.

Routine navigation and preference changes require one deliberate user action.
Existing task/project/goal/habit forms retain their direct Save or Complete
actions. AI-generated mutations and destructive operations retain their
existing review paths. The stored `confirmBeforeActions` field is not exposed
as a working bypass: the execution system does not consume that setting.

## Modules and destinations

| Module | Destination | Actual function and dependency |
| --- | --- | --- |
| Talk / chat | `/voice` | Existing text/voice conversation and local command review. General AI needs a configured personal provider or authenticated gateway. |
| AI connections | `/settings` | Existing provider, model and response-preference controls. Saving a connection does not verify a provider response. |
| LiveKit voice | `/voice?transport=livekit` | Requires the full AI Brain and LiveKit server setup; unavailable through the chat-only gateway. |
| Recordings | `/tools/recordings` | Explicit user-started Android audio notes. The current recorder stops when leaving/pausing its screen. |
| Tasks | `/tasks?tab=tasks` | Existing local task list, create/edit/complete/delete flows. |
| Projects | `/tasks?tab=projects` | Opens the Projects tab directly. |
| Goals | `/tasks?tab=goals` | Opens the Goals tab directly. |
| Habits | `/tasks?tab=habits` | Opens the Habits tab directly. |
| Missions | `/missions` | Editable mission projects and their task steps. |
| Calendar | `/calendar` | Nimmy's local agenda; external-calendar sync is separate. |
| Reminders | `/reminders` | Existing reminder list and reviewed scheduling changes. |
| Memory | `/memory` | Saved memory search and management. |
| Notes | `/notes` | Existing note editor over memory records; not a separate synchronized store. |
| Messages | `/tools/messages` | Opens an SMS draft; the user chooses a recipient and sends in the SMS app. |
| App launcher | `/tools/launcher` | Supported Android Calendar, Clock and Settings launchers. |
| Automations | `/tools/automations` | Full AI Brain rules and manual due-run controls. Not supported by the stateless chat-only service. |
| Analytics | `/tools/analytics` | Counts from current local productivity records. |
| Activity | `/audit` | Recorded tool/action history. |
| Purple AI companion | `/companion` | The uploaded character in an offline Android 3D viewer; rotate, zoom, reset, loading/error portrait and retry. |
| Bubble Studio | `/bubble-studio` | Select Purple AI or classic appearance and adjust effective motion/companion settings. |
| Permissions | `/permissions` | Read status, then request a permission only from an explicit user action. |
| Account and Settings | `/auth`, `/settings` | Existing owner login, lock and effective app settings. |

Search covers control names and relevant aliases. It does not search or upload
private record contents. Placeholder Magic Tools cards are not active control
entries. Future integrations, unrestricted application control, background
wake and cloud sync are not implied by this directory.

## Direct controls

- **Spoken replies:** update the existing persisted voice-response preference.
- **In-app bubble:** update the existing floating-bubble preference.
- **Wake opt-in:** use the wake service's result and owner preference store;
  the model, foreground/unlocked state and Android permissions still apply.
- **Stop current AI request:** cancel the active controller interaction. This
  does not claim to stop the microphone, speech playback or recorder, or undo
  an operation already committed.

Preference changes expose pending/failure state and prevent overlapping taps.
Companion appearance/TTS preferences remain device-scoped; wake preference and
private conversation state retain their existing owner boundaries.

## Capability and routing contract

`NimmyController.aiGatewayConfigured` reports the presence of a configured API
client. `chatOnlyGateway` identifies the restricted conversation mode.
`supportsAutomations` means a full AI Brain client is configured; it does not
prove backend reachability, authorization or successful automation execution.

Repository `cloudConfigured` / `isLocalOnly` flags are not used as an AI health
indicator. A last successful gateway request is historical request evidence,
not continuous health monitoring. A personal-provider service instance alone
does not establish that credentials were saved.

`ProductivityTab.fromQuery()` accepts `tasks`, `projects`, `goals` and `habits`.
Unknown or absent values open Tasks. `TasksScreen.didUpdateWidget()` updates
the selected tab when the query changes on a retained route. Existing `/tasks`
links and the five bottom-navigation destinations remain supported.

Master Control shares the shell navigator with its Home/More entry points and
productivity destinations. Its own page hides the bottom bar; opening Tasks,
Calendar or Memory restores that destination's normal bar. Back returns to the
same control page and search text, then to the original entry page. Existing
root-modal destinations such as Activity return to that same panel as well.
A direct `/control` link with no previous page exposes a Home button.

The More screen also gates full-backend-only entries. This avoids offering a
second apparently available path to unsupported chat-only endpoints.

## Implementation dictionary

| File / symbol | Responsibility |
| --- | --- |
| `features/control/master_control_screen.dart` | Central surface, current state, search and real preference/action callbacks. |
| `features/control/control_catalog.dart` | Grouped module destinations and searchable English/Hinglish control aliases. |
| `core/router/app_router.dart` | `/control` route and productivity-tab query handling. |
| `features/dashboard/dashboard_screen.dart` | Home entry point. |
| `features/more/more_screen.dart` | More entry point and capability-aware secondary directory. |
| `features/tasks/tasks_screen.dart` / `ProductivityTab` | Direct selection of the existing four productivity views. |
| `core/state/nimmy_controller.dart` | Existing owner-scoped operations plus read-only client-capability getters. |
| `CompanionSettingsController` | Existing preference persistence and error reporting. |
| `WakeWordService`, `VoicePreferenceStore` | Existing explicit wake activation, outcome and owner preference persistence. |

Paths above are relative to `apps/mobile/lib`.

## Acceptance

The current change's commands, raw results, exact source revision and changed
files belong in `docs/evidence/2026-12-11-master-control/README.md`.

- Home and More both open Master Control; Back returns predictably.
- Search and clear/empty states work without reading private records.
- Projects, Goals and Habits open the intended real tab and creation flow.
- Unconfigured/chat-only/full-backend modes show truthful available controls.
- Opening the panel does not request permissions, start audio or run a tool.
- Direct settings update their real stores and show failures without fake success.
- Rapid taps and invalidated owner sessions cannot apply unintended changes.
- Narrow screens, large text and reduced-motion settings remain usable.
- Existing owner, controlled-action and chat-only regressions still pass.
- Device voice, wake, native recording and safe installation/update need physical
  Android evidence; a host widget test is not that evidence.
