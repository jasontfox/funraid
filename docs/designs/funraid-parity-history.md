# Funraid Parity History

- **Author** @jasontfox
- **Status** Approved

## Overview

Add **Parity History** under Storage with recent dated check results for the saved server. Show result, duration, and the error count reported by Unraid. [Concepts brief and live evidence](funraid-parity-history/concepts_brief.md)

## The Problem

The dashboard shows current parity activity. Reviewing a previous check requires switching to Unraid’s web interface.

## Goals

- List at most 20 dated check records in newest-first order.
- Show a reported zero error count and avoid substituting zero for unavailable readings.
- Keep the saved connection, manual refresh, stale recovery, and permission flow.

## Non-Goals

Full-history export, trends, check type, correcting mode, parity actions, and polling are separate work.

## Critical User Journeys

1. Open **Parity History** from Storage. Check a recent result, duration, and error count. Pull down or use **Refresh Parity History** for another reading.
2. If refresh fails, the last successful list stays visible and is labeled stale with its fetch time.
3. If Array read access is missing or the saved key is rejected, use **Connection Settings** to replace the key. Preserve the other read grants on the replacement.

## Technical Plan

Send the following saved-key request only on entry, manual refresh, and profile changes while the screen is open.

```graphql
query FunraidParityHistory { parityHistory { date status duration errors } }
```

| Field | Display |
| --- | --- |
| Date | Parse ISO 8601 with or without fractional seconds and accept timezone offsets. Drop a row without a valid date. Use the parsed instant and a zero-based occurrence counter among rows with that instant, assigned in response order before sorting or taking the first 20. Sort by date descending and keep equal dates in response order. Display the date and time in the device locale. |
| Result | Map COMPLETED, CANCELLED, and FAILED to **Completed**, **Cancelled**, and **Failed**. Map any other or missing value to **Unknown**. A completed record can still report errors. |
| Duration and reported errors | Accept nonnegative integers, including zero. Format duration in localized hours, minutes, and seconds. Format errors as a localized count. Keep the other values when a reading is missing, malformed, negative, or affected by a GraphQL field error. |
| Empty | A clean empty list shows **No check records reported**. A nonempty list with no dated rows shows **No dated check records reported**. |
| Unavailable | A missing or failed list, including an empty list with a history error, shows **Couldn’t load parity history** and **Retry**. |
| Partial | With dated rows visible, show **Some check details are unavailable** when a row was skipped or a displayed value is unknown or missing. |
| Display limit | Keep the newest 20 dated entries after sorting. When there are more dated rows, display both counts, for example **Showing 20 of 34 dated checks**. |

Match GraphQL field errors against the response row before sorting. A denial with no path or at the root `parityHistory` field with `FORBIDDEN` or `UNAUTHORIZED`, or HTTP 403, shows **Array read permission required**. HTTP 401 or GraphQL `UNAUTHENTICATED` shows **Unraid rejected the saved API key**. Classify HTTP 401 and 403 from their status. For HTTP 200 or 400 GraphQL envelopes, a rejected-key error takes priority over a permission error. Both offer **Connection Settings**.

Create a replacement key in **Settings → Management Access → API Keys** with Array read access (`ARRAY:READ_ANY`) and the read permissions needed for the app features the administrator already uses. See [API permissions by feature](../../ARCHITECTURE.md#api-permissions). [Connection requirements](../../README.md#run-on-an-iphone)

Use a Catppuccin Mocha list. Each row has the date and result above the labeled **Duration** and **Reported errors** values. Use warning color for a positive error count or a failed result. Preserve the count and status as visible text. Keep the text accessible at larger Dynamic Type. The shared detail loader retains the last good list after a failure, and it clears when a profile is replaced or removed. [Architecture](../architecture.md)

## Alternatives Considered

- Fetching history with the dashboard would re-read an unpaged file on routine dashboard refresh. A dedicated screen fetches it only when opened or refreshed.
- Keeping the server order may show older entries above newer ones. The live response was out of date order, so the client sorts by timestamp before taking the newest records.
- Downloading directly from the boot device would require additional access. Use the existing guarded API operation and keep raw data outside the repository.

## Non-Functional Requirements

Use existing HTTPS, timeout, redirect handling, and one saved key. Allow one load at a time for the active profile, with no background fetch. Support iOS 26 and Unraid 7.4.0 or later using the exact operation in the tagged v4.37.11 schema.

## Risks and Limits

- The server scans the complete history file on request. Funraid bounds the displayed records, while the query remains unpaged.
- Unraid can return zero for an older record with a missing error column or blank duration. Display the API value and use **Unavailable** when the API returns no valid value. The app cannot distinguish a server-default zero from a recorded zero.
- The history can include read checks. Report the API result and count without guessing the check type.
- Both live test keys had Array access. Test denied access with fixtures.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/ParityHistoryReading.swift` | Create | Define `ParityHistoryReading` with rows, dated count, whether any records were returned, partial flag, and fetch time. A row stores its date and occurrence, result enum, optional integer duration and error count. Define `ParityHistoryError.permissionRequired` and `.unavailable`; reuse `UnraidError.rejectedKey`. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Execute and decode the exact query in a separate payload. Reuse GraphQL paths and tolerant fields. Move the existing Server Overview ISO parser into the client’s shared helpers for both reads. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Add `parityHistory: FeatureLoad<ParityHistoryReading>`, with the typed optional test read closure and the existing client as its default. Reset with the profile. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add the Parity History link within Storage. |
| `Funraid/ParityHistoryView.swift` | Create | Add list, count, empty/partial states, dates, readable results, permission and stale states. Use the holder, profile generation task, toolbar and existing key form. |
| `FunraidTests/ParityHistoryTests.swift` | Create | Use `FixtureProtocol` for replies and the existing `HeldRefresh` actor to return a suspended old-profile result for decoding, authorization, and late-response tests. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register app and test sources. Set 0.8.0, build 8. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Describe the release, where to open it, and the scope and evidence. |

### Checkpoints

1. Add the client, reading and API fixture tests and register their targets. Assert the exact named request, independent dashboard operation and same origin/key.
   - Dates and ordering: timezones, fractions, duplicate instants with distinct IDs, and a cap of 20 displayed rows from more valid dates plus invalid rows.
   - Values: nonnegative counts and durations, an indexed field error before sorting, and an unknown result or missing visible value with a partial flag.
   - Response outcomes: clean empty versus empty with a history error, all dates invalid, missing list, HTTP 401 and 403, scoped and unpathed denials, and a mixed GraphQL reply where rejected key takes priority.
2. Connect the holder and view. Confirm the previously fetched reading survives a failed refresh, saving a replacement clears it, and an old load cannot overwrite fresh data.
3. Run the full Xcode scheme on iOS 26.5 and 27.2. Compare the live newest displayed record and count with the exact API operation. Check that manual refresh returns the current reading and that the labels remain accessible at compact width and the largest Dynamic Type. Verify signed Release as 0.8.0, build 8. Publish the source release on main and sync develop.

[Consolidated EGM review](reviews/funraid-parity-history/consolidated_review_report.md)

### Verification results

- All 58 tests passed on iOS 26.5 and 27.2. The signed app verified as 0.8.0, build 8.
- On Unraid 7.4.1, the live app showed the newest directly probed record and the 20-of-252 dated-check count. Checked refresh, result and reported error labels, and the largest Dynamic Type size.
- Both live keys had Array read access. Fixtures covered denial, corrupt dates and measurements, empty and failed lists, and stale and late responses.
