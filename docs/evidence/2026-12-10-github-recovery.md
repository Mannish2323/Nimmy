# GitHub checks, PR cleanup and Android preview delivery

Date: 10 December 2026. This report concerns repository integration and delivery
of the existing debug APK. It does not certify a complete product phase or a
physical Android test.

## Failures inspected

The latest development revision before this repair was
`5bb69e8e59e562b0a64173837023eb946364150c`; main was
`571a61cbf30234c2bd3ecbc2af631a870b856b68`.

### Android dependency download

[Android run 48506767718](https://github.com/Mannish2323/Nimmy/actions/runs/48506767718),
job `149014539854`, reached packaging after successful source checks. Selected
unaltered lines from its job log:

```text
2026-12-10T08:41:20.1238136Z No issues found! (ran in 9.9s)
2026-12-10T08:41:50.9365553Z 00:21 +260: All tests passed!
2026-12-10T08:42:18.7378893Z                   > Could not GET 'https://repo.maven.apache.org/maven2/org/jetbrains/kotlin/kotlin-gradle-plugins-bom/2.2.20/kotlin-gradle-plugins-bom-2.2.20.pom'. Received status code 429 from server: Too Many Requests
2026-12-10T08:42:28.5502427Z                   > Could not GET 'https://repo.maven.apache.org/maven2/org/jetbrains/kotlin/kotlin-gradle-plugins-bom/2.2.20/kotlin-gradle-plugins-bom-2.2.20.pom'. Received status code 429 from server: Too Many Requests
```

This failure occurred during Gradle plugin dependency resolution, before Android
application compilation. It does not justify reverting the application or
changing its Flutter/Kotlin versions. Repository CI for the same head succeeded
in [run 48506767643](https://github.com/Mannish2323/Nimmy/actions/runs/48506767643).
The preceding Android run at documentation revision `31201c2` also succeeded:
[48505581752](https://github.com/Mannish2323/Nimmy/actions/runs/48505581752).

### Obsolete rollback dependency conflict

[PR #4](https://github.com/Mannish2323/Nimmy/pull/4) changed HTTPX from `0.28.1`
back to `0.28.0`, while retaining `google-genai==1.14.0`. Its
[failed job 149009184181](https://github.com/Mannish2323/Nimmy/actions/runs/48505192640/job/149009184181)
contains:

```text
2026-12-10T08:30:21.8336846Z     The user requested httpx==0.28.0
2026-12-10T08:30:21.8337375Z     google-genai 1.14.0 depends on httpx<1.0.0 and >=0.28.1
2026-12-10T08:30:21.8407900Z ERROR: ResolutionImpossible: for help visit https://pip.pypa.io/en/latest/topics/dependency-resolution/#dealing-with-dependency-conflicts
```

The rollback also removed approved Android screens, native personal tools and
reminder review. PR #4 was closed without merging; its branch and history were
retained. The existing compatible pin in the active implementation was retained.
PRs #1 and #2 were already merged; their closed status is expected.

Old failed workflow runs remain historical records. Closing a rollback and
repairing current checks do not erase earlier failures.

## Corrected branch relationship

`nimmy-python-core` has **no common ancestor** with `main`. The earlier audit's
`git rev-list --left-right --count` output is a count of disjoint reachable
commits, not evidence that this separate history is an ordinary behind branch.
The historical raw audit is preserved, and this interpretation supersedes its
earlier ahead/behind description.

```text
$ git merge-base origin/main origin/nimmy-python-core
(no output; exit status 1)
```

The merged design and CI-fix branch heads are ancestors of main. All six branch
histories were retained during the recovery. No force push is required.

## APK identity

The inspected file is `NIMMY-1.1.0-Android-debug.apk`, 258,221,818 bytes, package
`ai.nimmy.nimmy`, version `1.1.0` / code `2`, minimum API `24`, target API `36`.
It was built from `6b1d788fc61dfadbe6552ec74fdee4aa8afbe8f0` in successful
[run 48503124693, attempt 2](https://github.com/Mannish2323/Nimmy/actions/runs/48503124693/attempts/2).

```text
$ sha256sum NIMMY-1.1.0-Android-debug.apk
22bfb0f7cab64b5ec25c385f04f5ba51b69ed93b92eda1acce31b71d8ebc92cc  NIMMY-1.1.0-Android-debug.apk
```

The [APK inspection record](2026-12-10-apk/README.md) documents package,
permissions and Android v2 signature checks. Promotion reuses these bytes and
their original debug signer. A release tag can include later workflow/docs
changes; its provenance must separately identify the original APK source and
verify that the application tree is unchanged.

The default APK has no configured cloud AI endpoint and no trained Nimmy wake
classifier. It supports the documented local flows and manual voice controls.
Physical-device acceptance, live provider configuration and owner release
signing remain open.


## Bounded Android retry change

The workflow calls `scripts/ci/build_android_debug.sh` after its unchanged
analyzer and mobile test gates. Only the observed Maven/Gradle HTTP 429 download
line permits another build attempt. Maximum attempts: three; waits: 30 and 60
seconds. A compiler failure or interruption keeps its original exit status.
Exhausted retries remain failed. Each attempt, combined output and helper-test
output are uploaded with the verification logs. No compiler/dependency version
or application source was changed for this repair.

`scripts/ci/test_build_android_debug.py` exercises immediate success, transient
recovery, original compiler-error status, exhaustion, an unrelated host and an
interruption, and mixed internal-retry/compiler-failure cases in isolated fixtures. Flutter and sleep are substituted in these
fixtures; this is not a physical-device or real network test.

```text
$ bash -n scripts/ci/build_android_debug.sh
(exit status 0)
$ python3 scripts/ci/test_build_android_debug.py
Ran 10 tests in 0.180s
OK
```

[Full local command evidence](raw/2026-12-10-android-retry-tests.txt) includes all
ten test names, workflow parsing and whitespace checks. A hosted build must
separately establish that the complete workflow runs after publication.


## Verified-artifact release workflow

`.github/workflows/android-preview-release.yml` runs only for the owned
repository on an allowed branch after a manifest push or manual dispatch.
Only its publishing job receives `contents: write` and `actions: read`.
`scripts/ci/publish_android_preview.py` checks the successful original run,
artifact identity, ZIP/APK hashes, committed signature-inspection metadata and
identical mobile Git tree before creating a draft prerelease. It verifies and
reads back all three assets before publishing. Existing tags and assets are
never moved or overwritten. A matching partial draft can resume.

The manifest is `releases/android-preview.json`; operational details and repeat
verification commands are in `releases/README.md`. The focused publisher harness
is committed as `scripts/ci/test_publish_android_preview.py`.

```text
$ NIMMY_APK_ARTIFACT_ZIP=/path/to/NIMMY-Android-Debug-1.1.0.zip python3 scripts/ci/test_publish_android_preview.py
Ran 8 tests in 1.343s
OK
```

[Publisher test evidence](raw/2026-12-10-release-validator-tests.txt) distinguishes
the real-archive extraction from isolated publication/recovery fixtures. Hosted
validation skips the optional real-archive test until the publishing step itself
downloads and checks the actual artifact. These local checks are not a claim
that GitHub publication already occurred.

## Files in the recovery change

- `.github/workflows/android-primary.yml`
- `.github/workflows/android-preview-release.yml`
- `scripts/ci/build_android_debug.sh`
- `scripts/ci/test_build_android_debug.py`
- `scripts/ci/publish_android_preview.py`
- `scripts/ci/test_publish_android_preview.py`
- `releases/android-preview.json`
- `releases/README.md`
- `docs/evidence/2026-12-10-github-recovery.md`
- `docs/evidence/raw/2026-12-10-android-retry-tests.txt`
- `docs/evidence/raw/2026-12-10-release-validator-tests.txt`


## Hosted draft visibility recovery

The first publication workflow at `cf0e3a0` created draft release `476411297`
successfully, but its immediate collection lookup did not return that new draft.
[Job 149032237417](https://github.com/Mannish2323/Nimmy/actions/runs/48511970708/job/149032237417)
stopped before any asset upload with:

```text
2026-12-10T09:11:43.2373847Z   File "/home/runner/work/Nimmy/Nimmy/scripts/ci/publish_android_preview.py", line 219, in main
2026-12-10T09:11:43.2375231Z     existing = {item["name"]: item for item in release["assets"]}
2026-12-10T09:11:43.2382916Z TypeError: 'NoneType' object is not subscriptable
```

The publisher now retains the creation response's numeric release ID, refreshes
that ID, uploads assets to its canonical upload endpoint, downloads by asset ID,
and publishes by PATCHing the same release ID. A later run resumes the existing
draft and preserves its original target; no draft deletion, duplicate creation,
asset overwrite or tag movement is required. Publisher/workflow changes now also
trigger the guarded verification/promotion workflow.

A regression fixture deliberately leaves the collection empty after successful
creation and verifies publication through the returned ID. It also verifies
partial-draft recovery from a later delivery commit without changing the target.
The updated publisher suite passed all nine tests, including the real archive:

```text
$ NIMMY_APK_ARTIFACT_ZIP=/path/to/NIMMY-Android-Debug-1.1.0.zip python3 scripts/ci/test_publish_android_preview.py
Ran 9 tests in 1.176s
OK
```

[Raw stable-ID regression output](raw/2026-12-10-release-stable-id-tests.txt)
supersedes the initial eight-test publisher count. Repository CI for `cf0e3a0`
passed all six jobs in [run 48511977477](https://github.com/Mannish2323/Nimmy/actions/runs/48511977477).
Actual release availability is verified separately after the repaired hosted run.


## Final hosted result and integration

All required workflows at `b0cb088316d8f4abb34bd9a71fdcac940dea1ac1` completed
successfully before PR #3 was merged:

| Gate | Result | Evidence |
| --- | --- | --- |
| Repository CI | All six jobs succeeded | [48512700519](https://github.com/Mannish2323/Nimmy/actions/runs/48512700519) |
| Primary Android | Analyzer clean; 260 mobile tests and 10 retry tests passed; Gradle APK build succeeded | [48512700394](https://github.com/Mannish2323/Nimmy/actions/runs/48512700394) |
| APK publication | Existing draft resumed; all three assets verified and published | [48512688312](https://github.com/Mannish2323/Nimmy/actions/runs/48512688312) |

The final Android build used one outer attempt and took 215.8 seconds in Gradle.
It did not encounter HTTP 429. The focused tests separately prove bounded retry
behavior and rejection of mixed compiler errors. [Exact final Android lines](raw/2026-12-10-android-final-gate.log)
are retained; the resulting CI archive is a separate build artifact and does not
replace the inspected APK selected for the release.

The hosted publisher ran nine tests with the optional local-archive case skipped;
its subsequent publishing step downloaded the actual source artifact, checked
its APK, uploaded assets, and downloaded all assets to verify their SHA-256
before publication. [Successful publication output](raw/2026-12-10-release-success.log)
and the [release receipt](2026-12-10-release.json) identify the public APK and its
metadata. All nine publisher tests had separately passed locally with the real
archive supplied.

[PR #3](https://github.com/Mannish2323/Nimmy/pull/3) was merged normally as
`97e11ee153ea73d08dc2e78b4025471eb2a86b0e`. The merge has both expected parents:
main `571a61cbf30234c2bd3ecbc2af631a870b856b68` and reviewed development
`b0cb088316d8f4abb34bd9a71fdcac940dea1ac1`. Its complete Git tree is exactly the
reviewed development tree, `02461833af0aafaffa77807f17987b901e30afe5`.
No force push or application rollback was used.

The follow-up documentation change updates `README.md`,
`docs/BRANCH_WORKFLOW.md` and `docs/MASTER_PROMPT_CONTEXT.md` for the integrated
main branch and direct release download, adds the release receipt and final raw
logs, and extends this report. The retained development branch is aligned by a
normal fast-forward after this documentation update. The application, backend
and web runtime source remains identical to the inspected build's recorded trees.

The public preview is [v1.1.0-preview.1](https://github.com/Mannish2323/Nimmy/releases/tag/v1.1.0-preview.1).
It contains the original inspected APK, `PROVENANCE.json` and `SHA256SUMS`.
The remaining physical-device, live-provider, wake-word, sync, signing and
production acceptance limits above still apply.
