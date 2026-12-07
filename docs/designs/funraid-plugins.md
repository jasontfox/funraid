# Funraid Plugins

- **Author** @jasontfox
- **Status** Approved

## Overview

Add a read-only **Plugins** screen listing the Unraid OS plugins reported by the saved server. Unraid records installed OS plugins with local `.plg` manifest files. The API returns the names of those files. [Concepts brief and live API evidence](funraid-plugins/concepts_brief.md)

## The Problem

Docker lists installed containers. A user has to open the Unraid web interface to see the OS plugins available on the host.

## Goals

- Show an alphabetical inventory using the plugin filenames returned by Unraid.
- Reuse the secure connection and key already used by Storage, Shares, Server Overview, and Docker.
- Show actionable permission, connection failure, and empty states without blocking other screens.

## Non-Goals

Catalog browsing, API extension packages, OS-plugin versions, update detection, and plugin changes are future work. Leave installed containers in Docker.

## Critical User Journeys

1. Open **Plugins** from the dashboard to identify the installed plugins by their names. Pull to refresh or tap **Refresh Plugins**.
2. If permission is denied, open **Connection Settings** and save a replacement key. The replacement keeps the reads already in use and adds Configuration read access.
3. If a refresh fails, keep the prior inventory visible with its fetch time and offer a recovery action.

## Technical Plan

Use the shared authenticated transport with this read. It sends the saved key only to the saved HTTPS origin.

```graphql
query FunraidInstalledPlugins { installedUnraidPlugins }
```

| Result | Display behavior |
| --- | --- |
| Valid manifest name | Accept a filename ending with the case-sensitive suffix `.plg`. Require a stem with a character other than whitespace, and reject forward and backward slashes. Keep the exact filename as row identity and remove only the suffix for display. Sort displayed stems with Swift’s localized natural order, then compare the original filenames lexicographically when the localized comparison ties. |
| Unusable entry | Skip entries that fail the filename rule. Preserve the remaining rows and show **Some plugin entries are unavailable**. Drop exact duplicate filenames and keep the first returned instance. |
| Clean empty list | Show **No plugins reported**. The server can return an empty list when its manifest directory is unavailable. |
| Missing list or no usable entries | Show **Couldn’t load plugins** and **Retry**, unless a permission or key error explains the failure. |

Use the existing Catppuccin Mocha list with one label per row. The heading is **Plugins** and the row labels come from manifest filenames. Let long names wrap. A failed refresh leaves the prior list and its fetch time visible as stale. On a server or key replacement, cancel the outstanding load and clear the reading. Use the current profile generation, an identifier updated on every replacement or removal, to prevent an old reply from appearing for the new profile.

### Permissions and recovery

- HTTP 403 or a GraphQL `FORBIDDEN` or `UNAUTHORIZED` error with no path or a path beginning with `installedUnraidPlugins` displays **Configuration read permission required**. The permission check applies to the list as a whole.
- HTTP 401 or GraphQL `UNAUTHENTICATED` displays **Unraid rejected the saved API key**. Both permission and key errors provide **Connection Settings**.
- Tell the administrator to create an Unraid key under **Settings → Management Access → API Keys** with Configuration read access (`CONFIG:READ_ANY`) and the read permissions already in use. Reuse the existing Unraid client’s connection, timeout, certificate, and redirect messages and **Retry** for other failures. [Architecture and UI patterns](../architecture.md)

## Alternatives Considered

- Querying API packages would provide version fields, but would omit the installed OS plugins. The live host returned 12 OS filenames and zero API packages.
- Resolving version from a remote manifest would add an external request and would read available package metadata, which can differ from the installed version. Use the authoritative local file list supplied by Unraid.
- Combining Docker and plugins would force a combined failure or two resource states in one list. Keep existing Docker and add a distinct inventory.

## Non-Functional Requirements

Load on entry and on manual refresh, with one request at a time for the current profile. Concurrent refresh triggers share that in-flight request. Retain in-memory state until profile change. Keep iOS 26 and Unraid 7.4.0 as minimums. Use the same key, certificate validation, redirects policy, and timeouts. Use sanitized evidence in repository artifacts.

## Risks and Limits

- A manifest filename may differ from the name shown in the WebGUI. Display the filename stem and defer friendly titles until reported by the installed-plugin API.
- The API turns disk read errors for manifest enumeration into an empty list. The app can only say no plugins were reported.
- Both stored test keys could read the operation. Use a fixture for denied access.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/PluginsReading.swift` | Create | Define each row’s filename identity and displayed stem. The snapshot stores rows, a flag for unusable entries, and fetch time. Define permission and unavailable errors. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Decode the named query separately using tolerant strings and shared error paths. Treat a GraphQL error on the non-null list as a failed load. Skip invalid decoded filenames and sort usable rows. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Add the Plugins reader and profile-scoped task using the same one-load-at-a-time and profile generation checks as Shares. Expose a fetch closure for tests and exercise it with the `HeldRefresh` fixture in [ServerOverviewTests.swift](../../FunraidTests/ServerOverviewTests.swift). |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add the **Plugins** link under Docker and Shares. |
| `Funraid/PluginsView.swift` | Create | Add the compact inventory, refresh, retry, permissions, and stale state. Use `.task(id: state.generation)` and the existing Connection Settings view. |
| `FunraidTests/PluginsTests.swift` | Create | Use fixtures for success, partial, clean empty, unusable list, denied access, and rejected key. Use the injected reader to test refresh failure and profile change. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register new app and test files. Set version 0.5.0, build 5. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Describe the OS plugin inventory, permissions, verified host version, and remaining capability gaps. |

### Checkpoints

1. Add the read model and tests to their Xcode targets. Verify the exact query and saved key. Decode clean empty as success and malformed or missing list as failure. Assert filename case, spacing, slash rejection, sort order, duplicate handling, retained valid names, and an explicit error at the list path. Test HTTP 403 and both pathless and list-level GraphQL permission denials, including UNAUTHORIZED. Test HTTP 401 and GraphQL rejected keys.
2. Connect the read to profile state. Hold one reader call, start a second refresh, and verify a single underlying read and both callers’ completion. Verify a failed refresh preserves the reading and a late response from an earlier profile generation cannot replace the new result.
3. Add the view to the app target and run the full shared scheme on iOS 26.5 and 27.2. Compare the simulator inventory with the authorized Unraid 7.4.1 host by running the exact read above using the test key stored outside the repository, exercise refresh, check wrapping and accessible labels at compact width and larger Dynamic Type, and confirm the signed app’s Info.plist reports 0.5.0 and build 5.

[Consolidated EGM review](reviews/funraid-plugins/consolidated_review_report.md)

### Verification results

- All 42 tests passed on iOS 26.5 and 27.2. Tests covered the shared saved key, filenames, authorization and rejected-key fixtures, overlapping refreshes, and late replies after profile changes.
- The signed Release app verified as 0.5.0, build 5.
- The live simulator list matched all 12 OS manifest names on Unraid 7.4.1. Checked manual refresh and the largest Dynamic Type size.
