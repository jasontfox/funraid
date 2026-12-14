# Funraid

Funraid is a native iOS app for managing Unraid. The [concepts brief](concepts_brief.md) describes the first release.

## Run on an iPhone

Open `Funraid.xcodeproj` in Xcode with an iOS 26 SDK. Select your signing team for the Funraid app target, choose an iPhone running iOS 26 or later, and run the shared Funraid scheme.

In Unraid, open **Settings → Management Access** to find the trusted HTTPS URL and create a read-only API key with access to server variables and the array. Use the Tailscale HTTPS URL when your iPhone is connected to the tailnet or a trusted LAN HTTPS URL for direct local access. Enter the server address and key in Funraid. After verifying and saving the connection, Funraid shows the server name, Unraid version, array status, and parity check activity. Expand **Attached drives** under **Storage** to see the data and parity drives returned by Unraid with their status codes. Open **Storage Detail** for array totals and each returned data or pool device’s filesystem space, slot status, and I/O error count.

Open **Dashboard → Storage → Array Management** in v0.20.0 to see array mode and disk work. On eligible arrays running Unraid 7.4.1, you can stop an idle array in Normal mode, start or pause a parity check, resume a non-correcting check, or cancel a check. Confirm each action individually. **Write corrections to parity** defaults to off every time you confirm a new check. Use **Array Operation** in the Unraid WebGUI to start the array, resume a correcting check, or act when Funraid keeps a control unavailable. Array Management is read-only on Unraid 7.4.0.

The screen uses Array and Vars read access (`ARRAY:READ_ANY` and `VARS:READ_ANY`). Array Stop and the parity controls also require `ARRAY:UPDATE_ANY` on the saved API key. That grant includes other Unraid operations such as adding disks, mounting or unmounting array disks, and clearing disk statistics.

Open **Parity History** under **Storage** to see the newest 20 dated check records, with the reported result, duration, and errors.

Open **Server Overview** to see server uptime, CPU usage, memory usage, and when Funraid fetched the readings. Pull to refresh. The screen uses the saved API key and requires server information read access (`INFO:READ_ANY`). If the screen reports a permission error, create a replacement key with that access and the read permissions you already use. Save it in **Connection Settings**.

Open **Docker** to see the server's containers, including stopped containers, with their running state, update status, and autostart setting. Pull to refresh. Docker uses the same saved API key as Storage and requires Docker read access.

If Docker reports a permission error, create a replacement key in Unraid under **Settings → Management Access → API Keys**. Grant Docker, Array, and Vars read access (`DOCKER:READ_ANY`, `ARRAY:READ_ANY`, and `VARS:READ_ANY`). In Funraid, open **Connection Settings**, enter the key in **New API key**, and tap **Save connection**.

Tap a container to see its details, start or stop it, and update it when Unraid reports an available image. The **Update** activity sheet shows the request and the result of checking for a changed image. If Funraid cannot confirm the update, check the container in the Unraid WebGUI before retrying. **Open Web UI** opens the container's reported address in your browser when available. The address may require LAN access or a Tailscale subnet route.

Start, Stop, and Update also require Docker update access (`DOCKER:UPDATE_ANY`). Add this grant and Docker read access (`DOCKER:READ_ANY`) to a replacement key with the permissions you already use, then save it in **Connection Settings**. Live Docker actions were verified on Unraid 7.4.1.

Open **Shares** to see share names and the available space reported by Unraid. Shares backed by the same storage can show the same free space. Pull to refresh the list. To resolve a Shares permission error, save a replacement key in **Connection Settings** with Shares read access (`SHARE:READ_ANY`) and your existing permissions.

Open **Plugins** to see installed Unraid OS plugin names from their manifest files. The screen uses the saved key and requires Configuration read access (`CONFIG:READ_ANY`).

Open **Virtual Machines** to see each guest’s name and current power state. The screen requires Virtual Machines read access (`VMS:READ_ANY`). It reports when the inventory is unavailable, such as when Unraid’s VM Manager cannot provide a list.

Open **Notifications** to see the first 20 entries in Unread and Archive, with totals reported by Unraid. Swipe right on an unread notice to **Archive** it. Swipe left on an archived notice and tap **Mark Unread** to restore it. Funraid refreshes both sections after a move.

Reading requires Notifications read access (`NOTIFICATIONS:READ_ANY`). Moving a notification requires Notifications update access (`NOTIFICATIONS:UPDATE_ANY`) on the same saved key. If Unraid denies the action, create a replacement key with update access and your existing permissions, then save it in **Connection Settings**.

Open **Network and Services** for the server’s reported interface states and service status. Interfaces use Information read access (`INFO:READ_ANY`). Reported services use Services read access (`SERVICES:READ_ANY`). Each section can load with its own grant.

Open **Power** to see reported UPS status, charge and estimated runtime. It uses Configuration read access (`CONFIG:READ_ANY`) and identifies readings that may be API defaults.

Open **System Log** for the latest 25 lines of the current syslog. The screen uses Logs read access (`LOGS:READ_ANY`) and skips files over 8 MiB because Unraid scans the file to return the excerpt.

Open **Boot Devices** under **Storage** for reported USB flash or internal boot devices, slot status, filesystem and per-device filesystem space. The screen uses Array read access (`ARRAY:READ_ANY`).

Open **Server Settings** for the server name, description, and model, local license metadata, the reported time zone and synchronization setting, and the saved key’s API roles. Each section loads independently with its read grant (`REGISTRATION:READ_ANY`, `VARS:READ_ANY`, or `ME:READ_ANY`). Use the Unraid WebGUI to check for OS updates.

In **Server Settings → WebGUI**, view the current theme, choose Azure, Black, Gray, or White, and tap **Save Theme**. Reading requires Display read access (`DISPLAY:READ_ANY`) and saving requires Customizations update access (`CUSTOMIZATIONS:UPDATE_ANY`). After Funraid confirms the change, reload the Unraid WebGUI to see it.

Open **Remote Access** to read the configured Unraid Connect WebGUI access mode and forwarding method on servers that expose the plugin query. It uses Connect read access (`CONNECT:READ_ANY`). Funraid continues to use your saved HTTPS connection.

Run the tests from **Product → Test** in Xcode.

## Architecture

Use the [feature iteration plan](docs/feature-iteration-plan.md) to scope, verify, and release the next Unraid management area. Follow the [shared architecture and UI patterns](docs/architecture.md) when designing and implementing it.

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
