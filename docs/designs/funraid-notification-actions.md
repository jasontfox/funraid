# Funraid notification actions

**Author** @jasontfox

**Status** Implemented and verified for Funraid v0.16.0.

## Overview

Users can clear handled Unraid notifications from Unread on their iPhone and restore them from Archive when needed. Each unread row has a leading-edge Archive swipe action. Opening or refreshing the screen only reads the notifications. This is the first release in the [write-capability implementation plan](funraid-write-capabilities-implementation-plan.md).

## Goals and scope

- Extend the existing Notifications screen on iOS 26 or later and Unraid 7.4.0 or later. Use its Catppuccin Mocha colors, native list, and existing saved connection.
- Show the first 20 entries in each of Unread and Archive, with counts reported by Unraid when available. Support one move at a time so the next move uses the previous move’s refreshed sections and counts. Defer pagination, bulk actions, deletion, and notification settings.
- Preserve existing reads under a key with Notifications read access but no write grant. Provide **Connection Settings** for write permission recovery.

## User journeys

### Archive an unread notification

Drag an unread row to the right in a left-to-right layout to reveal **Archive**, then tap it. A full swipe performs Archive directly. SwiftUI’s leading-edge action mirrors to a left swipe in right-to-left layouts. VoiceOver exposes the same action. Keep the row in place until a fresh reading reflects the move. Refresh Unread, Archive, and their counts. If the archive spans more than one page, a moved notice can be outside the first 20. The count reflects the server’s full list.

### Restore an archived notification

In Archive, use **Mark Unread** on the row. Use a trailing swipe button without full-swipe activation for this action, and expose the same action to VoiceOver. Refresh the screen in the same way after restoration. Keep each list’s empty and unavailable states distinct.

### Recover from a failed action

- If Unraid denies the write, keep the row in its original section and show the error near the list. Explain that a replacement key needs `NOTIFICATIONS:UPDATE_ANY` plus its existing permissions, then offer **Connection Settings**.
- If Unraid rejects the saved key, show the rejected-key message with **Connection Settings**. The user can enter a valid key there.
- If the source is stale, say that the notification is no longer in the reported source section and refresh. If the result is unconfirmed, say that the notification may have moved and refresh.
- If readback fails, label the retained reading stale, show its timestamp, disable write actions, and offer Refresh. A new user action against a current row is required to send another mutation.

## Technical plan

Use one named read operation on the existing GraphQL endpoint. Under `notifications`, select `overview { unread { total } archive { total } }` and two aliased `list` selections, `unread` with `type: UNREAD` and `archive` with `type: ARCHIVE`. Each list requests `offset: 0`, `limit: 20`, and the existing display fields. Map GraphQL paths against the alias. Preserve usable rows when individual fields fail, such as falling back to the title when the subject is unavailable. Keep an independent page value for each alias with rows, optional total, and partial detail state. Continue to de-duplicate IDs and sort by timestamp. A missing page is unavailable. A successfully returned empty page is empty. A denial on the `notifications` path or on the whole request blocks both pages. If neither list is readable, report a feature read error. [Existing Notifications design](funraid-notifications.md)

Create one named mutation per action. Pass the API-issued row ID unchanged as a variable using Unraid’s `PrefixedID!` scalar, in the same trusted HTTPS request used for other features. Require the expected mutation result, matching ID, and destination `type` before marking an action acknowledged. `archiveNotification` returns `ARCHIVE`, and `unreadNotification` returns `UNREAD`. Treat an explicit stale-row error as a prompt to refresh. Treat invalid or missing success data and an interrupted connection as an unconfirmed write. Keep raw GraphQL errors out of user messages and logs. [API probe evidence](funraid-write-capabilities-discovery.md#live-evidence)

Put the in-flight action, source row, and action error in `FunraidState`, separate from the read error. Reject duplicate actions while a move or its readback is pending. Capture the active profile and generation before dispatch. On profile replacement, clear pending UI state, cancel the local task where owned, and ignore late completions for the previous connection. A local cancellation cannot establish whether Unraid applied the write.

Add an explicit post-action refresh option to `FeatureLoad`. It supersedes a read started before the mutation result, preserves the last good snapshot during replacement, and uses the holder’s revision to discard delayed older results. Existing pull-to-refresh and refresh controls still coalesce ordinary reads. Refresh after an acknowledged or unconfirmed write and after a stale source. Denial leaves the current read intact. After readback, a new move requires a readable source page in the latest successful read and the selected ID still present on that page. Retained stale data from a failed read is display-only. [Shared architecture](../architecture.md)

A read with one usable page replaces the snapshot with that fresh page and an unavailable sibling. The unavailable section has no rows, count, or actions. A read with neither page usable fails and retains the entire previous snapshot as stale.

## Alternatives considered

- Visible buttons on every row would improve discoverability and take space away from the notification text. Native swipes keep the list compact and provide the requested gesture. VoiceOver exposes the actions by name.
- Updating the rows and counts from the acknowledgment alone would skip a network request. A move can change the first page of both sections, and the mutation supplies only the moved row. Refresh both sections and their totals together.
- Allowing moves on different rows in parallel would speed up bulk triage and require reconciling overlapping reads of the same lists and totals. This release handles occasional moves one at a time. Bounded pages also avoid adding pagination state to the first write feature.

## Risks and mitigations

- A denied write can occur while both lists remain readable. Keep read and write errors independent. Send the saved key only to the trusted HTTPS endpoint and redact request variables and raw server responses from diagnostics.
- A transport failure can leave the write outcome unknown. Refresh before allowing another move, and require a fresh gesture for any subsequent mutation. Profile changes clear the local action and prevent late results from affecting the replacement connection.
- The first page may exclude a moved entry when either section exceeds 20 rows. Use validated server totals and avoid inferring a failed write from the absence of a row beyond that page.

## Verification evidence

- The live viewer query using both aliases returned HTTP 200 with no GraphQL errors on Unraid 7.4.1. Unread returned zero rows and zero total. Archive returned 16 rows and 16 total. Existing live probes got `FORBIDDEN` for both viewer mutations and a missing-notification error on the same invented ID with the admin key.
- The simulator screen also loaded the live Unraid 7.4.1 server with the viewer key. It showed Unread (0) and Archive (16), matching a separate read of both server totals.
- The full Xcode scheme passed 111 tests on iOS 26.5 and 111 on iOS 27.2. Fixtures covered request encoding, response and error handling, duplicate gestures, stale results, profile replacement, and partial or interrupted readback.
- On an iOS 26.5 iPhone 17 Pro Max simulator, a short right swipe exposed Archive, a full right swipe archived directly, and a full left swipe on an archived notice required a separate tap on Mark Unread. Both totals followed the moved fixture notice. A denied action retained the unread notice and opened the replacement-key form through Connection Settings. The notice body wrapped at the largest accessibility text size.
- The simulator exposed one named accessibility action per eligible row. The UIKit accessibility handlers successfully archived and restored the fixture notice. VoiceOver navigation on a physical iPhone remains unverified.
- The live Unraid 7.4.1 release check used the notification ID from the unread list and a temporary role-free key with Notifications read and update access and the connection’s Array and Vars read access. Archive and Mark Unread each returned HTTP 200 with the same list ID and expected destination. Readback moved the notice between Unread (1) / Archive (16) and Unread (0) / Archive (17), then back. The viewer key returned `FORBIDDEN` for both actions and left the lists and totals in place. Deleting the disposable notice restored Unread (0) / Archive (16). The temporary key was revoked.
- Scoped key provisioning was tested live on 7.4.1. The 7.4.0 API contract was checked against its tagged schema and resolver. Permission-only key creation on 7.4.0 remains unverified, and 7.4.1 fixed saving keys that specify permissions without a role. [API version evidence](funraid-write-capabilities-discovery.md#live-evidence) · [Unraid 7.4.1 release notes](https://docs.unraid.net/unraid-os/release-notes/7.4.1/#unraid-api)

## Detailed Implementation Plan

1. **Request, decode, and display.** In `Funraid/UnraidClient.swift`, extend request encoding for typed variables and preserve the existing query-only body for reads. Decode each list alias independently and add both named mutations. Map HTTP 401 and GraphQL `UNAUTHENTICATED` to the shared rejected-key error before checking permission errors. A denial at request or mutation scope maps to the feature’s write permission error. In `Funraid/NotificationsReading.swift`, model each page separately from row presentation. In `Funraid/NotificationsView.swift`, show both sections with their counts and availability. Preserve row wrapping at larger Dynamic Type sizes. Build and run the notification client and existing request tests, including read aliases, missing or malformed pages, empty and capped pages, one named mutation per action, ID variable encoding, both acknowledgment mismatches, permission denial, rejected-key precedence, and stale-source errors.
2. **Coordinate writes and fresh reads.** In `Funraid/FunraidApp.swift`, inject an `@Sendable (NotificationMove, String, ServerProfile) async throws -> Void` writer beside the reader. Default it to the existing client. A normal return represents a validated acknowledgment. Store pending action and action error in `FunraidState`. Add a superseding refresh option in `Funraid/FeatureLoad.swift`. It starts a new revision immediately, cancels the older task, and discards all older completions. An interrupted current readback records a read error so retained data stays display-only. Build and extend the state tests for duplicate moves, permission denial, uncertain writes, failed readback, either page missing during readback, and older reads or writes completing after supersession or a profile change.
3. **Connect and verify the list actions.** Add native swipe buttons and named accessibility actions to the corresponding rows. Show action errors separately from read errors and reuse the connection sheet. Run the shared scheme on the Mac over direct SSH on the iOS 26.5 and 27.2 simulators where available. Exercise Archive, Mark Unread, a denied swipe, large text, and the accessibility actions. Update `README.md` with the actions and write grant. Record the checks in this design and `docs/feature-iteration-plan.md`. Record the live round trip with a disposable notice and a scoped key before release.

### Action transitions

| Event | State and follow-up |
| --- | --- |
| Eligible row action | Capture the row ID, move, saved profile, and generation. Clear the previous action error. Accept one write and hold the action lock through its refresh. |
| Denial or rejected key | Show the specific recovery message. Keep the reading and finish the action without a readback. |
| Acknowledgment, stale source, or uncertain outcome | Refresh both sections. Surface stale source and uncertain outcome messages beside the list. Finish the action after readback. |
| Readback fails | Show the read error and timestamp. Display retained rows without actions until a fresh read succeeds. |
| New profile | Cancel the owned task, clear action state and readings, and ignore in-flight results from the previous generation. |

### File scope

| Action | Paths |
| --- | --- |
| Modify for implementation | `Funraid/NotificationsReading.swift`, `Funraid/UnraidClient.swift`, `Funraid/FeatureLoad.swift`, `Funraid/FunraidApp.swift`, `Funraid/NotificationsView.swift` |
| Modify for verification | `FunraidTests/NotificationsTests.swift`, `FunraidTests/UnraidClientTests.swift` |
| Modify for documentation | `README.md`, `docs/designs/funraid-notification-actions.md`, `docs/feature-iteration-plan.md` |
| Create for the completed review | `docs/designs/reviews/funraid-notification-actions/zoom_out_report.md`, `docs/designs/reviews/funraid-notification-actions/comprehension_report.md`, `docs/designs/reviews/funraid-notification-actions/critic_report.md`, `docs/designs/reviews/funraid-notification-actions/intermediate_zoom_out_report.md`, `docs/designs/reviews/funraid-notification-actions/implementation_readiness_report.md`, `docs/designs/reviews/funraid-notification-actions/consolidated_review_report.md` |
| Modify at release | `Funraid.xcodeproj/project.pbxproj` for versioning. [GitFlow conventions](../../ARCHITECTURE.md#branches) |
