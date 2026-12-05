# Funraid

Funraid is a native iOS app for managing Unraid. The [concepts brief](concepts_brief.md) describes the first release.

## Branches

| Branch | Role |
| --- | --- |
| `main` | Stable release history. Tag releases here. |
| `develop` | Integrate changes for the next release. |
| `feature/<name>` | Branch from `develop` and merge back into `develop`. |
| `release/<version>` | Branch from `develop` and merge into `main`. |
| `hotfix/<name>` | Branch from `main` and merge back into `main`. |

Open pull requests for merges into `develop` and `main`. Cut a release branch when the planned changes are ready and use it to stabilize that release while development continues.

Merge a release or hotfix into `main` with a merge commit. Put an annotated version tag such as `v0.1.0` on that commit. Merge `main` back into `develop` to carry forward release fixes. If a hotfix lands while a release branch is open, merge `main` into that branch too.

## Future GitHub Actions

- Build and test the shared Xcode scheme on macOS for pull requests targeting `develop`, `release/*`, and `main`.
- Run release automation from version tags such as `v0.1.0`. Verify that the tagged commit is on `main` before packaging. Decide how to sign and distribute builds when adding the release workflow.

[GitHub Actions workflow triggers](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)
