# Nimmy cloud gateway: reviewable deployment plan

**Status: PLAN ONLY. No deployment, remote setting change, account creation, email, token creation, or live model request has been performed.**

The proposed result is an owner-authenticated, non-streaming Gemini conversation in the existing Android app. Android's device speech recognition and text-to-speech provide the spoken interaction. This deployment does not turn the gateway into the full AI Brain, enable browser sign-in, synchronize business records, or supply server-side audio streaming.

## 1. Confirmed live starting point

| Item | Read-only observation | Consequence |
| --- | --- | --- |
| Vercel team | `team_Jb64itb5auvBNaEPIcqGKTUw`, slug `manish63018-3859s-projects`, display name `manish63018-3859's projects` | Create the new project in this team explicitly. |
| Vercel gateway project | No `nimmy-cloud-gateway` in the team's project listing | A dedicated project is needed. |
| Historical gateway origin | `https://nimmy-cloud-gateway.vercel.app/health` and `/ready` both returned HTTP 404 | Do not put this hostname into a new APK unless the new project actually receives and verifies it. |
| Existing Vercel `web` project | Latest production deployment is `ERROR`; no project environment variables were returned; source paths appear unrelated to Nimmy | Do not repurpose it. Its project/domain identity is not a Nimmy deployment. |
| Supabase | `Nimmy AI`, project ref `cipjrblmfgirkbrxaxke`, origin `https://cipjrblmfgirkbrxaxke.supabase.co`, region `ap-south-1`, status `ACTIVE_HEALTHY` | Reuse this existing project for owner authentication. |
| Supabase public configuration | An enabled modern publishable key and an enabled legacy anon key are available | Prefer the existing modern publishable key. No key value belongs in this plan. |
| Supabase Auth | Aggregate query returned 0 users, 0 anonymous users, 0 confirmed-email users | No real owner subject exists to allowlist yet. |
| Supabase data schema | Six `nimmy_*` public tables have RLS enabled; one live custom migration is recorded | This differs from the repository's complete migration history. No schema change is needed for stateless chat, and no migration is proposed. |

The Supabase issues tool returned no warnings and reported complete health/security/performance coverage. That observation does not establish a successful owner sign-in, cross-owner data test, or cloud synchronization.

## 2. Exact proposed Vercel project

| Setting | Intended configuration |
| --- | --- |
| Project name | `nimmy-cloud-gateway` |
| Team | `team_Jb64itb5auvBNaEPIcqGKTUw` |
| Repository | `Mannish2323/Nimmy` |
| Root Directory | `services/nimmy-cloud-gateway` |
| Application | FastAPI; `app.py` exports the `app` instance |
| Python | 3.12, selected by the existing service `.python-version` |
| Runtime dependencies | Existing `requirements.txt`: FastAPI 0.166.0, HTTPX 0.29.0, Pydantic 2.14.4 |
| Install behavior | Vercel's Python dependency installation from the service requirements file |
| Build command | No custom command; no npm/Next.js build |
| Output directory | Unset |
| Function maximum duration | 60 seconds, explicitly verified in deployed function configuration |
| Source | Reviewed, published `91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac` on `feat/live-chat-supabase-vercel`; all three hosted workflows passed. Verify the actual deployment source SHA. |
| Production URL | Use the actual domain returned for this new project; verify TLS and both health paths before using it in the APK |
| Deployment protection | Production API must be reachable by the mobile client without a Vercel browser login. Preserve the application's Supabase bearer and owner checks. Review preview protection separately. |

Vercel documents the `app.py`/`app` entrypoint, requirements-based dependency handling, and `.python-version` support. A 60-second platform limit leaves room around the service's bounded 5-second Auth request and 30-second model request. It does not remove the app's own deadlines or guarantee a cold-start/network latency target.

Do not use an import operation that silently deploys an unreviewed default branch. Create/configure the intended project, then deploy the selected Git source. The Vercel Git deployment shape supports an explicit source `sha` alongside the repository and branch; metadata-only `commitSha` is not a substitute for pinning the actual source.

The selected deployment source is `91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac`.
General run `48750371444`, gateway run `48750371438` and Android run
`48750371435` passed. The current local-mode APK passed 436 Flutter tests,
compiled, passed hosted signature verification and matched independently
downloaded source/model hashes. This establishes the reviewed client/service
source and build, not a live gateway deployment. See the
[final evidence](evidence/2026-12-11-purple-companion/README.md).
The gateway files remain unchanged from their earlier reviewed implementation;
confirm these hashes when deploying the selected source:

| File | SHA-256 |
| --- | --- |
| `services/nimmy-cloud-gateway/app.py` | `9b8503ccd11ba7253089b6029a329ed0fccb953b07f0980ca33dd16713d4e59f` |
| `services/nimmy-cloud-gateway/requirements.txt` | `88fed17a11517dbcb5a3f5348af690bcb725f92b6647729548f2d70e7df659fa` |
| `services/nimmy-cloud-gateway/.python-version` | `7b55f8e67b5623c4bef3fa691288da9437d79d3aba156de48d481db32ac7d16d` |

## 3. Required server environment names

Configure only the intended production environment initially. Do not copy an unrelated project's settings.

| Environment name | Purpose and handling |
| --- | --- |
| `SUPABASE_URL` | Existing Nimmy project's HTTPS origin. |
| `SUPABASE_ANON_KEY` | Existing public publishable key. The legacy variable name is retained; the code accepts a modern publishable key. |
| `NIMMY_OWNER_SUBJECTS` | Exact trusted Supabase Auth user ID for the intended owner; leave unset during the initial closed bootstrap. |
| `GEMINI_API_KEY` | Server-only provider credential, supplied through Vercel's secure configuration or an approved private credential flow. |
| `GEMINI_MODEL` | Explicit supported text-generation model ID; no implicit default. |

No service-role key is required. Owner access tokens are runtime sessions, not build or Vercel configuration. Provider credentials must never enter Dart defines, public repository variables, browser `NEXT_PUBLIC_*` fields, Git commits, or this document.

### Current provider/model choice

Proposed initial model: **`gemini-3.5-flash-lite`**, subject to access checks on the actual Google account. Current official documentation lists it as a stable text-output model with minimal thinking by default and low-latency positioning. This is a practical starting point for short conversational responses within the current 30-second deadline. It has no Live API or audio-output capability; this plan uses device speech.

The gateway calls the Gemini Developer API's `v1beta/models/{model}:generateContent` with the server credential in `x-goog-api-key`. Verify the selected model's availability and supported generation method under that credential before the owner chat check. Do not use a Vertex-only credential or a Live/TTS-specific model in this text endpoint.

There is one compatibility item to keep explicit: the reviewed request sends `temperature: 0.4` and `maxOutputTokens: 768`. Current 3.5 Flash-Lite migration guidance says sampling parameters are deprecated and ignored, with rejection possible in future generations. This is not evidence that the chosen current model fails; it does mean the temperature must not be presented as an effective control. Removing it is a small future code change requiring its own review. Default minimal thinking makes this model a better fit for the existing small output budget than selecting a high-thinking model blindly. A nonempty usable live answer remains required.

Do not use the deprecated `gemini-2.5-flash` alias as an implicit fallback. Do not silently switch models after a failure. Record provider access, quota, billing/data-use choices, and the actual tested model. A short smoke request may be billable under the selected account; no paid-plan upgrade is part of this plan.

## 4. Owner signup and activation sequence

This sequence resolves the real dependency: the current local APK has no Supabase build configuration, while the owner's Auth ID does not exist yet.

1. **Review and approve this concrete change set.** The scope is one new gateway project, its required configuration, one cloud-configured Android build, owner registration on the user's device, allowlist activation, and bounded acceptance checks. No live database migration is included.
2. **Create the new gateway and perform a closed bootstrap deployment.** Set the known public Auth configuration and provider configuration as available; leave `NIMMY_OWNER_SUBJECTS` unset. `/health` must return 200 for `nimmy-cloud-gateway`. `/ready` should return 503 with `owner_unconfigured` (and `model_unconfigured` if the provider is still pending). This is an expected incomplete bootstrap, not a live-chat pass. Chat cannot reach Gemini without a configured and verified owner.
3. **Use the returned, verified gateway origin to prepare the public cloud build configuration.** Run the reviewed Android workflow with `build_mode: cloud` after the public repository variables below are configured. Preserve the build's source SHA, artifact, and APK SHA-256.
4. **The user registers on the phone.** Open Settings → Account → Create Account. The email is the owner identity being requested separately. The user enters the password in the app, not in chat. If Supabase requires email confirmation, the app stays unauthenticated until the email is confirmed and the user signs in. Confirm the project's email-confirmation/redirect behavior if that step is blocked; do not fabricate a completed session or insert records directly into `auth.users`.
5. **Verify the owner identity from Supabase Auth.** Match the newly created account to the intended email, verify its usable nonanonymous identity/session, and read its Auth user ID from the trusted dashboard/API. Do not take an owner ID from a client request body or an arbitrary chat message.
6. **Set the exact owner allowlist and redeploy the same reviewed source.** Read back configuration names and deployment metadata without exposing values. The owner must be admitted only by the server's verified ID comparison.
7. **Run public and authenticated acceptance below.** Keep the service marked unverified for live chat until the owner request produces a usable Gemini reply. Verify device speech separately on the actual phone.

If the user can create the owner through another already configured, supported Auth client, steps 2–4 can be shortened. The existing app signup flow is the concrete supported route; this plan does not invent an invite/password-reset website.

## 5. Public Android build bridge

| GitHub repository variable | Public Dart configuration field |
| --- | --- |
| `NIMMY_PUBLIC_SUPABASE_URL` | `SUPABASE_URL` |
| `NIMMY_PUBLIC_SUPABASE_ANON_KEY` | `SUPABASE_ANON_KEY` |
| `NIMMY_PUBLIC_AI_BASE_URL` | `NIMMY_AI_BASE_URL` |

The existing helper fixes `NIMMY_AI_GATEWAY_MODE` to `chat_only`, `NIMMY_VOICE_TRANSPORT` to `device`, and `NIMMY_TIMEZONE` to `Asia/Kolkata`. It accepts `sb_publishable_…` keys or a well-shaped legacy JWT with role `anon`, and rejects service-role/secret key formats. Classification does not authenticate the key: the real signup and gateway Auth request provide that evidence.

The workflow writes only the selected public fields into a temporary file and passes it as a literal Dart-define argument. Default push/PR builds remain local. A cloud-configured APK is a build result, not proof of owner sign-in, AI availability, or working device speech.

## 6. Acceptance and evidence

| Gate | Expected evidence |
| --- | --- |
| Deployment source/configuration | Correct team/project/root, Python 3.12, pinned source SHA, successful build, actual public origin, function duration 60 seconds. |
| Bootstrap | `/health` 200 and intentionally unconfigured `/ready` 503; no live-chat claim. |
| Activated readiness | `/ready` 200, status `configured`, mode `chat_only`, `live_dependencies_verified: false`. This endpoint checks syntax only. |
| Public rejection checks | `python3 scripts/check_cloud_gateway.py --public-only`: unauthenticated and invalid-token requests rejected; `live_provider_verified` remains false. Run after activation, since the script correctly fails an intentionally unconfigured bootstrap. |
| Actual provider conversation | `python3 scripts/check_cloud_gateway.py` with a current owner session supplied through protected process environment, never a command argument or chat. A nonempty reply of at most 4,000 characters, matching session, no tool calls/proposals, and `actions_executed: false`. |
| Different owner | If an explicitly authorized test account/session is available, the same checker verifies 403. Otherwise record `other_owner_verified: false`/not tested; do not silently create another account. |
| Android | Install the exact cloud APK, sign in, send a typed message, receive a real reply, speak through device STT, hear TTS, and verify Stop/interruption. Record phone model, Android version, permissions, and observed results. |
| Regression boundary | Local helpers and existing contract tests remain distinct from public provider/device evidence. |

The smoke script uses the environment names `NIMMY_AI_BASE_URL`, `NIMMY_SMOKE_ACCESS_TOKEN`, and optionally `NIMMY_SMOKE_OTHER_OWNER_TOKEN`. It emits redacted result flags, never token values, prompts, or provider reply text; it does not follow redirects.

During this planning pass, the existing local helpers were rerun without network or dependency installation:

```text
python3 scripts/test_build_cloud_apk.py -v
Ran 10 tests in 0.021s
OK

python3 scripts/test_check_cloud_gateway.py -v
Ran 9 tests in 0.005s
OK
```

These use fixtures and do not establish deployed provider success.

## 7. Material boundaries and remaining inputs

**Inputs still needed:** the owner's sign-in email (already requested separately), secure provision of a usable Gemini Developer API credential/account, and approval of the concrete new-project deployment/configuration scope above. Passwords and access tokens should not be sent in chat. The publishable Supabase key is already available from the connected project; no replacement key or token creation is required.

Vercel's ability to connect this GitHub repository, Supabase confirmation-mail delivery/settings, and the provider's account-specific model access have not been established by the current read-only inventory. Check each at the relevant step and report a specific access block if it occurs; they are not reasons to request unrelated credentials now.

The gateway has a bounded per-owner rate limiter of 20 attempts/minute **per process**. It is not a global spend or abuse ceiling across Vercel instances. Provider/account quotas and a platform-level limit remain separate operational controls.

The web frontend still lacks a Supabase session/token provider, and its API contract targets the full AI Brain. Pointing its existing base URL at this chat-only gateway would not complete web sign-in or make tasks, memory, workflows, or other full-Brain routes work. Browser chat needs a separate reviewed identity/session and capability-routing slice. No cloud business-data sync, durable worker, retention execution, remote Live voice, wake-word/reboot reliability, or complete roadmap claim follows from this gateway deployment.

## 8. Signup and confirmation readiness review

The current Android bootstrap constructs the pure Dart `SupabaseClient` without a custom Auth flow or callback handler. `AuthService.signUp` supplies no `emailRedirectTo`. Supabase documents that Dart defaults to the implicit flow and that an omitted redirect uses the project's Site URL. In the standard confirmation flow, confirmation occurs at Supabase before the browser redirects; the user can return to Nimmy and create a fresh session through password sign-in. Automatic link return/session admission is not required for this manual path.

Android currently has no Auth `VIEW`/`BROWSABLE` intent filter, URI scheme, app-link declaration, or callback route. The router has `/auth` for its account form. There is no `getSessionFromUrl`, `exchangeCodeForSession`, or email-verification handler. Do not configure a custom mobile callback URI and assume it works.

The earlier form displayed a welcome success and closed even when signup returned no session. Published source `91bceb2` fixes that behavior: `SignUpOutcome` distinguishes an authenticated, securely persisted session from pending confirmation; the pending form stays open on Sign In, keeps the email, clears the password, and conditionally explains opening a confirmation email and returning. It does not claim email delivery or account admission. Five service and three widget regressions were added, preserving the existing widget cases. These passed in the full 436-test hosted Flutter suite, and the corrected client compiled into the verified local-mode APK. Live Supabase signup and confirmation delivery still require the cloud configuration and phone steps above.

**Live Auth metadata remains unverified:** Site URL, redirect allowlist, confirmation/signups settings, confirmation email template, and SMTP/send-hook delivery configuration. The connected Supabase tools expose project/database metadata but no Auth-configuration read endpoint. The read-only dashboard attempt redirected to its sign-in page; no login, email, account, token, or setting change was attempted. Do not substitute documented defaults for this project's observed settings.

Before first-owner acceptance, inspect that metadata and verify actual confirmation delivery and a subsequent password sign-in. If the live Site URL is missing or points to localhost, the smallest redirect improvement for this manual flow is a real Nimmy-controlled landing page with return-to-app sign-in instructions, followed by an approved Site URL or allowed `emailRedirectTo` setting. Implement and verify that page before configuring its address. A complete mobile deep-link/token-exchange feature is a separate change and is not needed merely to support manual confirmation followed by password sign-in. A custom email template that expects a callback endpoint must also be checked; its existence or compatibility has not been verified.

Sources: Supabase [password-based Auth](https://supabase.com/docs/guides/auth/passwords) and [Dart signup contract](https://supabase.com/docs/reference/dart/auth-signup), plus `apps/mobile/android/app/src/main/AndroidManifest.xml`, `apps/mobile/lib/core/router/app_router.dart`, `apps/mobile/lib/core/bootstrap/app_bootstrap.dart`, and the Auth service/screen files listed below.

## 9. Sources and implementation references

- Vercel [FastAPI deployment](https://vercel.com/docs/frameworks/backend/fastapi), [Python runtime](https://vercel.com/docs/functions/runtimes/python), [function duration](https://vercel.com/docs/functions/configuring-functions/duration), and official [SDK Git deployment examples](https://github.com/vercel/sdk/blob/main/docs/sdks/deployments/README.md).
- Google [Gemini 3.5 Flash-Lite](https://aistudio.google.com/docs/models/gemini-3.5-flash-lite), [thinking defaults](https://aistudio.google.com/docs/thinking), [3.6/3.5 Flash-Lite parameter changes](https://aistudio.google.com/docs/whats-new-gemini-3.6#api-changes-and-parameter-updates), [deprecations](https://aistudio.google.com/docs/deprecations), and [generateContent API](https://aistudio.google.com/api-reference/generate-content).
- Repository: `services/nimmy-cloud-gateway/app.py`, `.python-version`, `requirements.txt`, `README.md`; `scripts/build_cloud_apk.py`, `scripts/check_cloud_gateway.py`; `.github/workflows/android-primary.yml`; mobile `core/bootstrap/app_bootstrap.dart`, `core/config/app_config.dart`, `services/auth/auth_service.dart`, `features/auth/auth_screen.dart`; web `src/lib/api.ts` and `src/app/api/brain/[...path]/route.ts`.
- Connected-account evidence: Vercel team/project/domain/deployment/environment reads; Supabase project/URL/public-key metadata, migrations, public table inventory, issues coverage, and aggregate Auth counts. Key/credential values were not printed.
