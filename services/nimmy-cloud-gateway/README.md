# Nimmy Cloud Gateway — authenticated chat

A stateless FastAPI service for Vercel. It answers general conversation through
Gemini after verifying a Supabase owner session. Device actions remain in the
mobile app's existing local review-and-confirmation flow.

**Status: IN_PROGRESS.** Local contract tests are distinct from a deployed
provider answer, a cloud-configured APK and physical-phone acceptance. The
published 1.2.0 APK does not contain a cloud URL. See the
[current implementation record](../../docs/IMPLEMENTATION_STATUS.md).

## Deploy the reviewed service

Use the existing Nimmy Vercel project and a reviewed source revision. The
**Root Directory must match the uploaded source layout**:

- A full repository upload: `services/nimmy-cloud-gateway`.
- A flat upload of the gateway's three runtime files: empty Root Directory.

Do not mix the two layouts: uploading the three files at the top level while
selecting the nested directory produces `NOW_SANDBOX_WORKER_ROOTDIR_NOT_EXIST`.
The existing Nimmy project's subsequent successful preview used a flat upload.
Verify its actual project setting again before staging. The source directory
must contain the FastAPI `app.py` entrypoint, pinned runtime dependencies and
Python 3.12 selection; do not select the Next.js app or SQLite-based AI Brain.
Do not add a frontend build command or output directory.

From a clean, reviewed checkout, the following helper prepares a new directory
outside the repository and checks the layout before any deployment:

```bash
python3 scripts/stage_nimmy_cloud_gateway.py --repo . \
  --output ../nimmy-gateway-stage --layout service-root --project-root ''
python3 scripts/test_stage_nimmy_cloud_gateway.py
```

For a repository-shaped upload use `--layout repository-root --project-root
services/nimmy-cloud-gateway` instead. The helper copies only the three reviewed
runtime files and reports their SHA-256 digests. It does not change project
settings or deploy. Use a separately approved deployment process, then perform
the live acceptance checks below.

See [Vercel's FastAPI documentation](https://vercel.com/docs/frameworks/backend/fastapi).

Set these **server-side** environment variables for the intended deployment:

| Variable | Required value |
| --- | --- |
| `SUPABASE_URL` | HTTPS origin of the owner's Supabase project |
| `SUPABASE_ANON_KEY` | Public publishable or legacy `anon` key; no service-role key |
| `NIMMY_OWNER_SUBJECTS` | Nonempty comma-separated verified Supabase Auth user IDs |
| `GEMINI_API_KEY` | Secret Gemini key, stored only in the server's secret settings |
| `GEMINI_MODEL` | Explicit model ID whose availability is checked for this account |

There is no implicit Gemini model. Google's
[deprecation documentation](https://ai.google.dev/gemini-api/docs/deprecations)
currently marks `gemini-2.5-flash` deprecated and redirects that alias to a
replacement model. Select and verify the intended model explicitly rather than
relying on that alias. Syntax validation does not verify model access or billing.

Create/sign in to the owner's Supabase Auth account using the existing app's
email/password flow. Obtain its user ID from the trusted Supabase Auth dashboard;
never accept an owner ID supplied in a chat request. Empty owner configuration,
anonymous sessions and different owners fail closed. No database migration or
cloud record sync is enabled by deploying this stateless service.

## Verify the deployed service

| Check | What it establishes |
| --- | --- |
| `GET /health` | Function is running; does not inspect credentials or call providers |
| `GET /ready` | Required configuration passes syntax checks; no live dependency call |
| Unauthenticated/invalid bearer chat → 401 | Missing/invalid sessions cannot request AI |
| Valid other-owner bearer chat → 403 | Server's configured owner boundary is enforced |
| Valid owner chat → usable answer | Live Supabase validation and a live Gemini response |
| App sign-in + chat on Android | Client configuration and owner-session integration |

Use the repository verification script; it never prints token values, prompts or
provider answer text. A provider check makes one short, billable-as-applicable
request using the server's configured model. The script stops before the owner
request if public availability/auth checks fail and never follows redirects.

From the repository root, set `NIMMY_AI_BASE_URL` to the verified HTTPS origin:

```bash
python3 scripts/check_cloud_gateway.py --public-only
```

`--public-only` explicitly records `live_provider_verified: false`. To perform
live acceptance, supply a current owner session in the process environment as
`NIMMY_SMOKE_ACCESS_TOKEN`, and a disposable different user's session as
`NIMMY_SMOKE_OTHER_OWNER_TOKEN`, then run:

```bash
python3 scripts/check_cloud_gateway.py
```

Use protected environment/secret handling for these session tokens; do not place
them in commits, build defines or command arguments. Missing other-owner evidence
is reported as `not_tested`; no script result certifies Android behavior.

An unconfigured service returns 503 with fixed error codes. Auth outages are
reported as temporary failures, not mistaken for an expired owner session.
Provider bodies and validation inputs are not echoed in error responses.

## Build the Android client

Set only these public build inputs in the build process environment:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `NIMMY_AI_BASE_URL`

Then run from the repository root with the Flutter/Java/Android SDK versions
specified in `.github/workflows/android-primary.yml`:

```bash
python3 scripts/build_cloud_apk.py --check-config
python3 scripts/build_cloud_apk.py
```

The builder fixes `NIMMY_AI_GATEWAY_MODE=chat_only` and
`NIMMY_VOICE_TRANSPORT=device`, rejects cleartext/credential-bearing URLs and
server-only Supabase keys, runs the analyzer/native checks/Flutter tests, and
prints the resulting APK path and SHA-256. It does not include provider keys,
owner tokens or service-role credentials. Configuration validation classifies
public key format; it does not validate JWT signatures or live project access.

### Manual GitHub Actions cloud build

The **Primary Android checks** workflow now has a manual `build_mode` choice.
PR and push checks always use `local`; choose `cloud` deliberately for a
configured development APK. Configure these **repository variables** first:

| Repository variable | Public build field |
| --- | --- |
| `NIMMY_PUBLIC_SUPABASE_URL` | `SUPABASE_URL` |
| `NIMMY_PUBLIC_SUPABASE_ANON_KEY` | Public publishable or legacy anon key |
| `NIMMY_PUBLIC_AI_BASE_URL` | HTTPS origin of the deployed chat-only gateway |

The workflow rejects missing/invalid values before preparing Flutter. It writes
only the selected public fields into a temporary define file, runs the same
analyzer/native/Flutter gates, and passes that file as one literal build argument.
It removes the temporary file afterward. Build logs record configuration mode,
source/mobile tree and APK checksum without printing configuration values.

Cloud artifacts are named `nimmy-primary-cloud-debug-<run>-<attempt>`; local
artifacts retain `nimmy-primary-debug-<run>-<attempt>`. The current preview release
publisher accepts only the latter naming/manifest contract. A cloud artifact is
therefore a development test delivery, not an automatically published release.
Repository variables must contain public client configuration only. Provider
credentials and owner access tokens are neither required nor embedded.

For other verified CI systems, `python3 scripts/build_cloud_apk.py --write-config
<new-file>` validates and creates the same file without requests or a build.
The destination must not already exist. Validation does not prove that the
gateway deployment is reachable or that a selected model can generate a reply.

An ordinary CI debug APK still has no cloud configuration. A build or successful
`/ready` response alone is not live acceptance. Sign in to the configured owner
account on the phone and verify a general question, a reviewed local reminder,
logout/cancellation, network failure and retry. Existing owner vaults remain
separate; record sync stays paused. Follow `DOWNLOAD_APK.md` for signing and
existing-installation/data constraints before replacing a test installation.

## Contract and boundaries

`POST /api/v1/chat` accepts at most 12 user/assistant messages, each at most
4,000 characters, and returns at most 4,000 characters of usable assistant text.
The last message must be a user turn. The request body is bounded. Optional legacy
`context` is ignored by the gateway and never sent to Gemini; the chat-only mobile
client omits private workspace context and local-action transcripts entirely.

The Supabase `/auth/v1/user` response establishes identity. Only configured,
non-anonymous owners can reach Gemini. Responses contain empty tool lists and
`actions_executed: false`; the mobile chat-only boundary rejects remote action
proposals. Unsupported full-brain routes are not used for chat-only requests.
Streaming must not be enabled against this buffered `/api/v1/chat` service.
The integrated source retains a separate explicit `full_stream` mobile mode
for the persistent Full AI Brain only; the cloud APK helper stays `chat_only`.

A bounded 20 requests/minute limiter applies **per owner, per process**. Vercel
can run multiple processes, so this is not a deployment-wide quota. Configure and
verify platform/provider limits before personal production use. There is no
shared durable quota store in this service. Auth has a five-second overall
budget, model generation a thirty-second budget; the mobile receive budget is
forty seconds and in-flight requests can be cancelled.

There is no cloud memory sync, database mutation, durable scheduling, background
wake, search, provider tool execution or cross-device conflict resolution here.
Raw Gemini thought parts are excluded from the visible answer. Public health
responses disclose no secret values, owner identifiers or project addresses.

## Reproduce the isolated checks

```bash
python -m pip install -r requirements-dev.txt
python -m pytest tests -q
```

From the repository root:

```bash
python3 scripts/test_build_cloud_apk.py -v
python3 scripts/test_check_cloud_gateway.py -v
```

These checks mock upstream HTTP or use isolated fixtures. Keep live service,
Supabase owner isolation, model availability, configured APK, phone behavior and
production release gates open until their actual results are recorded.
