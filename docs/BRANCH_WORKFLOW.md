# Branches and Git updates

This repository uses `main` as its GitHub landing page and integration branch.
The current Android development build is on
[`codex/nimmy-foundation-roadmap`](https://github.com/Mannish2323/Nimmy/tree/codex/nimmy-foundation-roadmap),
with [PR #3](https://github.com/Mannish2323/Nimmy/pull/3) open as a draft.
The documentation refresh is published to both existing branches; it does not
merge the application changes into `main`.

## Why an update may not appear on GitHub

`git push` updates the remote branch selected by the command or its upstream.
GitHub's repository home displays the default branch, currently `main`. A
successful push to the development branch does not change files shown on `main`.
Select the matching branch in GitHub or open its direct link to inspect the update.

On 10 December 2026, before this documentation refresh, `main` was at
`b9f408229a46911f74b3b00ac0b9828dc0a28fa8` and the development branch was at
`31201c21182c158afda25e8b160f5281b59f9e80`, **10 commits ahead** of `main`.
The published source was present on GitHub; PR #3 had not been merged.

## Branch audit

This is a dated snapshot, not a claim that branch references never change.
Commit containment was checked against the fetched remote refs. Detailed command
output is in the [audit record](evidence/2026-12-10-branch-audit.json).

| Branch | Observed state | Recommended treatment |
| --- | --- | --- |
| `main` | Default integration branch; contains merged PRs #1 and #2 | Keep as the integration branch |
| `codex/nimmy-foundation-roadmap` | Current Android implementation; open draft PR #3 | Continue current Android development here |
| `design/android-paper-companion` | Its head commit is an ancestor of `main`; PR #2 merged | Eligible for later branch cleanup; no unique commits beyond `main` |
| `fix/ci-python-tests` | Its head commit is an ancestor of `main`; PR #1 merged | Eligible for later branch cleanup; no unique commits beyond `main` |
| `nimmy-python-core` | One commit outside `main`; separate historical implementation | Preserve until its unique work is reviewed |
| `revert-2-design/android-paper-companion` | One unmerged revert commit; open PR #4 | Review the intended design rollback before deciding its future |

[PR #4](https://github.com/Mannish2323/Nimmy/pull/4) reverses design changes from
PR #2 across 37 files. Its patch also removes native personal tools and reminder
review, and changes `httpx==0.28.1` back to `httpx==0.28.0` while retaining
`google-genai==1.14.0`. That is the dependency pin corrected by merged
[PR #1](https://github.com/Mannish2323/Nimmy/pull/1). Review this regression along
with the intended UI rollback before merging. A revert is not a way to
synchronize branches or fix Git authentication. Branch names alone are not
evidence that work is safe to discard. This documentation update does not delete
branches or merge either open application PR.

## Recommended development flow

For the current Android work, use the existing development branch. First inspect
your working tree and preserve any unfinished changes before switching branches:

```sh
git status --short --branch
git remote -v
git fetch --prune origin
git branch -vv
```

If this is a clone made with `--single-branch`, inspect its fetch configuration:

```sh
git config --get-all remote.origin.fetch
```

For this repository, a clone intended to inspect every branch can use:

```sh
git config --local --replace-all remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git fetch --prune origin
```

If the development branch exists locally, switch to it. Otherwise, create a local
tracking branch from its already existing remote branch:

```sh
git switch codex/nimmy-foundation-roadmap
```

Or, only when the local branch does not yet exist:

```sh
git switch --track origin/codex/nimmy-foundation-roadmap
```

With a clean working tree, obtain changes without creating an unexpected merge:

```sh
git pull --ff-only
```

Stage the files you actually intend to publish. For a README edit:

```sh
git diff -- README.md
git add README.md
git commit -m "docs: update project README"
git push -u origin codex/nimmy-foundation-roadmap
```

The explicit branch name makes the push target clear. `git push` does not upload
uncommitted working-tree edits. After the push, compare local and remote heads:

```sh
git rev-parse codex/nimmy-foundation-roadmap
git ls-remote --heads origin refs/heads/codex/nimmy-foundation-roadmap
```

Matching commit hashes prove that branch was published. A failed CI job is a
separate result from a failed push: the commit can be present while its checks
need attention. Promote application changes to `main` through the matching PR
after reviewing its code, checks and remaining acceptance gates. Publishing the
same documentation to both existing branches gives them separate documentation
commits; use the ordinary PR merge path when integrating the Android work.

## Push troubleshooting

| Observed message or behavior | Meaning | Next step |
| --- | --- | --- |
| `Everything up-to-date` while files still look edited | There may be no new commit on the selected branch | Check `git status`, inspect the diff, commit the intended files, then push |
| New commit appears on a feature branch but not the repository home | GitHub is displaying `main` | Select the pushed branch; merge the appropriate PR when ready |
| No upstream branch | Git does not have a default remote tracking branch | Use the explicit `git push -u origin codex/nimmy-foundation-roadmap` command |
| `non-fast-forward` or rejected because the remote contains work | Local and remote histories need reconciliation | Fetch and inspect both histories; preserve work and resolve the divergence before retrying |
| `could not read Username`, authentication failed or permission denied | This Git client lacks accepted credentials or access | Sign in using the client's supported GitHub authentication, or configure an approved credential manager/SSH key |
| Checks are failing after a successful push | GitHub received the commit; a workflow failed | Open the failed job and address its reported cause |

Do not embed access tokens in remote URLs or commit credentials. Avoid force
pushes as a routine update fix; they can discard someone else's remote commits.

The assistant's workspace used a single-branch fetch configuration; it was
expanded to all remote branches and set to repository-local `push.default=simple`.
Its native HTTPS `git push --dry-run` could not authenticate because that shell
has no GitHub credentials. The connected GitHub integration is a separate
authenticated path and is used to publish the documentation. This observation
does not diagnose the credentials on the owner's phone or computer; that needs
the exact message from that client.

## Scope of the documentation refresh

- Updated the project landing page on `main` and the active development branch.
- Added this branch guide and the dated command-level audit record.
- Retained all six remote branches and both open application PRs.
- Kept the verified application/backend/web source unchanged.

No branch protection was added or bypassed. The audit's GitHub branch listing
reported these branches as unprotected; repository administration is a separate
setting from the branch-selection and credential issues described here.
