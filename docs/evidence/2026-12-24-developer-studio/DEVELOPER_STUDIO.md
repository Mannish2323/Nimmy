# Nimmy Developer Studio — safe customization

Base: approved v2 review commit ace2e7b8bd0bb08f42e351919216800780d67643.
This is a follow-up candidate, not part of the already delivered v2 APK.

## Implemented

- Settings > Appearance > Assistant name: default Nimmy, validated 1–24-character
  display name; save and reset via existing persisted companion settings.
  Existing configs without the field load Nimmy. Invalid persisted values fall
  back to Nimmy; no credentials are stored in the name field.
- Home heading/button, Voice and Live Voice page titles reflect saved name.
  Personal AI conversation requests use the name as a quoted display label,
  never tool authority. Connection smoke tests still use default Nimmy.
- Settings and Master Control expose Developer Studio. It links to existing
  real frontend edit controls (name/language/behavior, Bubble Studio, 3D),
  backend personal API provider/model management and permission controls.
  Shows the safe public configured HTTPS endpoint and gateway mode without
  claiming live voice works. Repository link can be copied for source editing.

## Intentional boundaries

- Android package/launcher brand, database keys, API slots, owner admission,
  encrypted storage, real LiveKit dispatch agent name, wake-word models and
  system security are unchanged. Wake phrase remains Hey Nimmy. Hosted Gemini
  Live agent persona may still use Nimmy; changing that requires a separately
  verified per-session identity protocol, not renaming the dispatch ID.
- No raw shell execution, hidden admin keys, or unreviewed backend deployments
  inside Android. Source modifications are reviewed on GitHub and tested before
  building a new APK. Backend endpoint remains build-managed; editing a signing
  secret or authentication endpoint in client UI is not offered.
- Existing visual and provider data are unchanged when only the name is edited.

## Verification

New regressions cover legacy config, Hindi names, invalid/newline input, persisted
name, settings save/reset, custom name with personal AI request versus fixed
connection probe, Home name, and Developer Studio real route/configuration.
Targeted navigation retry passed after settling its route transition.
Flutter analyzer: No issues found. Full regression suite: 497/497 tests passed.
Phone UI and new APK acceptance remain pending.
