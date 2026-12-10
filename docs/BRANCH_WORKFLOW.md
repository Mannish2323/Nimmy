# Branches and Git updates

`main` contains the integrated Android foundation from
[PR #3](https://github.com/Mannish2323/Nimmy/pull/3) and is the source to use for
the current app. The existing `codex/nimmy-foundation-roadmap` branch is retained
for continued development and aligned with `main` after this integration.

The [Android preview release](https://github.com/Mannish2323/Nimmy/releases/tag/v1.1.0-preview.1)
provides the verified debug APK as a downloadable release asset. Its
[provenance](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/PROVENANCE.json)
records both the original APK build and the publishing commit. This is a
development preview; physical-device acceptance and the remaining product
features retain their documented status.

## Pull-request status

| Pull request | Outcome | Meaning |
| --- | --- | --- |
| [#1 — Python CI fixes](https://github.com/Mannish2323/Nimmy/pull/1) | Merged | Corrected test execution and the HTTPX dependency conflict |
| [#2 — Android design](https://github.com/Mannish2323/Nimmy/pull/2) | Merged | Incorporated the approved Android interface |
| [#3 — Android foundation](https://github.com/Mannish2323/Nimmy/pull/3) | Merged | Integrated owner protection, reviewed actions, voice controls and the microdroplet orb |
| [#4 — Design rollback](https://github.com/Mannish2323/Nimmy/pull/4) | Closed without merging | Preserved the current implementation and dependency fix; retained the rollback branch and history |

A merged pull request also appears under GitHub's **Closed** tab. That is the
normal record of completed integration. A closed, unmerged pull request means
its proposed changes were not applied.

PR #4 reversed 37 files from the earlier design work, including native personal
tools and reminder review. It also changed `httpx==0.28.1` back to `0.28.0` while
retaining `google-genai==1.14.0`, which requires HTTPX 0.28.1 or newer. Its
[failed dependency-install job](https://github.com/Mannish2323/Nimmy/actions/runs/48505192640)
records that conflict. Closing the rollback keeps the corrected dependency and
current Android work in `main`; it does not erase the historical failure.

## Branch inventory

This is a snapshot of the integration on **10 December 2026**. Fetch the remote
again before relying on branch positions for a later change.

| Branch | State after integration | Treatment |
| --- | --- | --- |
| `main` | Default branch; contains merged PRs #1, #2 and #3 | Use for the current source and new development baseline |
| `codex/nimmy-foundation-roadmap` | Retained development branch, aligned with `main` | Reuse for related work and open a new PR for subsequent changes |
| `design/android-paper-companion` | Its head is contained in `main`; PR #2 merged | Retained; has no unique work beyond the integrated history |
| `fix/ci-python-tests` | Its head is contained in `main`; PR #1 merged | Retained; has no unique work beyond the integrated history |
| `nimmy-python-core` | Separate history with no common ancestor with `main` | Preserve and review independently before considering any integration |
| `revert-2-design/android-paper-companion` | Contains the unmerged rollback; PR #4 closed | Preserve as historical work; do not merge it to synchronize branches |

The [earlier audit record](evidence/2026-12-10-branch-audit.json) retains its original
command output and pre-integration PR state. One earlier interpretation needs a
correction: `nimmy-python-core` must not be described using an ordinary
ahead/behind count. A subsequent local merge-base check and GitHub comparison
both reported no common ancestor with `main`. Its files and commits remain
preserved.

## Why an update may not appear on GitHub

`git push` updates the remote branch selected by the command or its upstream.
GitHub's repository home displays the default branch, `main`. A successful push
to the development branch appears on that branch immediately, while updating
`main` requires integration of the change.

Before PR #3 was merged, the current Android implementation existed on
`codex/nimmy-foundation-roadmap` while the default branch still showed the older
application. The earlier documentation refresh reached both branches, but it
did not itself merge the application code. PR #3 now supplies that integration.

A failed check is also separate from a failed push: GitHub can receive a commit
successfully and then report a workflow error for that commit.

## Continue development without duplicating branches

Inspect your working tree and preserve unfinished changes before switching:

```sh
git status --short --branch
git remote -v
git fetch --prune origin
git branch -vv
```

If a clone was made with `--single-branch`, inspect its fetch configuration:

```sh
git config --get-all remote.origin.fetch
```

To inspect all existing branches in this repository:

```sh
git config --local --replace-all remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git fetch --prune origin
```

For a new checkout, use the integrated source directly:

```sh
git clone --branch main https://github.com/Mannish2323/Nimmy.git
```

For continued work in an existing clone, switch to the retained development
branch and bring in the current integration baseline:

```sh
git switch codex/nimmy-foundation-roadmap
git pull --ff-only origin codex/nimmy-foundation-roadmap
git merge --ff-only origin/main
```

If that branch does not exist locally, create its local tracking branch first:

```sh
git switch --track origin/codex/nimmy-foundation-roadmap
```

These commands deliberately stop if the histories have diverged. Inspect and
reconcile the local and remote work before proceeding; do not reset or force
push to make the error disappear.

Stage the files intended for publication. For a README edit:

```sh
git diff -- README.md
git add README.md
git commit -m "docs: update project README"
git push -u origin codex/nimmy-foundation-roadmap
```

`git push` does not upload uncommitted edits. After the push, compare the local
and remote heads:

```sh
git rev-parse codex/nimmy-foundation-roadmap
git ls-remote --heads origin refs/heads/codex/nimmy-foundation-roadmap
```

Matching hashes establish that the selected branch was published. Open a new
pull request into `main` for the new change, review its diff and checks, and merge
when its applicable gates pass. PR #3 remains the record of the earlier
foundation integration.

## Push and CI troubleshooting

| Message or behavior | Meaning | Next step |
| --- | --- | --- |
| `Everything up-to-date` while files look edited | No new commit may exist on the selected branch | Inspect `git status` and the diff, commit the intended files, then push |
| New commit appears on a development branch but not the repository home | GitHub is displaying `main` | Select the pushed branch; integrate the appropriate PR after review |
| No upstream branch | Git has no default tracking branch for the push | Use `git push -u origin codex/nimmy-foundation-roadmap` |
| `non-fast-forward` or a rejected push | Local and remote histories need reconciliation | Fetch, inspect both histories and preserve all work before retrying |
| `could not read Username`, authentication failed or permission denied | This Git client lacks accepted credentials or access | Use the client's supported GitHub authentication or an approved credential manager/SSH key |
| A check fails after a successful push | The commit is present; its workflow failed | Inspect the failing step and fix its specific cause |
| An old workflow run remains red after a later fix | Historical results remain attached to their original commits | Check the latest intended commit and successful rerun; retain the old diagnostic record |

The Android packaging failure on
[run 48506767718](https://github.com/Mannish2323/Nimmy/actions/runs/48506767718)
occurred after analysis and all 260 tests passed. Maven Central returned HTTP 429
while Gradle downloaded Kotlin dependencies. The packaging wrapper now keeps
individual attempt logs and applies a bounded retry to this specific download
failure. Compiler, analyzer and test failures remain failures. A retry is not
evidence that an application defect was fixed.

Do not embed access tokens in remote URLs or commit credentials. The assistant's
workspace originally fetched only one branch; it now fetches all branches and
uses repository-local `push.default=simple`. Native HTTPS `git push --dry-run`
could not authenticate in that shell because it had no GitHub credentials. The
connected GitHub integration provides the separate authenticated publishing
path used for this work. This does not establish whether the owner's phone or
computer has a credential problem; that requires the exact error from that
client.

## Integration and delivery scope

- Integrated PR #3 and closed PR #4 without applying its rollback.
- Retained all six existing branches and their history.
- Aligned the retained development branch with the integration baseline.
- Published the inspected APK with checksums and provenance as an Android preview.
- Kept the application, backend and web source unchanged from the verified build;
  CI and delivery changes improve how that build is checked and distributed.

Historical Actions errors and dated evidence remain available. Branch protection
was not added or bypassed as part of this work; repository administration is
separate from branch selection, authentication and the CI fixes described here.
