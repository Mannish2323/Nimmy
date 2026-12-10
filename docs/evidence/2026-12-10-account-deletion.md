# Account deletion availability guard — 2026-12-10

## Scope

The primary Flutter app previously offered an irreversible account-deletion confirmation and displayed "Account deleted," but `AuthService.deleteAccount()` only signed the user out. Signing out did not implement the promised server-side erasure.

This bounded change makes the unavailable operation explicit. It does not implement deletion, change sign-in/sign-out behavior, migrate user data, or resolve the separate account-switching context-isolation release blocker. Account/data-control phases remain **IN_PROGRESS**.

## Changes

- `apps/mobile/lib/services/auth/auth_service.dart`: unauthenticated deletion still returns `StateError`; an authenticated deletion attempt now returns `UnsupportedError` without invoking the auth provider, signing out, or clearing stored credentials.
- `apps/mobile/lib/features/settings/settings_screen.dart`: the Delete Account entry is a disabled `ListTile`, labeled "Account deletion is not available in this version." It has no tap handler, destructive confirmation, erasure promise, or success notification.
- `apps/mobile/test/services/auth_service_test.dart`: a new regression initializes the real `AuthService` with an authenticated mocked Supabase/GoTrue identity. It verifies the unsupported result, preserved identity and stored token fixtures, and zero provider calls. The existing unauthenticated rejection test remains.

## Verification

After the shared Android verification task resolved the project's dependency setup, the following command ran from `apps/mobile` with Flutter **3.47.2** / Dart **3.13.2**:

```bash
flutter --suppress-analytics test --no-pub test/services/auth_service_test.dart --reporter expanded
```

**Result: 7 tests passed, exit code 0.** This includes the authenticated unsupported-deletion regression and the existing unauthenticated rejection, sign-in/sign-up/reset error, local initialization, and local sign-out tests. Full command output is retained in [2026-12-10-account-deletion-tests.txt](2026-12-10-account-deletion-tests.txt). A whitespace diff check also passed.

The authenticated fixture uses the actual service with mocked Supabase/GoTrue objects; it does not verify a real Supabase credential. The disabled settings entry was inspected in source. No real-device UI interaction or remote account-deletion test is claimed.

No live Supabase account, real credentials, remote erasure, database mutation, or Android device is needed by the regression. Real account deletion remains unavailable and requires a separate authenticated server flow, explicit data-retention policy, and verified deletion evidence before this UI can be enabled.
