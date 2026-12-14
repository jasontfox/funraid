# Funraid System Log

**Status** Approved

## Overview

Add a bounded read of the server’s current syslog to the dashboard. An operator can see the latest events after an error without reaching for the WebGUI. [Concepts and live evidence](funraid-system-log/concepts_brief.md) · [Shared architecture](../architecture.md)

## Goals and Non-Goals

Show the latest 25 available syslog lines in chronological file order. Keep the content local to the app and use the saved key. Exclude following a live stream, browsing arbitrary files, system health conclusions, copying/exporting logs, and changing server logging. Evaluate boot status independently.

## User Experience

1. Open **System Log** under **Server** to load the latest lines. Show earlier lines first within the excerpt. Use wrapped monospaced text and expose each line to VoiceOver. Explain if a long line was shortened.
2. If Unraid does not list the current system log, show **Unraid did not report the system log**. An empty successful read says **No lines returned from the system log**. If metadata is missing or invalid or the request fails, show Retry. If the log exceeds 8 MiB, explain that Funraid skips large logs because the API scans the whole file.
3. If refresh fails after a successful read, keep the snapshot and show **Stale · Last updated** with the original fetch time. For permission or key rejection, offer **Connection Settings**. Use a replacement key with Logs, Vars, Array and the grants needed by the features the user already uses. See [API permissions by feature](../../ARCHITECTURE.md#api-permissions). [Connection setup](../../README.md#run-on-an-iphone)

## Technical Plan

```graphql
query FunraidSystemLogInventory { logFiles { name size } }
query FunraidSystemLog { logFile(path: "syslog", lines: 25) { content } }
```

Both operations require `LOGS:READ_ANY`. Before each page read, inspect the inventory’s exact `syslog` entry. Accept one matching entry whose size is an integer from zero through 8 MiB. Treat a present list with a valid nonblank name in every row and no exact `syslog` name as unreported. A null or malformed row or a missing, blank, or error-affected name makes the list unavailable because it could represent `syslog`. When the name is known, validate size only on the selected row. Treat a missing or error-affected root list, invalid selected size, or duplicate exact names as unavailable. Use the fixed literal filename in the second request. This avoids using any API-supplied or entered path to read a different file. The resolver counts the lines twice and then scans again to gather the tail. Use 8 MiB as an initial cap, several times the live server’s 0.9 MB file, to avoid scanning a very large log on each visit. Rotation and growth between calls can change the file.

Accept only a typed content string from a successful page. An empty string means no lines were returned. A missing or error-affected string is unavailable. The resolver counts and reads in different passes, so rotation can make published counts or original line numbers disagree with the returned text. The screen does not request those numbers. Split on LF, removing one trailing line delimiter and retaining blank interior lines. Keep at most the last 25 lines if extra arrive. Keep at most 1,024 UTF-8 bytes of input per line and decode a split Unicode sequence with replacement. Replace terminal control characters except tabs with a visible replacement glyph. If an extra line was omitted or a line clipped, show **Log excerpt shortened**. Line identities are positions within the returned excerpt. The UI interprets content as literal text and never makes links out of it.

Use the app’s `FeatureLoad<SystemLogReading>` to track one request per profile, the last successful display snapshot, and the latest error. Its snapshot holds the display text or unreported case and the successful fetch time. Failed refresh keeps that snapshot and its original timestamp. Replacing or removing the profile cancels the load and invalidates late results. The shared HTTPS transport applies its current timeout and rejects redirects. Decode HTTP 200 and 400 for typed GraphQL errors. HTTP 401 or relevant GraphQL UNAUTHENTICATED takes priority over a missing grant. HTTP 403 or pathless or relevant FORBIDDEN or UNAUTHORIZED maps to Logs read permission. Use a shared transport error when the connection fails and a feature error for an invalid inventory/page. For the first request, relevant paths start with `logFiles`; for the page, they start with `logFile`. Treat an error with no path as applying to the entire operation. A typed authorization error at a relevant path wins over partial fields. For other errors, use the path to invalidate a selected list, row, or field when appropriate. Ignore unrelated paths.

## Alternatives Considered

- The API can list many logs. A fixed current log keeps one relevant default and removes questions about rendering compressed archives, changing files, or selecting arbitrary paths.
- Starting a subscription increases work on both devices and introduces buffering and reconnection. Use the normal user-requested refresh.
- A bare line limit bounds displayed content but leaves file scanning unbounded. The separate metadata check skips normally oversized files.

## Non-Functional Requirements

Support iOS 26 and Unraid 7.4.0 using API v4.37.11. Keep metadata and lines in memory, clear them on profile change, and use only the configured HTTPS origin. Mark log text privacy-sensitive using the SwiftUI modifier. Preserve order and wrapping at larger Dynamic Type sizes. Avoid application logging, file persistence, and external processing of user log text.

## Risks and Limits

- The file size check is a point-in-time hint. The upstream resolver may read more if the file grows. The app checks the fetched response byte length before decoding (256 KiB) and has a timeout. This bounds decode and rendering, while the URL session downloads the response.
- An empty inventory can represent a server filesystem error. The UI describes what Unraid reported without inferring what exists on disk.
- Both live keys could read logs. Verify denied access and malformed responses using synthetic fixtures. Do not publish sample log text.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/SystemLogReading.swift` | Create | Define `SystemLogReading: Sendable` with `content: Content` and `fetchedAt: Date`. The enum has `unreported` and `lines([String], shortened: Bool)` cases. Define read permission, oversized and unavailable errors. |
| `Funraid/SystemLogClient.swift` | Create | Implement `UnraidClient.fetchSystemLog(for:)`, both queries, and the mapping in [Technical Plan](#technical-plan). Use tolerant array rows and exact metadata matching. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Add optional `maxResponseBytes: Int? = nil` to `featureResponse`. Apply it to downloaded data before JSON decoding, preserving all HTTP, transport and current callers’ behavior. Pass 256 KiB only for System Log requests. Return unavailable for a document over this limit. Reserve oversized for the metadata size gate. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Add `systemLog: FeatureLoad<SystemLogReading>` with an optional async `systemLogReader` initializer closure and the shared client as the default. Clear it in `setProfile`. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add the System Log link under Server. |
| `Funraid/SystemLogView.swift` | Create | Load on entry and profile generation change. Add pull, toolbar and Retry actions. Use `ConnectionView` for permission and key errors. Leave Retry for other failures and render a stale snapshot below the error with the original timestamp. Use separate nonselectable `Text(verbatim:)` rows with monospaced body-size type, wrapping and one VoiceOver label per line. Use an accessibility label of Blank line for an empty row. |
| `FunraidTests/SystemLogTests.swift` | Create | Use `FixtureProtocol` to verify queries, state and mapping. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register the new app and test source files and update app version and build to 0.12.0 and 12. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Record the read grant, bounded scope and verification evidence. |

### Checkpoints

1. Register the model, client and tests and build the existing test target. Assert two requests to the saved HTTPS endpoint with its key for an eligible exact `syslog` entry, including at 8 MiB. Invalid or missing metadata and duplicate exact names return unavailable after one request. A missing exact name returns the unreported snapshot after one request. A file one byte over returns the oversized error after one request.
2. Verify preserved file order, including Unicode and blank interior lines. Verify clipping to 1,024 UTF-8 bytes with replacement character for a split sequence, keeping the last 25 rows, and the shortened flag for either case. Accept an empty string, and reject missing, malformed or error-affected content. Reject response documents beyond 256 KiB before decode. Confirm Logs permission errors, key-rejection precedence, and unrelated path handling for both operations. Integrate the view and assert a failed refresh retains the snapshot and timestamp. Assert profile reset clears the snapshot and error.
3. Run the shared Xcode scheme on iOS 26.5 and 27.2 via SSH. Compare at least five consecutive visible simulator lines with the live excerpt using an in-memory comparison. Report only the count and result. At the largest Dynamic Type size, check that a wrapped row retains its full accessible label and the view still scrolls. Verify the signed 0.12.0 build 12.
4. Follow the [GitFlow sequence](../../ARCHITECTURE.md#branches). Publish the tested tree as GitHub source release `v0.12.0` and verify the develop sync.

[Consolidated EGM review](reviews/funraid-system-log/consolidated_review_report.md)

### Verification results

- All 83 tests passed on iOS 26.5 and iOS 27.2. The signed iPhone Release build reported version 0.12.0 and build 12.
- On Unraid 7.4.1, the simulator matched all 25 consecutive lines of the live API excerpt in file order. The log still scrolled and exposed full accessible labels at the largest Dynamic Type size. The comparison reported only counts.
- Both test keys allowed Logs reads. Fixtures covered denied access, malformed metadata, the 8 MiB file gate, the response limit, Unicode clipping, and stale refresh.
