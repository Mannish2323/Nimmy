# Nimmy — research decisions

Research date: **2026-12-10**. Sources below are primary platform/protocol/project
documentation. Decisions are engineering judgments for this repository, not
claims that every suggested capability has already been implemented. The source
audit uses baseline `b9f408229a46911f74b3b00ac0b9828dc0a28fa8`.

## 1. Data synchronization

**Source:** [Android offline-first data layer](https://developer.android.com/topic/architecture/data-layer/offline-first).

The guide discusses local sources, persistent queued writes, retries and conflict
handling. Nimmy's existing unconditional merge/save contract does not supply those
guarantees. **Decision:** pause the unsafe cloud adapter now; design a durable
outbox with version checks and deletion acknowledgments before enabling it.
This protects existing data without pretending that sync is finished. F07,
F11–F14 and F26–F28 track the work.

## 2. Owner and key protection

**Source:** [Android Keystore](https://developer.android.com/privacy-and-security/keystore).

Android supports protected cryptographic keys and policies requiring user
authentication before key use. **Decision:** implement an owner gate and a
recoverable encrypted-storage migration separately from wake detection. Device
IDs and a spoken phrase must not be authentication credentials. F10–F11 remain
open; secure token storage alone does not encrypt the existing Hive database.

## 3. Background microphone behavior

**Sources:** [Foreground-service types](https://developer.android.com/develop/background-work/services/fgs/service-types)
and [background-start restrictions](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start).

Microphone services require the relevant service type/permissions and are subject
to background-start and while-in-use restrictions. **Decision:** design explicit
user-started, visible sessions with truthful unavailable states and tap-to-talk
fallback. Test screen-off/background on actual hardware. Do not promise hidden
or unrestricted wake/recording after reboot or process termination. F15–F18/F22.

## 4. Alarm delivery

**Sources:** [Schedule alarms](https://developer.android.com/develop/background-work/services/alarms)
and [exact-alarm access changes](https://developer.android.com/about/versions/14/changes/schedule-exact-alarms).

OS alarms need recovery after device shutdown, and exact-alarm access is not
universally granted. **Decision:** add persistent schedule reconciliation, reboot
handling and an honest exact/inexact UI. Test permission denial and time changes.
The current `setAndAllowWhileIdle` path must not be sold as guaranteed precise
delivery. F19–F20.

## 5. Wake classifier evaluation

**Sources:** [openWakeWord upstream](https://github.com/dscripka/openWakeWord) and
[custom-model configuration](https://github.com/dscripka/openWakeWord/blob/main/examples/custom_model.yml).

The project supports custom models and exposes training/evaluation controls,
including false-positive targets that are not guaranteed outcomes. **Decision:**
reuse Nimmy's existing runtime, supply a real classifier with a manifest, and
evaluate held-out positive and negative audio. Generic feature-extractor ONNX
assets do not replace the missing Nimmy classifier. F15 remains blocked on that
artifact and its evaluation. No voice samples were collected in this work.

## 6. Grounded research

**Source:** [Google Search grounding](https://ai.google.dev/gemini-api/docs/google-search),
which redirected to the current official AI Studio documentation when read.

Grounding requires an enabled search tool and citation-bearing response data;
the current documented API surface may differ from the repository's older
`generateContent` adapter. **Decision:** introduce an explicit provider/version
adapter and normalized citation contract. Verify the chosen API with fixtures
and live authorized requests before claiming current web knowledge. F29; no
speculative model-name upgrade or paid request was made here.

## 7. MCP permissions and execution

**Sources:** [MCP tools specification](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)
and [MCP tool-annotation guidance](https://blog.modelcontextprotocol.io/posts/2026-03-16-tool-annotations/).

The protocol distinguishes tool listing from invocation and treats annotations
as hints rather than enforcement. **Decision:** preserve discovery but require
registered schemas, owner-bound approval and actual execution receipts before
enabling actions. Server-side network policy cannot be overridden by a request
body. The current URL check still precedes a separate connection lookup; egress
enforcement or verified connection pinning is an explicit remaining requirement.
F05/F12/F35.

## 8. Toolchain compatibility

The checked-in mobile lockfile sets minimum Dart/Flutter versions. Installing
the newest SDK without checking Android Gradle compatibility can introduce a
separate migration. **Decision:** pin a compatible release, enforce the lockfile,
and make only evidence-backed Android configuration changes. The exact selected
revisions, official sources and command outputs are recorded in
[mobile baseline evidence](evidence/2026-12-10-mobile-baseline.md).

## 9. Model lifecycle

**Source:** [Gemini deprecations](https://aistudio.google.com/docs/deprecations).

The current source defaults to `gemini-2.5-flash`. Google's current documentation
marks it deprecated and says requests route to `gemini-3.5-flash-lite` from
December 1, 2026, with migration guidance for breaking API changes. **Decision:**
require a supported, explicitly configured model and adapter contract tests
before relying on live Gemini. F31 includes this release blocker. The model was
not silently replaced here; no live provider behavior or new pricing was tested.

## Research limits

This research does not replace physical Android verification, live Supabase RLS,
model evaluation, paid-provider integration tests or a security review of the
whole application. Official sources informed the backlog; local code inspection
identified the concrete defects and selected the first development slice.
