# Funraid Shares

- **Author** @jasontfox
- **Status** Approved

## Overview

Shares adds a read-only inventory for the saved Unraid server. Open it from the dashboard to find a share and see the available space reported by the server. [Concepts brief and live API evidence](funraid-shares/concepts_brief.md)

## The Problem

Storage shows the array and drive state. A user looking for a particular share or checking its space still has to open Unraid’s web interface separately.

## Goals

- List all named rows returned by the Shares operation in alphabetical order.
- Display available space when the API supplies a usable free-space value. Keep the name visible when its reading is unavailable.
- Reuse the saved connection, permissions recovery, refresh controls, and existing dark Catppuccin Mocha palette.

## Non-Goals

Share creation, file browsing, exports, per-share usage and totals, share-kind labels, and background polling belong to later work.

## Critical User Journeys

1. Open **Shares** from the dashboard. Scan the share names and their **Available space** readings. Pull to refresh or tap **Refresh Shares** to get current readings.
2. If the key cannot read Shares, open **Connection Settings** and save a replacement key with Shares read access and the permissions already in use. The screen refreshes after a successful save.
3. If the server cannot refresh the list, read the previous snapshot and see its last update time. Tap **Retry** after connectivity returns.

## Technical Plan

Send one operation through the existing authenticated client on entry, manual refresh, or successful profile replacement while the screen is open.

```graphql
query FunraidShares { shares { name free } }
```

| Input | Display mapping |
| --- | --- |
| Name | Accept a nonblank string and display the returned name, including its spacing. Skip rows with a missing, blank, or error-affected name. Preserve duplicate names because two distinct rows may use the same name. |
| Available space | Read the reported free space. Accept a positive integral JSON number stored as an `Int64` in decimal KB. Convert to bytes with checked multiplication by 1,000. Format with localized decimal storage units. Show **Unavailable** for zero, negative, fractional, absent, overflowed, or error-affected values, and keep the name visible. |
| Empty inventory | A clean empty array shows **No shares found**. A missing inventory, a list-level error, or a nonempty array with no usable names is a load error. |
| Partial inventory | Show **Some share details are unavailable** if at least one row is shown and a row or reading is unavailable. Interpret GraphQL field paths in the original response order before sorting. |

Keep disk-share rows the API includes in the same list. The response has no explicit share-kind field. Use the exact name and its occurrence among equal names as the display identity. Sort by localized name and retain response order for equal comparisons. The operation excludes the non-null ID because disk entries are assembled without one.

### Permissions and recovery

- An HTTP 403 or a GraphQL `FORBIDDEN` or `UNAUTHORIZED` error for the whole request or `shares` list displays **Shares read permission required**. A denial for a specific row or field keeps usable rows and displays **Some share details require Shares read access**. If that denial prevents every row from being shown, use the full permission error.
- An HTTP 401 or a GraphQL `UNAUTHENTICATED` error displays **Unraid rejected the saved API key**. All permission and authentication messages offer **Connection Settings**.
- Create a replacement under Unraid’s **Settings → Management Access → API Keys**. Grant Shares read access (`SHARE:READ_ANY`) and retain the grants already in use. The dashboard needs Array and Vars, the Docker screen needs Docker, and Server Overview needs INFO. The app does not inspect the saved key’s grants. Use the shared connection, timeout, certificate, and redirect messages, with **Retry** for other failures.

### Layout and refresh

Use a SwiftUI list with the share name above its labeled available-space reading. Stack the label and value at accessibility text sizes. Add a short note above the rows explaining that shares can report free space from the same storage. Expose the complete label and value to accessibility.

A failed refresh keeps the last successful response in memory and shows its fetch time as stale. Each saved connection has an in-memory identifier for its current generation. On replacement or removal, change that identifier, cancel any old Shares load, and clear its result. A late response can update the view only if it still matches the current identifier. [Shared architecture and UI patterns](../architecture.md)

## Alternatives Considered

- **Separate user and disk-share sections.** This would match the WebGUI layout, but the API does not expose the share kind. Inferring it from names could label a user share incorrectly. A combined list preserves the returned rows.
- **Show a zero as measured, or estimate from the other fields.** Showing zero would make the list denser but could imply that a full share or an empty share was measured when the server has no reading. The reported total was zero for all live rows. Use only positive free-space readings. Reserve per-share usage and totals for a verified source. In the live comparison, 11 of 13 used values matched the array aggregate, while the WebGUI derives per-share size separately.
- **Request IDs, then fall back to a smaller query.** IDs would help if the app later tracks a share across requests. The resolver can produce disk rows without an ID, so a query selecting it can fail for the entire list. The smaller selection is already in the tagged minimum schema and worked on the live host. Use it directly to avoid a second request.

## Non-Functional Requirements

Use the existing trusted HTTPS origin, key, timeouts, and redirect policy. Keep one load per profile generation and hold the reading in memory. Ignore cancelled or old-generation responses. Support iOS 26 or later and Unraid 7.4.0 or later. Keep raw payloads, names, addresses, and credentials outside published verification notes.

## Risks and Limits

- Zero can represent real zero space or the parser's missing-value fallback. Display it as unavailable because the response supplies no way to distinguish the cases.
- Free space is an API-reported reading. Several shares may refer to the same storage, and Unraid can apply allocation limits. Do not sum it or claim it is a share quota.
- The live host had no disk-share rows and both test keys successfully read Shares. Use fixtures for a disk-shaped row, a duplicate name, and scope denial. Compare the live app with the probe and record which claims were verified through source inspection.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/SharesReading.swift` | Create | Define the snapshot, row identity, optional available byte count, permission and partial indicators, errors, and fetch time. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Add `shares(for:)` with the shared request. Reuse the tolerant decoder for each record and value so an invalid entry leaves other rows readable and a malformed free-space value leaves its name visible. Treat an invalid list as unavailable. Match errors against paths in the original response and assign duplicate occurrences before sorting. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Store the Shares snapshot, task, and error in `FunraidState`. Add `refreshShares()` and use the Server Overview loading and profile-generation checks. Cancel and clear the load in `setProfile`. Make the Shares fetch closure injectable for state tests. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add the Shares navigation link. |
| `Funraid/SharesView.swift` | Create | Build the Mocha list, loading, refresh, permission, and stale states. Use `.task(id: state.generation)` to call `refreshShares()` on entry and profile change. Use the existing Connection Settings form for recovery. |
| `FunraidTests/SharesTests.swift` | Create | Reuse the request fixture for response tests. Use a held Shares fetch to test stale data and a late response after profile replacement. |
| [ServerOverviewTests.swift](../../FunraidTests/ServerOverviewTests.swift) | Modify | Reuse its held-response fixture for both features. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register each new file with its app or test target. Set v0.4.0 and build 4. |
| [README](../../README.md) | Modify | Describe the Shares screen, shown values, and read permission. |
| [Roadmap](../feature-iteration-plan.md) | Modify | Record the released version and live server version. |

### Build checkpoints and verification

1. Add and register the model and API tests. Run the Shares client tests and verify the operation uses the saved origin and key.
   - A clean empty array maps to an empty reading. An invalid list, list-level GraphQL error, or nonempty list with unusable names maps to a load error.
   - A malformed row, a disk-shaped row, and invalid values preserve the other usable entries. Keep names with zero, negative, fractional, absent, or overflowing values and display the positive capacities.
   - Preserve exact name spacing. Assign distinct identities to identical names and keep them in original order after sorting. Apply field error paths before sorting.
   - HTTP 403 or GraphQL denial of the list returns the full permission error. A denial on an individual name or reading leaves unaffected rows visible with permission guidance. If nothing can be shown because of the denial, return the full permission error. HTTP 401 and GraphQL `UNAUTHENTICATED` report a rejected key.
2. Add state integration. Test that a failed refresh preserves the prior reading, profile change clears that reading, and the old load cannot replace the new profile’s result.
3. Add the view and navigation. Run the shared scheme on iOS 26.5 and 27.2. Compare the list and a capacity sample with the authorized Unraid 7.4.1 probe. Check manual refresh, larger Dynamic Type, and accessibility labels.
4. Bump the version, update the README and roadmap, and verify the signed Release build reports v0.4.0 / build 4. Record live and fixture results before publishing.

[Consolidated EGM review](reviews/funraid-shares/consolidated_review_report.md)

### Verification results

- All 37 tests passed on the iOS 26.5 and 27.2 simulators. The signed Release build verified as version 0.4.0, build 4.
- The app showed all 13 live share names from Unraid 7.4.1. Available space matched the API sample within display precision. The simulator check covered manual refresh and the largest Dynamic Type size.
- Both live test keys could read Shares. Disk-shaped rows, denied access, malformed responses, and the late response after a profile change were verified with fixtures.
