# Funraid Storage Detail

- **Author** @jasontfox
- **Status** Approved

## Overview

Open **Storage Detail** from the dashboard’s Storage section to see data-array capacity and the capacity and reported I/O status of attached data and pool devices. [Concepts brief and evidence](funraid-storage-detail/concepts_brief.md)

## The Problem

The dashboard shows array and parity state, and its expandable attached-drive table shows slot codes. It does not show how much space is in the array or on those filesystems.

## Goals

- Show array total, used, and available space from the server’s capacity fields.
- Show returned data and pool device names, filesystem space, slot status, and reported I/O errors.
- Keep the existing saved connection, refresh pattern, and error recovery.

## Non-Goals

SMART and temperature probes, named-pool aggregates, parity history, and storage changes belong to separate slices. Parity drive and check status stay in the dashboard.

## Critical User Journeys

1. Open **Storage Detail** and review **Array capacity**, **Data drives**, and **Pool devices**. Pull down or use **Refresh Storage Detail** to get updated readings.
2. An empty pool list shows **No pool devices reported**. A missing device group or unreported measurement uses **Unavailable** and keeps other readings visible.
3. If refresh fails, view the prior snapshot with its last update time. Use **Connection Settings** for rejected keys or missing Array read access.

## Technical Plan

Use one named query on entry, manual refresh, and profile changes while the screen is open. Avoid requests to the physical disk resolver.

```graphql
query FunraidStorageDetail {
  array {
    capacity { kilobytes { total used free } }
    disks { idx name status fsSize fsUsed fsFree numErrors }
    caches { idx name status fsSize fsUsed fsFree numErrors }
  }
}
```

| Data | Display behavior |
| --- | --- |
| Array capacity | Decode unsigned decimal string values in KB. Show each aggregate only when every returned data drive has the corresponding valid measurement. Require a nonempty list of unique, identifiable data drives. A skipped or duplicate row prevents establishing completeness because the server sums the raw rows. The array total must pass this check before showing used or available space. |
| Drive filesystem capacity | Decode integral JSON numbers in decimal KB. |
| All capacity fields | Convert KB to bytes using checked multiplication by 1,000. Require a positive total before showing any capacity from that grouping. Accept zero for used and available space with a positive total, and reject either reading independently if it exceeds the total. Use localized decimal units. |
| Device identity and name | Key rows by the group and nonnegative array index. Keep the first row per index and order by index. Prefer a nonblank name from the API. Use **Data slot N** or **Pool slot N** if the name is missing. Skip a row without a usable index. |
| Slot status and error count | Display the exact nonblank slot status returned by Unraid and a nonnegative integral I/O error count. Preserve a legitimate zero. Mark absent or invalid values as unavailable. These are reported array fields. |
| Empty and missing lists | Display **No data drives reported** or **No pool devices reported** for clean empty lists. Distinguish a missing list from empty. Use a partial warning when the response omits a group, row or reported field. A list is usable when it is a clean empty array or it contains at least one row with a valid index. Array capacity is usable when its total is valid and positive. If none of the three sections is usable, show the load error. |

Preserve usable groups and readings when a GraphQL error affects a nullable field and the response still includes the array. Errors that make the array null leave no usable groups. In the decoder, apply errors using the response indexes before sorting. HTTP 403 and `FORBIDDEN` or `UNAUTHORIZED` for the whole response or the array group use **Array read permission required**. The resolver authorizes the array operation as a whole. HTTP 401 or GraphQL `UNAUTHENTICATED` uses **Unraid rejected the saved API key**. Both errors offer **Connection Settings**. In Unraid’s **Settings → Management Access → API Keys**, create a replacement key with the current read grants and `ARRAY:READ_ANY`, then save it in Funraid. Keep the existing connectivity and retry behavior.

Use three SwiftUI list sections with the existing dark Catppuccin Mocha palette, compact labeled readings, and wrapping at larger Dynamic Type sizes. Add a disclosure row for each device, with status and I/O error count visible in the expanded detail. Display raw filesystem readings as reported for a device and avoid pool totals. Use the shared detail loader and refresh controls. A failed load keeps the last reading for the current profile. A new connection clears and reloads it. [Architecture](../architecture.md)

## Alternatives Considered

- The physical disk query could add SMART information, but the supported resolver can wake standby drives. Use array telemetry held by Unraid.
- Summing pool devices can double-count mirrored capacity or group unrelated devices. Report the filesystem fields Unraid provides for each pool-device entry and wait for an authoritative pool query for named totals.
- Loading parity history with each Storage Detail refresh would repeatedly fetch the full history file. Give it a separate on-demand screen and evaluate what can be bounded at the client.

## Non-Functional Requirements

Use the saved HTTPS origin and key, with shared timeouts and redirect handling. Allow one load at a time for the current profile. Keep snapshots in memory. Support iOS 26 and Unraid 7.4.0 or later. Avoid collection of serial numbers and device paths. Keep live sample identifiers outside the repository.

## Risks and Limits

- No pool devices appeared on the live host. Use source semantics and fixtures for the pool group and avoid claims about named-pool capacity.
- Both test keys can access array data. Use a fixture for permission denial.
- Aggregate and device numbers can be absent when an array or filesystem is unavailable. A zero total alone does not establish zero available bytes.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/StorageDetailReading.swift` | Create | Define `StorageDetailReading`, aggregate and device capacity in bytes, group-specific rows, optional status and I/O error counts, and permission and unavailable errors. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Add the dedicated query and decode the two capacity formats against GraphQL field paths. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Expose `storageDetail: FeatureLoad<StorageDetailReading>` and reset it in `setProfile`. Accept an optional async read closure in the initializer and default to `client.storageDetail(for:)` using the existing client. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add the Storage Detail dashboard entry. |
| `Funraid/StorageDetailView.swift` | Create | Use the holder directly. Refresh using the current profile from `.task(id: state.generation)`, the toolbar, and pull to refresh. Show disclosures, stale and permission states and the existing Connection Settings form. |
| `FunraidTests/StorageDetailTests.swift` | Create | Verify unit and error mapping, groups, request and authorization. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register source and tests and set 0.7.0, build 7. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Document the released scope and plan an on-demand Parity History slice. |

### Checkpoints

1. Register the model and API fixture tests. Verify the exact named query, shared saved origin/key, and that the dashboard operation remains independent. Require decimal KB conversion, positive total, nonnegative used and free, rejection above total, and overflow handling. A nullable field error leaves other fields usable. An error on the entire array removes all groups. A missing disk contributor suppresses the associated aggregate, and a duplicate or skipped row prevents complete aggregates. Test partial records, same index in different groups, and missing lists versus clean empty lists. Assert permission errors for HTTP 403 and array/pathless GraphQL denials and rejected keys for HTTP 401 and GraphQL UNAUTHENTICATED.
2. Connect the holder and add the view. Use the injected reader to verify that a failed refresh retains the reading and its timestamp, replacing a profile clears it, and a late result cannot replace the new reading. Check permission copy and the Connection Settings action with a fixture. Run the full scheme on iOS 26.5 and 27.2. Check the live array readings and a data drive, clean empty pools, accessible disclosure and label wrapping, and refresh.
3. Verify the signed Release app reports 0.7.0 and build 7 and record live and fixture outcomes. Publish the GitHub source release through the feature and release pull requests. Verify the annotated tag on main and merge main into develop. Confirm both branches have the tested tree.

[Consolidated EGM review](reviews/funraid-storage-detail/consolidated_review_report.md)

### Verification results

- All 53 tests passed on iOS 26.5 and 27.2. The signed app verified as 0.7.0, build 7.
- The live screen matched the Unraid 7.4.1 API’s aggregate total, used, and available values within display precision. Verified a data-drive disclosure with slot status, I/O errors and filesystem size, the live empty pool list, refresh, and the largest Dynamic Type size.
- A simulator fixture showed the missing Array permission guidance and opened the replacement-key form. The API fixtures covered nonempty pool devices, malformed measurements, rejected keys, and stale and late responses.
