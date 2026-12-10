# Phase 15 — Security, privacy and data controls

Status: **IN_PROGRESS**. Current slice: default authentication, network policy,
safe provider diagnostics and truthful unsupported deletion.

## GOAL

Give the owner explicit access and data controls, with enforceable authorization,
bounded external actions and evidence that sensitive content stays protected.

## FEATURES

API authentication required by default; explicit local development opt-in;
loopback launcher default; server-owned MCP private-network policy; sensitive
destination denial; safe provider error metadata; Gemini key in request header.
Unsupported account deletion must not report that it erased data.

## DEPENDENCIES

F10–F14 identity/storage/approvals/audit/RLS, F35 MCP execution and F39 deletion
and export in [the checklist](../FEATURE_CHECKLIST.md).

## UI SCREENS

Account settings, permission center and action review. Actual owner lock and full
data-control flows remain pending. Account deletion is unavailable until real
server/local erasure and verification exist.

## USER FLOWS

Protected API request → verified Bearer identity or explicit development mode.
MCP request → server policy and URL/DNS checks → permitted discovery only.
Provider failure → bounded diagnostics and existing fallback, without raw errors.

## DATABASE CHANGES

None. Legacy `local-*` namespaces are not automatically assigned to new accounts.
Tests use temporary SQLite databases. No live personal data was migrated/deleted.

## API CONTRACTS

Anonymous protected requests receive HTTP 401 by default. A caller-requested
private MCP override receives 403 when server policy is disabled. Malformed
Authorization is rejected even in explicit local mode.

## PERMISSIONS

No new Android permission. App permissions and wake detection are not proof of
owner identity. Device IDs remain spoofable development namespaces.

## SECURITY

DNS precheck is not connection-time enforcement; rebinding remains open. There
is no new owner allowlist or credential issuer. Account-scoped encrypted storage,
context isolation, bound approvals, atomic audit, full JWT lifecycle and live RLS
remain release work. Supplied tool annotations are not authorization.

## ERROR STATES

Failed auth, denied private-network opt-in, unresolved DNS and sensitive URL
classes fail closed. Provider/MCP HTTP errors omit raw credential-bearing text.
Unsupported account deletion preserves the session and reports unavailability.

## OFFLINE BEHAVIOR

Existing local app behavior remains. Backend development mode is explicit and
does not provide access control for an exposed listener.

## TESTS

[Backend evidence](../evidence/2026-12-10-backend-hardening.md) records **95 passed**
tests on asyncio with isolated data and mocked outbound providers. A separate
[real-process smoke record](../evidence/2026-12-10-backend-process-smoke.txt)
records health 200 and unauthenticated protected-route 401 on loopback.
Account deletion checks are tracked in the current evidence index.

## ACCEPTANCE CRITERIA

- [ ] Reviewed authenticated deployment and owner credential lifecycle.
- [ ] Owner lock, encrypted local migration and account-switch isolation pass.
- [ ] Bound approvals, replay rejection and atomic audit pass.
- [ ] Live Supabase RLS and actual deletion/export pass.
- [ ] MCP connection-time egress restriction is enforced.
- [ ] Full dependency and logging review plus physical privacy checks pass.

## KNOWN LIMITATIONS

The bounded test results above are not a full application security audit. No live
provider/Supabase account, production ingress, or real Android owner-lock result
is included. The remaining gates are not waived by passing unit tests.

## VERIFICATION RESULTS

See [current evidence index](../evidence/2026-12-10-foundation.md). Phase stays
`IN_PROGRESS`.

## FILES CHANGED

Backend configuration/auth/MCP/SSRF/logging, launcher/env example, auth deletion
behavior/settings, and regression tests. The exact manifest is linked in the
evidence index.
