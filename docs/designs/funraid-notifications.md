# Funraid Notifications

- **Author** @jasontfox
- **Status** Approved

## Overview

**Notifications** shows a bounded page of unread entries from the saved Unraid server with severity, message, and time. [Concepts brief and live evidence](funraid-notifications/concepts_brief.md)

## The Problem

The dashboard shows current system status. Users have to open the web interface to read Unraid’s notices, warnings, and alerts.

## Goals

- Show the first unread page with up to 20 entries.
- Reuse the saved key, refresh, stale snapshot, and permission recovery.
- Show a validated positive server-reported unread count when available. Use the empty-state message for a clean empty page.

## Non-Goals

Marking read, archiving, deleting, push notifications, clickable links, and loading more pages are later features.

## Critical User Journeys

1. Open **Notifications** from the dashboard. Read the returned entries and their reported severity and time. Pull down or tap **Refresh Notifications**.
2. If the key lacks Notifications read access, choose **Connection Settings**, enter a replacement key, and save it. The list reloads for that saved profile.
3. If the list cannot refresh, keep the previous page visible with its last update time and a recovery action.

## Technical Plan

Use the saved HTTPS origin and key for a named operation on view entry, manual refresh, and profile replacement while the screen is open.

```graphql
query FunraidNotifications {
  notifications {
    overview { unread { total } }
    list(filter: { type: UNREAD, offset: 0, limit: 20 }) {
      id title subject description importance timestamp
    }
  }
}
```

| Data | Display |
| --- | --- |
| Identity and page | Use a nonblank server ID. Skip a duplicate or unusable row. Sort dated rows newest first, then undated rows, with response order for ties. Display at most 20 rows from the returned page. |
| Message | Prefer a nonblank subject, otherwise the event title, for the row heading. Use **Notification** if both are unavailable. Show the nonblank description as body text when it differs from the heading. Treat every string as plain text. |
| Severity and time | Map INFO to **Notice**, WARNING to **Warning**, and ALERT to **Alert**. Use **Unknown** for unavailable severity. Parse ISO 8601 timestamps in the existing shared parser and show time in the device locale. Label an invalid or missing time **Time unavailable**. |
| Unread total | Accept a nonnegative integer at least as large as the displayed unique count. A positive cached total with an empty page is inconsistent. In either mismatch omit the total and keep the list visible. Label a usable positive count as **N unread reported**. |
| Empty and failed | A clean empty page shows **No unread notifications reported**. A missing or error-affected list, or a nonempty list with no usable IDs, shows **Couldn’t load notifications**. When at least one usable row remains, preserve it and show **Some notification details are unavailable**. |

The server pages by file birth time before sorting timestamps, so the client orders only its current page by actual notification time. Apply GraphQL error paths to original response rows before sorting. In the v4.37.11 schema, `notifications`, `overview.unread.total`, and `list` are non-null. Some nested failures can invalidate the whole response. Preserve usable data only when a list is actually returned.

HTTP 401 or GraphQL `UNAUTHENTICATED` reports a rejected key. HTTP 403 or a GraphQL `FORBIDDEN` or `UNAUTHORIZED` with no path or a path under `notifications` reports **Notifications read permission required**. Both offer **Connection Settings**. In Unraid’s **Settings → Management Access → API Keys**, create a new key with `NOTIFICATIONS:READ_ANY` and the read grants needed by the other screens in use. [Connection requirements](../../README.md#run-on-an-iphone) Use shared connection messages and Retry for other errors.

Use a Catppuccin Mocha list with subject, severity and timestamp, and a wrapping description. Warning and alert rows pair the warning color with visible severity text. Avoid inline HTML, clickable links, and truncating message content. Use the shared detail loader (`FeatureLoad`) to preserve last good readings on failure. A profile generation is the identifier that changes when the user replaces or removes the saved connection. That change clears this detail state and reloads the open view for the new connection. [Architecture](../architecture.md)

## Alternatives Considered

- Showing only warnings and alerts would hide ordinary notices. Use the unread filter for the first page across severities.
- Adding archive and infinite scroll would introduce paging and state decisions. One bounded page and a reported total address the initial read.
- Fetching unread notifications on the dashboard would add work and permission feedback to routine dashboard refresh. Use an independent view.

## Non-Functional Requirements

Use the current origin, key, TLS validation, timeout, and redirect policy. Keep the snapshot in memory and load one request at a time for the current profile. Support iOS 26 and Unraid 7.4.0 or later with the v4.37.11 schema. Keep real message text, IDs, and dates out of test fixtures and published logs.

## Risks and Limits

- The server can omit unreadable files without a response error, and can return a synthetic warning for an invalid file. A usable server-generated warning is displayed with the other returned entries. The screen can flag only missing or invalid fields visible in its response. Treat the cached unread total as a reported count independent of the page.
- The query bounds message files to the first 20 and the view caps the returned rows. This limit applies to row count, and the server can still scan file metadata to select the page. Each displayed row keeps its message content.
- Server messages can contain paths or markup. Render them as plain text and keep them out of shared evidence and diagnostics.
- The live host had a real denial and nine valid rows. Use fixtures for empty, malformed, alert, and partial cases. Viewing makes no change to notification records.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/NotificationsReading.swift` | Create | Define `NotificationsReading` with rows, optional integer unread total, partial flag, and fetch time. Each `ServerNotification` has a String ID and heading, optional body and Date, and a severity enum. Use `NotificationsReadError.permissionRequired` or `.unavailable` and reuse `UnraidError.rejectedKey`. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Add exact operation and tolerant path-aware response decoding. Reuse the ISO 8601 parser and shared request. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Expose `notifications: FeatureLoad<NotificationsReading>` with an optional `@Sendable (ServerProfile) async throws -> NotificationsReading` in the initializer, defaulting to the existing client. Reset on the saved profile boundary. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add **Notifications** in the Server section. |
| `Funraid/NotificationsView.swift` | Create | Read the observable holder and call `state.notifications.refresh(for: state.profile)` from `.task(id: state.generation)`, the toolbar, and pull to refresh. Use the shared key form. |
| `FunraidTests/NotificationsTests.swift` | Create | Verify exact request, the data mapping, list failures, authorization, and late response after profile replacement. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register app and test files. Set 0.9.0 and build 9. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Record shipped capabilities and verified source behavior. |

### Checkpoints

1. Add and register the client model and API fixtures.
   - Assert the POST, GraphQL endpoint, saved key, UNREAD filter, offset zero, and limit 20. Assert the dashboard makes its own operation.
   - Map known and unknown severity, valid timestamps and unavailable time. Test subject, event title and default heading. Keep a literal description distinct from the heading. Exclude duplicate and invalid IDs. Match field errors to original indexes before sorting. When an invalid row or a nonempty field failure leaves usable data, assert the partial flag.
   - Accept a plausible count. Omit malformed, negative, undercounted and positive-with-empty totals. Keep a clean empty list. Fail a missing list or a nonempty list without valid IDs. Sort and cap overlarge responses.
   - Verify HTTP 403 and pathless or scoped GraphQL denials. Verify HTTP 401 and an unauthenticated GraphQL response. Rejected-key errors take priority in a mixed GraphQL envelope.
2. Configure the holder and list. Use the suspended-response fixture to assert that a failure retains the reading and timestamp, saved profile replacement clears it, and a late reply cannot replace the new result.
3. Run the full Xcode scheme on iOS 26.5 and 27.2. Compare the live first page, count, and severity. Check accessible wrapping and refresh. Prove the key without Notifications access triggers guidance and that saving the development key shows the page. Verify that viewing preserves unread IDs and count.
4. Verify the signed Release build’s Info.plist has version 0.9.0 and build 9. Publish through the feature and release PRs, tag the tested tree on main, create the GitHub source release, and sync main into develop.

[Consolidated EGM review](reviews/funraid-notifications/consolidated_review_report.md)

### Verification results

- All 63 tests passed on iOS 26.5 and 27.2. The signed app verified as 0.9.0, build 9.
- The live Unraid 7.4.1 key without Notifications access loaded Storage, then showed the scoped permission message. Saving a replacement from that screen opened the live unread page. Compared its heading, severity, and count with the direct read, and checked refresh and larger Dynamic Type.
- Unread IDs and the count of nine were unchanged across the live app check. Fixtures covered empty, partial, malformed and denied results, rejected keys, and late-response handling.
