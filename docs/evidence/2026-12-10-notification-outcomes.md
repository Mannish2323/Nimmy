# Reminder notification outcome recovery status

Date: 10 December 2026. The original pre-reset focused run passed 14 cases, but
its uncommitted test source/log was lost with the workspace. That historical
result does **not** validate the reconstructed test below.

Rebuilt `apps/mobile/test/services/notification_outcomes_test.dart` against the
integrating agent's recovered `ToolRegistry`, native bridge and
`NativeReminderScheduler`. This subtask changed no production mobile code.

## Current recovery verification

**Pending the integrating agent's safe Flutter/hosted run.** This agent did not
invoke Flutter after the environment's metadata-probe approval rejection. The
root agent identified the documented CI/BOT short-circuit and owns execution.
No fresh local pass is claimed here until its actual output is linked.

Expected focused command in the approved environment:

```bash
CI=true BOT=true flutter --suppress-analytics test --no-pub \
  test/services/notification_outcomes_test.dart --reporter expanded
```

## Reconstructed 14-case scope

| Boundary | Required assertion |
| --- | --- |
| Native cancel | Both false and null acknowledgments throw rather than claim cancellation. |
| Alert preference | Disabled alerts do not call the native scheduler; later enabling is observed. |
| Rejected registration | Save the reminder with a false status flag, warning and no accepted-scheduling claim. |
| Disabled creation | Save locally without a native scheduling request. |
| Scheduling exception | Preserve the local save and report uncertainty. |
| Recurring create/reschedule | Retain metadata but warn repeating delivery is absent; at most one alarm attempt. |
| Create audit failure | Preserve actual save/accepted schedule; same request retry avoids another alarm. |
| Reschedule audit failure | Preserve actual new time and accepted registration, with an audit warning. |
| Delete audit failure | Preserve actual deletion after acknowledged cancellation, with an audit warning. |
| Cancel failure during delete/reschedule | Preserve the original record and avoid replacement scheduling; failed audit where available. |
| False reschedule registration | Save the new time with a false flag and qualified result. |

The tests use the real Dart method-channel adapter with mocked acknowledgments,
the real local tool registry, an in-memory repository and explicit failure fakes.
Dates derive from the current UTC clock. They are not physical-device tests and
cannot establish permission dialogs, OEM/background delivery, reboot survival,
repeated delivery or Android AlarmManager acceptance. Saved record, OS
registration acknowledgment and observed delivery remain separate outcomes.
