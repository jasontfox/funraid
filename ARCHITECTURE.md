# Funraid architecture and development

Funraid uses one saved server profile, containing a trusted HTTPS base address and an API key stored in the iPhone’s Keychain. Features share the HTTPS connection and load through Unraid’s API. The phone routes requests over its existing Tailscale or LAN connection. The **Remote Access** screen reports Unraid Connect settings independently of that route. [Shared architecture and UI patterns](docs/architecture.md) · [First-release concepts](concepts_brief.md)

Use the [feature iteration plan](docs/feature-iteration-plan.md) to scope, verify, and release the next management area. Run the shared Funraid scheme’s tests with **Product → Test** in Xcode.

## API permissions

Use a read-only key for setup and add the specific update permissions needed for the actions you use. All features use the same saved key. Include Array and Vars read access in any replacement key so Funraid can verify the connection. [Connection and key setup](README.md#run-on-an-iphone)

| Feature | Read permissions | Update permissions and behavior |
| --- | --- | --- |
| Connection and dashboard | `ARRAY:READ_ANY`, `VARS:READ_ANY` | The dashboard shows server identity and version, array status, and parity activity. |
| Attached drives, Storage Detail, Boot Devices, Parity History | `ARRAY:READ_ANY` | Storage Detail reports array totals and per-device space, slot status, and I/O errors. Boot Devices reports boot-device status, filesystem, and space. Parity History shows the latest 20 dated checks with their reported results, duration, and errors. |
| Array Management | `ARRAY:READ_ANY`, `VARS:READ_ANY` | `ARRAY:UPDATE_ANY` enables the supported controls on eligible Unraid 7.4.1 arrays. This grant also covers adding disks, mounting or unmounting array disks, and clearing disk statistics. [Array Management design and version gates](docs/designs/funraid-array-management.md) |
| Server Overview | `INFO:READ_ANY` | Shows uptime, CPU and memory use, and the time of the last fetch. |
| Docker | `DOCKER:READ_ANY` | `DOCKER:UPDATE_ANY` is required to start, stop, or update containers. Live writes were verified on Unraid 7.4.1. The **Update** activity sheet shows the request and the result of checking for a changed image. |
| Shares | `SHARE:READ_ANY` | Shares on the same storage can report the same available space. |
| Plugins | `CONFIG:READ_ANY` | Names come from Unraid OS plugin manifests. |
| Virtual Machines | `VMS:READ_ANY` | Reports guest names and power states, or that inventory is unavailable. |
| Notifications | `NOTIFICATIONS:READ_ANY` | `NOTIFICATIONS:UPDATE_ANY` is required to archive a notice or mark it unread. The first 20 entries and server totals appear for each section. Funraid refreshes both sections after a move. |
| Network and Services | `INFO:READ_ANY` for interfaces, `SERVICES:READ_ANY` for services | Each section can load with its own grant. |
| Power | `CONFIG:READ_ANY` | Reports UPS status, charge, and estimated runtime, with a note for readings that may be API defaults. |
| System Log | `LOGS:READ_ANY` | Shows the latest 25 lines of the current syslog. Funraid skips files over 8 MiB because Unraid scans the file to return an excerpt. |
| Server Settings | `REGISTRATION:READ_ANY`, `VARS:READ_ANY`, and `ME:READ_ANY` for local license metadata, server identity and reported time settings, and saved-key roles, respectively | Sections load independently with their corresponding grants. Check for OS updates in the Unraid WebGUI. |
| WebGUI | `DISPLAY:READ_ANY` | `CUSTOMIZATIONS:UPDATE_ANY` is required to save an Azure, Black, Gray, or White theme. Reload the Unraid WebGUI after Funraid confirms the change. |
| Remote Access | `CONNECT:READ_ANY` | Shows the configured WebGUI access mode and forwarding method when the Unraid Connect plugin exposes the query. |

## Branches

| Branch | Role |
| --- | --- |
| `main` | Stable release history. Tag releases here. |
| `develop` | Integrate changes for the next release. |
| `feature/<name>` | Branch from `develop` and merge back into `develop`. |
| `release/<version>` | Branch from `develop` and merge into `main`. |
| `hotfix/<name>` | Branch from `main` and merge back into `main`. |

Open pull requests for merges into `develop` and `main`. Cut a release branch when the planned changes are ready and use it to stabilize that release while development continues.

Merge a release or hotfix into `main` with a merge commit. Put an annotated version tag such as `v0.1.0` on that commit and publish the GitHub source release from the tag. Merge `main` back into `develop` to carry forward release fixes. If a hotfix lands while a release branch is open, merge `main` into that branch too.

After merging into a release branch, `develop`, or `main`, verify that the destination contains the completed work before deleting its feature or temporary branch locally and remotely. If the merge was partial or squashed, delete the branch only after verifying that all its changes are present. Preserve pending commits and worktree changes, and keep `main`, `develop`, `release/<version>` branches, and tags.

## Future GitHub Actions

- Build and test the shared Xcode scheme on macOS for pull requests targeting `develop`, `release/*`, and `main`.
- Run release automation from version tags such as `v0.1.0`. Verify that the tagged commit is on `main` before packaging. Decide how to sign and distribute builds when adding the release workflow.

[GitHub Actions workflow triggers](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)
