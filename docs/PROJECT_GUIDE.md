# Nimmy project guide and function dictionary

For the practical Hinglish explanation, see
[Nimmy: project ka poora practical guide](PROJECT_OVERVIEW_HINGLISH.md).

Reviewed for the 11 December 2026 development continuation on draft PR #8. This describes
the repository and implemented contracts, not a claim that every roadmap item
or the previously downloadable APK is current. Use the accompanying
[audit and status report](PROJECT_AUDIT_2026-12-11.md) for exact verification.

Current source: `91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac`. The general
workflow's seven jobs and the gateway workflow passed. Android analysis was
clean, all **436 Flutter tests** and the native checks passed, and the debug
APK built on its first attempt in **314 seconds**. The
[current evidence index](evidence/2026-12-11-purple-companion/README.md) records
the Purple AI, direct-Home and sign-up continuation alongside its earlier runs.

**Current APK:** the
[local-mode PR debug artifact](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435/artifacts/16503831115)
from Android run
[`48750371435`](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435)
passed hosted `apksigner` v2 verification. Its downloaded size/hash match CI,
and all nine packaged companion/viewer/Flutter portrait files match the source.
The APK is **272,723,659 bytes**, SHA-256
`9429875ffc51b3629964dd356ff48725645e8f499de1fb2ec86eb0048d06206e`.
The artifact expires **18 December 2026 at 14:41:04 IST (09:11:04 UTC)**.
This is not a promoted release or a cloud-configured build; live-provider and
physical-phone acceptance remain open.

Its signer differs from the recorded 1.2.0/1.1 preview certificates and the
certificate extracted from the older `cf63379` APK. A normal in-place update
over those builds is unsupported. **Keep an older installation if it contains
valuable data; do not uninstall it merely to try this build.** A supported data
migration has not been verified. Signature verification ran in hosted CI;
local checks independently verified the downloaded bytes and certificate
metadata, without a local `apksigner` run.

The 11 December `cf63379` checkpoint, with 395 Flutter tests and its older local
debug APK, remains
[historical evidence](evidence/2026-12-11-project-upgrade/README.md); that APK
predates Purple AI and direct Home. The published 1.2.0 release is also separate.

## 1. What the project is for

Nimmy is a personal Android assistant combining voice/text conversation with an
owner workspace: tasks, projects, goals, habits, calendar, reminders, notes and
memory. The Android app is the primary product. The web app and server services
are separate clients/components with their own integration requirements.

Three kinds of work must be distinguished:

| Kind | Example | Where the result comes from |
| --- | --- | --- |
| Local workspace operation | Save a typed note; complete a task | Owner-scoped local repository and the operation result |
| General AI conversation | Ask a question | Configured personal provider or authenticated AI gateway |
| Device/external effect | Schedule an Android notification; open an SMS draft | Native/provider acknowledgment and, where relevant, later observed delivery |

A visible button, a saved record, a server's health response and an observed
phone action establish different things. The UI and documentation must say which
one actually happened. Master Control makes existing capabilities easy to find;
it does not supply missing provider credentials or turn a prototype into an
operational integration.

## 2. Repository map

| Location | What it contains | Why it exists |
| --- | --- | --- |
| `apps/mobile` | Flutter screens, Dart models/repositories, Android Kotlin bridges, mobile tests and wake assets | Primary personal assistant and device interaction |
| `apps/web` | Next.js/React workspace, same-origin API proxy, chat and controlled-tool clients | Browser companion; authentication integration remains a distinct gate |
| `services/ai-brain` | FastAPI API, SQLite owner store, intent/model orchestration, proposals, audit, memory, skills, voice token issuance | Full server-side assistant and controlled actions |
| `services/nimmy-cloud-gateway` | Small stateless FastAPI service for Vercel | Authenticated owner chat without granting remote device/tool actions |
| `services/voice-agent` | LiveKit speech transport worker and bounded data protocol | Remote speech recognition/playback transport for the full backend |
| `services/gateway` | Optional Go reverse proxy and legacy WebSocket prototype | Optional service routing; not required by Android chat-only mode |
| `services/performance` | Rust DSP, vector math and C ABI helpers | Native computation library; a compiled helper is not proof of mobile integration |
| `database/migrations` | PostgreSQL/Supabase product schema and ownership policies | Versioned cloud schema, separate from Android Hive and server SQLite |
| `database/tests` | Disposable PostgreSQL bootstrap and ownership regressions | Execute migrations and test owner/anonymous behavior without production data |
| `tools/wakeword` | Training/evaluation scripts, licenses, model contracts and evidence | Reproducible experimental wake-classifier development |
| `packages/companion-viewer` | Android's offline browser adapter, protocol tests and deterministic bundle build | Reuse the same 3D runtime without a CDN or extra persistent renderer |
| `tools/companion` | GLB preparation, real-model portraits, asset manifest and verification | Preserve model provenance and keep web/Android asset copies identical |
| `scripts`, `.github/workflows` | Build, verification, cloud config, preview promotion and CI | Reproducible evidence and controlled delivery |
| `docs`, `releases` | Architecture, API, checklists, evidence and selected preview manifest | Explain behavior and distinguish source, build and device acceptance |

The `91bceb2` [source snapshot](evidence/2026-12-11-purple-companion/final-source-inventory.json)
contains **748 tracked files**, with **110 changed paths** against `d813114`.
These measure repository size and change scope, not completion percentage or
roadmap acceptance. The earlier project-upgrade audit baseline recorded **627
tracked files**, including **192 mobile files**, **46 web files** and **207
documentation/evidence files**; its inventory remains in the historical
project-upgrade evidence folder.

## 3. How a request moves through Nimmy

```mermaid
flowchart TD
    U["Owner input: screen, text or voice"] --> M["Android controller"]
    M --> L["Local intent or direct form"]
    M --> C["General conversation"]
    L --> R["Bound action and result"]
    R --> V["Owner vault and native adapter"]
    C --> P["Personal provider or authenticated gateway"]
    P --> A["Bounded assistant reply"]
    V --> S["Actual result shown and audit recorded"]
    A --> S
```

### Opening the app

Bootstrap loads configuration and identity, chooses the owner-local encrypted
vault and constructs the controller/services. Startup enters Home directly on
an unlocked foreground phone. Nimmy has no separate app password, and its
optional app lock defaults off. Enabling it adds an Android device-credential
or supported strong-biometric check; changing the setting requires the same
phone-owner verification. Leaving the foreground hides the private screen and
stops private audio. Returning rechecks the current native session without
automatically starting a microphone or wake session. Changing owner invalidates
stale callbacks and opens the new owner's context. Repository cloud sync is
paused; logging into Supabase does not by itself synchronize local records.

Cloud sign-up distinguishes an accepted authenticated session from a request
awaiting email confirmation. The latter keeps the account screen open on Sign
In, preserves the email and clears the password. If a confirmation message
arrives, open its link, return to Nimmy and sign in. The app does not claim an
email was delivered or an account is logged in without the corresponding
result. See [the live gateway plan](CLOUD_GATEWAY_DEPLOYMENT_PLAN.md) for the
remaining server/account setup.

### Saving from a form

The form snapshots its input, starts one save and waits for the result. A pending
state prevents duplicate submission. The upgraded note form uses a typed note
operation tied to that note; it cannot confirm an unrelated conversation
proposal. Task/project/goal/habit create and task-edit forms keep their input
when persistence fails. Success is shown only after a successful result.

### Acting on an AI interpretation

Supported commands become proposed actions. Review identifies the owner,
arguments and target. The full backend binds approval to a proposal/hash and
one-use token, then executes and stores the result. A retry retrieves the same
result when the original action already committed. Android's local/native
effects and local audit do not all share a single atomic database transaction;
their documented result/warning boundaries remain relevant.

### Asking a general question

The Android chat-only path sends bounded user/assistant chat history to the
configured HTTPS gateway with the current owner's access token. The gateway
verifies identity against Supabase and its explicit owner allowlist, calls the
configured Gemini model, removes thought parts and returns a text reply. Private
workspace/action context is not part of this chat-only request. It returns no
tool execution authority. Stop/logout invalidates late replies and cancels the
outgoing request where supported.

The full AI Brain has a broader API with controlled tools and voice-token
issuance. It is not interchangeable with the stateless chat-only service.

### Voice

An experimental local wake classifier recognizes the configured phrase while
Nimmy is foreground, owner-unlocked and explicitly started. A microphone lease
coordinates wake capture, command recognition and recording. Device speech and
LiveKit are separate transports. A wake detection is neither identity proof nor
approval for an action. Background/screen-off wake and complete barge-in remain
outside the verified contract.

## 4. Master Control and everyday modules

Open **Home → Master Control** or **More → Master Control**. Search matches module
names and English/Hinglish aliases such as `kaam`, `yaad`, `aadat` and `awaaz`.
The catalog contains 23 entries in six groups, including Purple AI companion. Detailed destinations and
availability rules are in [MASTER_CONTROL.md](MASTER_CONTROL.md).

| Module | Actual purpose | Dependency or remaining limit |
| --- | --- | --- |
| Chat/Voice | Text and spoken interaction | General AI needs a configured provider/gateway |
| Tasks/Projects/Goals/Habits | Local productivity records and progress | Cloud goals/habits and conflict-safe sync remain unfinished |
| Missions | Project-like missions and task steps | Local workspace behavior |
| Calendar | Local agenda and event editing | External calendar integration is separate |
| Reminders | Saved intent, owner-bound scheduling and startup reconciliation | Autonomous reboot/timezone recovery and physical delivery remain separate gates |
| Notes/Memory | Typed notes and saved memory search/editing | Android notes are memory records; web/server notes use a separate store |
| Recordings | Explicitly started audio notes | Background daemon and audio-to-text ingestion remain separate |
| Messages | Open an SMS draft | Final recipient selection/send happens in the external SMS app |
| App launcher | Launch supported Calendar, Clock or Settings apps | Not arbitrary application automation |
| Automations | Full-backend rule management/manual due-run | No durable background business-action worker yet |
| Analytics/Activity | Local record counts and action history | Counts are not independent performance measurements |
| Bubble Studio | Companion appearance/motion | Physical performance/battery acceptance remains open |
| Permissions/Settings/Account | Explicit permission controls and effective preferences | Unsupported settings must stay visibly unavailable |

The panel's direct controls change actual persisted voice-reply/bubble/wake
preferences or cancel the current AI interaction. Configuration indicators show
what is configured; they are not continuous live-provider health checks.

## 5. Function and responsibility dictionary

Paths in the mobile rows below are relative to `apps/mobile/lib`.

| Component/function | Input → output | Responsibility |
| --- | --- | --- |
| `core/bootstrap/app_bootstrap.dart` | App configuration/current owner → constructed app context | Select services and owner-local repository |
| `core/router/app_router.dart` | Route and query → screen | `/control` and direct `/tasks?tab=...` navigation |
| `ProductivityTab.fromQuery` | Query value → known tab/fallback | Stable task/project/goal/habit deep links |
| `NimmyController.submitCommand` | User text → parsed response/proposal | Coordinate local intent and permitted AI paths |
| `NimmyController.confirmPending` | Expected proposal → execution result | Confirm the exact reviewed action |
| `NimmyController.saveNote` | Typed content → result | Save that note without confirming shared chat state |
| `NimmyController.createTask/createProject/createGoal/createHabit` | Form fields → persisted records | Direct productivity changes with audit/result handling |
| `NimmyController.toggleTaskCompletion/toggleHabitToday` | Existing record → changed completion state | Update completion, including clearing nullable timestamps |
| `NimmyController.cancelActiveInteraction` | Active request generation → invalidated/canceled request | Ignore late AI callbacks after stop/session change |
| `NimmyController.invalidateOwnerSession` | Closing owner session → inactive controller | Prevent stale owner operations |
| `NimmyController.aiGatewayConfigured/chatOnlyGateway/supportsAutomations` | Constructed client → capability flags | Availability based on configured API contract |
| `core/network/api_client.dart` | Request/token → bounded HTTP response | Transport, cancellation and authenticated API access |
| `CompanionSettingsController` | Preference update → persisted settings/result | Effective device-scoped companion preferences |
| `AuthService` | Sign-in/restore/SDK events → identity and stored session | Authentication lifecycle; owner app lock is separate |
| `AuthService.signUp` / `SignUpOutcome` | Account form → authenticated or confirmation-required result | Admit only a saved session; keep Sign In open when confirmation is pending |
| `AuthService.bindOwnerTransitionCleanup` | Active owner lease → awaited transition cleanup | Revoke old native reminder authority before completed logout/new-owner admission |
| `NativeReminderScheduler` | Owner-local reminder → acknowledged schedule/cancel/restore | Reconcile future records against actual native accepted times |
| `ReminderAuthority` / `ReminderAlarms` | Owner/epoch/reminder/revision → delivery or rejection | Persistent native owner policy, complete intent identity and scoped notification cleanup |
| `OwnerLockService` | Bound native session and optional app-lock outcome → current access | Direct Home, optional OS verification and lifecycle concealment |
| `OwnerLockService.suspend/resume` | App lifecycle → denied access or fresh native observation | Conceal before background and reject stale admission on return |
| `OwnerLockService.setAppLockEnabled` | Explicit preference → acknowledged OS verification and stored setting | Change optional lock without inventing a separate app password |
| Android `OwnerAccessPolicy` | Session, verification revision and foreground/phone state → admission | Reject stale sessions and acknowledge preference persistence |
| `CompanionViewController.attach/update/rotate/zoom/resetView/dispose` | Bounded visual state and camera input → native viewer updates | Bind one platform view, relay actual assistant state, and clean up on exit |
| `apps/web/src/lib/purpleCompanionRuntime.ts::createPurpleCompanion` | Packaged GLB, container and visual state → renderer handle | Shared web/offline model loading, camera, motion, pause and cleanup |
| `validateEmbeddedGlb` / `disposeCompanionObject` | Model bytes / owned scene → validation or released GPU resources | Keep model resources embedded and release owned geometry/textures |
| `WakeWordService`/`VoicePreferenceStore` | Explicit opt-in/native result → wake preference/run state | Owner preference and wake activation boundaries |
| `services/ai-brain/.../supabase_auth.py::verify_supabase_user` | Access token → verified subject or typed error | Shared API/voice auth; distinguish outage, bad identity and rejected credentials |
| `services/ai-brain/.../storage_store.py::NimmyStore` | Owner-scoped operation → SQLite records/result | Persistent full-backend records and transactions |
| Full-backend proposal ledger/executor | Reviewed proposal/token → durable result/audit | Prevent argument changes, foreign approvals and duplicate action execution |
| `services/voice-agent/app/protocol.py` | Incoming/outgoing data → validated bounded message | Type/version/request-ID validation and serialized UTF-8 packet limits |
| `apps/web/src/lib/api.ts` | Browser operation → data or classified failure | Auth/offline/rate-limit outcomes and exact cancellation acknowledgment |
| `apps/web/src/lib/paperNotes.ts` | Note draft/proposal → reviewed save lifecycle | Real backend note persistence and stable retry identity |
| `scripts/build_cloud_apk.py::public_configuration` | Three public environment fields → fixed allowlisted Dart defines | Chat-only client configuration without server credentials |
| `write_public_configuration` | Validated fields/new path → exclusive temporary JSON file | Share public config with the verified CI builder |
| `scripts/ci/build_android_debug.sh` | Verified source/config → APK or original failure | Retry only the specific dependency-rate-limit failure |
| `scripts/check_cloud_gateway.py` | Configured endpoint/optional owner tokens → redacted probe result | Live checks without echoing tokens/provider text |
| `scripts/ci/publish_android_preview.py` | Reviewed artifact manifest → verified preview assets | Exact source/hash/signature provenance and no asset replacement |

This is a dictionary of important responsibilities, not an assertion that every
function in the repository has been independently executed.

## 6. Data dictionary and storage boundaries

| Term/field | Meaning | Important relationship |
| --- | --- | --- |
| Auth subject | Verified Supabase account ID | Distinct from the product profile row ID |
| `users.id` | Product profile primary key | Cloud product rows reference this value |
| `users.auth_id` | Link to the verified auth subject | RLS resolves ownership through this link |
| Product `user_id` | Owning profile for a row | Never treat an arbitrary client-supplied ID as authentication |
| Proposal/request ID | Identity of one action attempt | Used to bind review, cancellation and retry |
| Arguments hash/approval token | Binding to reviewed operation | Stops approving one action and executing another |
| Owner session generation | Lifetime of one active app context | Late callbacks cannot cross an owner/session change |
| Completion timestamp | Time a task/habit was completed | Reopening/unchecking must explicitly clear it |
| Scheduled flag | Recorded scheduler acceptance | Does not prove notification delivery or survival after reboot |
| Gateway configured | API client exists with valid configuration | Does not prove deployment reachability/model access |
| `cloud_ai_configured` build field | Public AI configuration embedded in the APK | Does not mean record synchronization or live acceptance |

Android's encrypted Hive vault, the full backend's SQLite database and the
PostgreSQL schema are separate stores. There is no completed universal sync
protocol joining them. The Vercel chat gateway is stateless. RLS protects rows
when requests run as normal database roles; privileged service roles remain a
different boundary and must stay server-side.

## 7. Build and run paths

### Android

Use the exact Flutter revision, Java 17 and Android SDK configuration in
`.github/workflows/android-primary.yml`. PR checks build the default local APK.
The manual workflow accepts `build_mode=cloud` with the three documented public
repository variables. The same analyzer, native and Flutter tests run before
building. Local/cloud artifacts have different names and record source/mode.

See [the gateway build guide](../services/nimmy-cloud-gateway/README.md) for exact
inputs. A configured build is not successful owner login/provider acceptance.
The existing release publisher is for the local preview contract; cloud preview
promotion needs its own reviewed provenance extension.

### Development containers

`docker compose up --build` starts the AI Brain and web development server.
The new Dockerfiles provide the previously missing build recipes. The web proxy
targets `http://ai-brain:8000`, host ports bind to loopback, and SQLite data lives
in the `nimmy-brain-data` volume. Only the public Supabase anon/publishable key is
mapped into the browser configuration. The backend continues to require auth.

The optional `gateway` and `voice` profiles select their corresponding services.
The voice profile requires actual LiveKit configuration. The Go WebSocket path
is still a prototype and is not the supported Android voice transport. Container
definition validation and an actual image/startup test are different gates; see
the audit's results before relying on this development stack.

Set an explicit `GEMINI_MODEL` for a Gemini deployment and configure the intended
owner/provider settings. Browser owner sign-in/session refresh remains unfinished;
running containers alone does not add that flow. Avoid removing the named data
volume if it contains useful development records.

## 8. Documentation dictionary

| Document | Use it for |
| --- | --- |
| `README.md` / `DOWNLOAD_APK.md` | Existing downloadable preview and installation constraints |
| `PROJECT_GUIDE.md` | Project purpose, architecture, functions and storage vocabulary |
| `PROJECT_AUDIT_2026-12-11.md` | Current upgrade, evidence and outstanding gaps |
| `MASTER_CONTROL.md` | Exact central-panel modules, routes and effective controls |
| `REMINDER_OWNERSHIP.md` | Owner/epoch scheduling, startup recovery and Android acceptance boundaries |
| `PURPLE_AI_COMPANION.md` | Actual uploaded model, shared renderer, offline Android viewer and remaining device checks |
| `evidence/2026-12-11-purple-companion/README.md` | Current source, hosted software/rendering checks, APK integrity and signature evidence |
| `API.md` | Server endpoint/request contracts |
| `FEATURE_CHECKLIST.md` | F01–F43 acceptance backlog |
| `DEVELOPMENT_ROADMAP.md` | Dependency order for remaining engineering work |
| `QA_CHECKLIST.md` | Failure, device and release acceptance scenarios |
| `WAKE_WORD_MODEL.md` | Actual model provenance/evaluation and unsupported behavior |
| `evidence/` | Revision-specific raw commands, CI and artifact records |

Historical phase documents may describe earlier checkpoints. Use the dated
audit and exact source/artifact evidence for current status. A test pass applies
to its recorded revision and boundaries; a downloaded older APK does not gain
new source features until a new verified build is installed.
