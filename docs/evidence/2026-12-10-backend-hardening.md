# Primary backend P0 hardening — 2026-12-10

## Scope and result

This change hardens the existing Flutter/FastAPI product at base revision `b9f408229a46911f74b3b00ac0b9828dc0a28fa8`. It changes authentication defaults, the developer server bind, MCP destination policy, and provider failure diagnostics. It does not import or connect the separate native Android edition.

The targeted suite passed **61 tests**. The full primary backend suite passed **95 tests, with 3 deprecation warnings and no skips**. These are local test results, with mocked provider calls and no live accounts. The complete execution output, exact commands, installed test dependencies, and environment limitations are retained in [2026-12-10-backend-hardening-tests.txt](2026-12-10-backend-hardening-tests.txt).

The affected authentication/security phases remain **IN_PROGRESS**. This bounded change does not establish production readiness, deployed owner-only access, live Supabase RLS, or real Android behavior.

## Behavior changes and migration

| Area | Previous behavior | New behavior |
| --- | --- | --- |
| Brain authentication | Missing configuration allowed unauthenticated device-ID namespaces | `NIMMY_ALLOW_LOCAL_BRAIN` defaults to `false`; protected routes require a verified Bearer token |
| Device IDs | Documentation implied that a supplied device ID prevented cross-device access | Documentation identifies local mode as a development namespace, without authentication; a copied device ID cannot select another authenticated user's data |
| Malformed credentials | An empty/whitespace Authorization header could be treated as absent in local mode | Every supplied Authorization header is validated; empty, malformed, and invalid credentials fail closed |
| Listener | `config.HOST` and the general developer launcher used `0.0.0.0` | `config.HOST` and the general developer launcher default to `127.0.0.1`; the launcher accepts explicit `NIMMY_BRAIN_HOST` override |
| MCP private destinations | Request JSON could enable `allow_private` and bypass all address checks | Both server `NIMMY_MCP_ALLOW_PRIVATE_NETWORKS=true` and request `allow_private=true` are required; a disabled-server override receives HTTP 403 before client construction |
| MCP sensitive destinations | Private opt-in bypassed metadata and loopback checks | Metadata, loopback, link-local, unspecified, multicast, and reserved destinations stay blocked, including disguised/embedded address forms covered by tests |
| MCP DNS failures | `NIMMY_SSRF_FAIL_OPEN` could allow unresolved hosts | Unresolved/empty DNS results always fail closed; this legacy escape hatch is removed |
| Provider diagnostics | Raw exception text was printed, potentially including credentials and private content | Logs contain an allowlisted provider label, exception class, and HTTP status where available; no exception message, URL, request body, headers, or traceback |
| Gemini credentials | API key was included in a query parameter | API key is sent in `x-goog-api-key`; the request URL contains no key |
| MCP HTTP failures | Raw HTTP exception text was returned to the caller | A fixed HTTP 502 message is returned, without credential-bearing exception details |

### Authenticated use

Keep `NIMMY_ALLOW_LOCAL_BRAIN=false`. Existing authentication paths remain: verified Supabase access tokens when `SUPABASE_URL` and `SUPABASE_ANON_KEY` are configured, or server-verified HS256 JWTs using `JWT_SECRET`. This change does not add a token issuer, change the mobile sign-in flow, or establish an owner allowlist. Signing secrets remain server-only.

Clients that previously sent only `X-Nimmy-Device-Id` will now receive HTTP 401 on protected routes. They must use authenticated requests or deliberately select local development mode. The public root and health endpoints remain public.

Existing data under `local-default` or `local-<device_id>` is not automatically reassigned to an authenticated subject. Such a migration must be reviewed separately; changing authentication must not merge personal data into an unrelated account.

### Explicit local development

For a local test environment that intentionally uses unauthenticated namespaces:

```bash
NIMMY_ALLOW_LOCAL_BRAIN=true ./scripts/nimmy_tools.sh run-brain
```

The listener remains on loopback. Device IDs can be copied, and requests without a device ID share `local-default`; neither is a credential. Supplied invalid credentials still receive HTTP 401. Do not use this opt-in as access control for an exposed service.

For a deliberately configured authenticated LAN server, the developer launcher accepts a shell environment override:

```bash
NIMMY_BRAIN_HOST=192.168.1.20 ./scripts/nimmy_tools.sh run-brain
```

The example address must be replaced with the server's actual interface. The existing voice developer script already binds to loopback. `config.HOST` alone does not configure Uvicorn's listener; direct CLI invocations must explicitly use the intended `--host`. Uvicorn's CLI arguments take precedence over environment defaults, as documented in its [settings reference](https://uvicorn.dev/settings/).

### Trusted private MCP endpoints

The server opt-in permits RFC 1918 IPv4 ranges and IPv6 unique-local addresses only after the request also opts in. The AWS IPv6 metadata address `fd00:ec2::254` remains denied even though it lies in a unique-local range. Standard public endpoints continue to use `allow_private=false`.

Localhost MCP access no longer works through `allow_private=true`. Use a specifically configured private LAN endpoint if appropriate; the protected address classes cannot be enabled through request JSON. This policy affects MCP destination validation, not the operator-configured local Ollama/OpenAI-compatible model endpoints.

URL userinfo, encoded/scoped hostnames, malformed ports, backslashes, and literal control/whitespace characters are rejected. All DNS answers are checked; a mixed public/private-sensitive result is rejected. Remove `NIMMY_SSRF_FAIL_OPEN` from deployment configuration, because it no longer enables unresolved destinations.

**Remaining boundary:** `MCPHttpClient` validates DNS before HTTPX opens the connection; the transport still performs a separate connection lookup. A changed DNS answer between these steps can bypass check-time validation. Connection pinning with the correct Host/TLS identity, destination allowlisting, and deployment egress enforcement remain necessary follow-up work. Proxy configuration is also an operator trust boundary. This patch must not be described as eliminating every SSRF path.

## Implementation map

| Source | Changed responsibility |
| --- | --- |
| `services/ai-brain/app/config.py` | Deny-by-default local mode, loopback application default, server-owned MCP private-network policy |
| `services/ai-brain/app/services/auth_guard.py` | Accurate development-mode contract and rejection of any supplied malformed Authorization header |
| `services/ai-brain/app/routers/automations.py` | Server-policy gate for MCP private access and safe HTTP failure response |
| `services/ai-brain/app/services/security/ssrf.py` | Sensitive-destination checks regardless of private opt-in; stricter URL/DNS validation |
| `services/ai-brain/app/services/llm_engine.py` | Metadata-only provider failure logger and Gemini authentication header |
| `scripts/nimmy_tools.sh` | Loopback developer launcher with explicit bind override |
| `.env.example` | Secure defaults and explicit development/server opt-in explanations |
| `services/ai-brain/tests/conftest.py` | Explicit local-mode legacy fixtures; authentication-required marker; isolated DB; cleared provider credentials/proxies; blocked unmocked async HTTP |
| `services/ai-brain/tests/test_backend_hardening.py` | Fresh-default, identity spoofing, MCP boundary, provider redaction, and actual shell-entrypoint regression cases |
| `services/ai-brain/tests/test_security_guardrails.py` | Updated opt-in expectation: LAN can be permitted while loopback stays denied |

## Verification evidence

Tests ran in an isolated Python **3.12.16** virtual environment outside the worktree, under `.verification-primary/backend`. The install used the repository's pinned FastAPI, Uvicorn, Pydantic, dotenv, HTTPX, python-jose, and LiveKit API versions, plus pytest. Trio was initially installed, then removed before the final runs to verify reproducibility with the normal CI dependencies. A shared `anyio_backend` fixture explicitly selects asyncio, matching the production Uvicorn loop. The optional ML/embedding/Supabase client dependency stack from the full production requirements was not installed or tested. No model files or provider credentials were used. The raw record includes the exact resolved package list.

| Check | Actual result |
| --- | --- |
| New hardening cases plus existing security and MCP tests | `61 passed, 1 warning in 1.45s` |
| Entire primary backend test directory | `95 passed, 3 warnings in 2.44s` |
| `python -m pip check` | No broken requirements found |
| `bash -n scripts/nimmy_tools.sh` | Exit 0 |
| `git diff --check` | Exit 0 |

The final run uses asyncio only and does not depend on Trio being installed. Earlier 65/102 totals included duplicate Trio variants; they are superseded by the final 61/95 totals above, with no test functions removed. The warnings concern the installed Starlette/AnyIO portal alias and two pre-existing uses of `datetime.utcnow()` in tests. No coverage percentage is claimed.

The new cases check actual protected HTTP routes with freshly loaded defaults, separate authenticated subjects sharing a copied device ID, explicit development opt-in, malformed credentials, and MCP requests that try to override the server. HTTP-level destination tests cover loopback, metadata, private opt-in, mixed DNS answers, and embedded/disguised IPv4 forms. Provider tests trigger real fallback paths with mocked HTTP failures and inspect logs/stdout for fixture secrets. A shell test invokes the actual developer launcher with a Python argv probe, verifying its default and explicit override without starting a listener.

Two initial targeted attempts identified test-environment/test-expectation issues: inherited SOCKS proxy configuration prevented mocked HTTP client construction, and the new fallback assertion initially used a label different from the existing `offline_cognitive_engine`. Fixtures now remove inherited proxy settings, and the assertion matches the existing result contract. The final retained targeted and full runs are both green; no provider behavior was altered to satisfy that assertion.

## Primary references checked

- [FastAPI JWT authentication tutorial](https://fastapi.tiangolo.com/tutorial/security/oauth2-jwt/): verify received credentials and reject invalid tokens; used to confirm the existing authentication boundary rather than redesign it.
- [Uvicorn settings](https://uvicorn.dev/settings/): loopback default, explicit network binding, and CLI configuration precedence.
- [OWASP SSRF Prevention Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html): destination validation and the remaining risk of an unchecked lookup between validation and connection.
- [AWS EC2 metadata access](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instancedata-data-retrieval.html): the IPv4 and IPv6 metadata endpoints, including `fd00:ec2::254`.
- [Gemini API-key documentation](https://ai.google.dev/gemini-api/docs/api-key) and [generateContent reference](https://ai.google.dev/api/generate-content): header-based API-key authentication and the current generateContent endpoint contract. No provider API/model selection change was made.
- [OWASP Logging Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html): exclude credentials and sensitive URL/content values from logs while retaining useful bounded diagnostics.

## Unverified items and next work

No production deployment, remote provider request, real Supabase authentication/RLS request, Android device test, voice test, offline/sync device test, or model-quality benchmark was performed. A subsequent root integration check started the actual Uvicorn process on loopback with a temporary database: health returned 200 and anonymous/device-ID protected requests returned 401; see [the process smoke record](2026-12-10-backend-process-smoke.txt). SQLite tests exercised temporary databases; existing user data was not read or migrated. No remote write or git commit was made for this work.

The next backend security work is connection-time MCP destination enforcement and explicit deployment owner/credential lifecycle policy. Real authenticated mobile-to-backend behavior and reviewed local-to-authenticated data migration need separate acceptance evidence. The existing device-ID rate-limit bucket design, full JWT lifecycle policy, all application logging surfaces, and the complete dependency supply chain are outside this bounded patch and must not be represented as audited by these results.
