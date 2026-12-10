# Primary Android workflow context fix — 10 December 2026

Status: **The invalid expression context was reproduced locally and corrected; the corrected remote workflow has not yet been observed.** This follow-up does not change mobile source, dependency versions, test gates, or the locally built APK.

## Observed remote failure

The first published primary workflow at commit `c3db9070dfd83ff7f6189b2783431f8084c08ef6` produced [run 48475867420](https://github.com/Mannish2323/Nimmy/actions/runs/48475867420). The parent agent retrieved these API fields: `event=push`, `conclusion=failure`, and an empty jobs list (`jobs=[]`). The connector did not expose the relevant check-run annotation, and the public fetch was unavailable. No exact GitHub annotation text is asserted here, and no app compiler or test failure is inferred from a run that launched no jobs.

## Reproduction and correction

GitHub's official [context availability table](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts#context-availability) excludes `runner` from `jobs.<job_id>.env`. The published workflow used `${{ runner.temp }}` in two fields at that location: `NIMMY_LOG_DIR` and `GRADLE_USER_HOME`.

The official actionlint v1.7.12 release reproduced both invalid expressions in the saved original workflow, exiting 1. The exact output is retained in [the before log](2026-12-10-mobile-logs/workflow-context-actionlint-before.txt). This is actionlint's diagnostic, not an obtained GitHub annotation.

The correction removes those two job-level expressions and adds an initializer immediately after checkout. At runtime it writes the same `$RUNNER_TEMP/nimmy-primary-logs` and `$RUNNER_TEMP/nimmy-gradle` paths to `$GITHUB_ENV`. GitHub documents that these values become available to [subsequent steps](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands#setting-an-environment-variable), which is where this workflow first uses them. The existing `${{ runner.temp }}` in the log-upload step's `with.path` remains valid according to the context table.

No analyzer exclusion, test omission, `continue-on-error`, SDK change, or permission expansion was introduced. A parsed YAML comparison confirmed that the only workflow changes are the two removals and the new runtime initializer.

## Actual local validation

| Check | Result |
| --- | --- |
| actionlint on the original published workflow | Exit 1; two disallowed `runner` expressions |
| actionlint on the corrected workflow, default options | Exit 0; no diagnostics |
| YAML parsing and bounded semantic diff | Passed |
| `bash -n` on every `run` block | Passed, seven blocks |
| Execute initializer in an isolated temporary directory | Passed; both expected environment values, including paths containing spaces |
| Flutter analysis, tests, and APK build in this follow-up | Not repeated; no executable mobile source changed |
| Corrected remote primary Actions run | Not yet observed in this record |
| Physical Android device and live services | Not run |

The actionlint archive was downloaded from its [maintainer's v1.7.12 release](https://github.com/rhysd/actionlint/releases/tag/v1.7.12) and verified against both the release API asset digest and published checksums. SHA-256: `8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8`. The tool version and download evidence are in [the tool record](2026-12-10-mobile-logs/workflow-context-tool.txt). ShellCheck is not installed in this environment; actionlint ran with its default options, and the separate Bash syntax check does not claim ShellCheck coverage.

Raw evidence:

- [Original workflow actionlint failure](2026-12-10-mobile-logs/workflow-context-actionlint-before.txt).
- [Corrected workflow actionlint success](2026-12-10-mobile-logs/workflow-context-actionlint-after.txt).
- [Exact validation program, commands, and output](2026-12-10-mobile-logs/workflow-context-validation.txt).
- [Tool provenance, version, and checksum](2026-12-10-mobile-logs/workflow-context-tool.txt).

The earlier YAML, Bash, and action-pin checks were limited checks: they did not validate GitHub expression-context availability. That omission allowed this configuration defect through the pre-publication review. The earlier [successful local analyzer, 146-test suite, and APK build](2026-12-10-mobile-baseline.md) remain separate, historical results; they do not establish remote workflow success.
