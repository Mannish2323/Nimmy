# Android preview delivery

`android-preview.json` selects one already built and reviewed Android debug APK. Changing this manifest or the publisher workflow/scripts on `main` or `codex/nimmy-foundation-roadmap` starts **Publish verified Android preview**. An unchanged manifest verifies the existing release or resumes its matching draft. The workflow can also be run manually from either branch.

The publisher checks the successful source run and attempt, repository, workflow, artifact identity, ZIP digest, APK digest and package metadata recorded by the existing inspection. The publishing commit and original build must have the same `apps/mobile` Git tree. It then creates a draft prerelease, uploads the APK, checksum file and provenance, verifies the stored digests and downloaded assets, and publishes it with `latest=false`.

The Git tag points to the publishing commit; `PROVENANCE.json` separately records the exact original APK build commit. This preserves the tested APK and its debug signing certificate when only documentation or delivery workflows changed.

Published assets and tags are never overwritten or moved. Rerunning an unchanged manifest verifies the existing release. A partial draft can resume only when any already uploaded assets match. A different mobile tree, checksum, existing tag or asset fails the job. Publish a new preview tag for a newly reviewed APK.

The workflow has job-scoped `contents: write` for releases and `actions: read` for the source artifact. It uses the built-in Actions token, is disabled for pull request events and forks, and requires no personal access token or owner signing key.

This is development distribution. It does not add a cloud AI endpoint, trained wake-word model, production signing or physical-device verification. Keep those limits in the release notes.

References: [GitHub token permissions](https://docs.github.com/en/actions/tutorials/authenticate-with-github_token), [create a release](https://cli.github.com/manual/gh_release_create), [upload release assets](https://cli.github.com/manual/gh_release_upload).

## Publisher checks

Run `python3 scripts/ci/test_publish_android_preview.py` from the repository root.
The isolated tests exercise failure and resume paths without a network or release
mutation. To include the real archive extraction check, set
`NIMMY_APK_ARTIFACT_ZIP` to a downloaded ZIP for the selected Actions artifact.
Without that variable, that single real-archive test is explicitly skipped; the
publish step itself always checks the downloaded archive and APK.
