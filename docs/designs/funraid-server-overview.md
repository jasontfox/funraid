# Funraid Server Overview

- **Author** @jasontfox
- **Status** Approved

## Overview

Server Overview adds a refreshable snapshot of uptime, CPU usage, and memory usage for the server already saved in Funraid. Open it from the Server section of the dashboard. [Concepts brief and live API evidence](funraid-server-overview/concepts_brief.md)

## The Problem

The dashboard identifies the server and reports Storage and Docker state. It omits the uptime, CPU usage, and memory usage shown in the Unraid WebGUI.

## Goals

- Show the saved server's name and Unraid version with three labeled readings for uptime, total CPU usage, and memory usage.
- Preserve Storage and Docker when the overview fails. Use the same saved address and key, and guide the administrator to replace a key that lacks server information access.
- Support iOS 26 and Unraid 7.4.0 and later. The live verification covered 7.4.1 and API 4.37.12. The minimum compatibility assessment uses the tagged upstream schema and resolvers.

## Non-Goals

- Charts, history, automated polling, hardware inventory, multiple saved servers, and server controls belong to later releases.

## Critical User Journeys

1. Open **Server Overview** from the dashboard and see identity, uptime, CPU usage, and memory usage. Pull to refresh or use **Refresh Server Overview** for a new snapshot.
2. When the key cannot read server information, tap **Connection Settings** and save a replacement with the existing permissions plus `INFO:READ_ANY`. The overview reloads after a successful save. Storage and Docker can still use the previous key until the replacement is saved.

## Technical Plan

Reuse the dashboard reading for name and version, `UnraidClient` for the authenticated POST, `FunraidState` for the saved profile and load state, and `ConnectionView` for key replacement. Use compact labeled values in a SwiftUI list with Catppuccin Mocha colors. Let names and values wrap at larger text sizes. [Shared architecture and UI patterns](../architecture.md)

Send this operation on entry, manual refresh, or a saved profile change while the screen is open.

```graphql
query FunraidServerOverview {
  info { time os { uptime } }
  metrics { cpu { percentTotal } memory { total percentTotal } }
}
```

| Reading | Mapping |
| --- | --- |
| Uptime | Decode `info.time` and `info.os.uptime` as ISO 8601 timestamps with or without fractional seconds. Subtract boot time from server time. Show a nonnegative duration rounded down to minutes and display **Less than 1 min** for durations under one minute. |
| CPU usage | Accept a finite value from 0 through 100 in `metrics.cpu.percentTotal`. Format it as a localized percentage with at most one fractional digit. |
| Memory usage | Require a positive JSON integer byte count in `metrics.memory.total` and a finite percentage from 0 through 100 in `metrics.memory.percentTotal`. Display it using the CPU percentage format. |

Use **Unavailable** for an absent, invalid, or error-affected reading. Use the GraphQL error path to preserve values outside the affected field. If any reading is usable, retain it and show **Some readings are unavailable** when another value is missing. When the response contains no usable values, show the load error and offer **Retry**.

For HTTP 403 or an overview GraphQL `FORBIDDEN` or `UNAUTHORIZED` error, show **Server information permission required** and a **Connection Settings** action. Keep any usable values from that response. For HTTP 401 or a GraphQL `UNAUTHENTICATED` error, show that Unraid rejected the saved API key and offer the same settings action. Use the shared connectivity, timeout, certificate, and redirect messages. On a failed refresh, keep the last successful snapshot for that profile and show its fetch time as stale.

The settings action presents the existing edit form. Tell the user to create an Unraid key in **Settings → Management Access → API Keys** with server information read access and their existing read access, including Array and Vars and Docker if they use it. After successful save, clear the old snapshot and reload with the replacement profile. A failed save leaves the current profile in use.

## Alternatives Considered

Adding metrics directly to the dashboard would save one tap but would read them on every dashboard load and tie Storage to an extra permission. Individual requests for each reading would allow snapshots to succeed independently but add network work. Use one overview request because the live operation returned all three readings and GraphQL can report the nullable metrics fields independently.

## Non-Functional Requirements

Use the saved origin and the shared HTTPS timeout and credential handling. Allow one load at a time per profile generation. Keep snapshots in memory. Ignore a response from a cancelled task or an earlier profile generation, and clear overview state when the profile is saved or removed. Fetch snapshots on the specified triggers. Keep credentials, addresses, and raw responses outside the repository and logs.

## Risks and Limits

- CPU and memory values can differ from the WebGUI when samples are taken at different times. Show the snapshot fetch time and provide manual refresh.
- The overview adds an INFO read permission for users with narrower keys. Keep this operation separate from Storage and Docker. Use the documented key replacement flow and verify a scope denial with a fixture.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/ServerOverviewReading.swift` | Create | Store optional uptime seconds, CPU and memory percentages, whether this response includes a permission denial, and fetch time. Define errors for missing INFO access and an unusable overview. |
| [`Funraid/UnraidClient.swift`](../../Funraid/UnraidClient.swift) | Modify | Add `serverOverview(for:)` using the existing request builder and executor. Decode the overview payload independently from Storage and Docker and reuse their GraphQL error path representation. Decode each scalar independently, treating a missing value or wrong JSON type as unavailable while retaining sibling fields. |
| [`Funraid/FunraidApp.swift`](../../Funraid/FunraidApp.swift) | Modify | Add an overview reading, loading task, and error to `FunraidState`. Start or reuse one overview load and update state only when its captured generation matches and the task has not been cancelled. Cancel and clear it on profile change. Provide an internal initializer that can inject the overview read for state tests. Allow tests to call the existing `setProfile(_:reading:)` method to exercise the successful-save boundary without writing to Keychain. |
| [`Funraid/DashboardView.swift`](../../Funraid/DashboardView.swift) | Modify | Add a **Server Overview** navigation link under name and version in the Server section. Pass the shared state. |
| `Funraid/ServerOverviewView.swift` | Create | Build a Mocha list with **Server** and **System** sections, labeled values that wrap, load and refresh feedback, and an inline error or partial warning as specified. Use the existing Connection Settings sheet for recovery. |
| `FunraidTests/ServerOverviewTests.swift` | Create | Cover the verification cases below, holding and releasing responses for the profile-change test. Reuse the shared `FixtureProtocol` with the configurable URL session for request tests. |
| [`FunraidTests/DockerClientTests.swift`](../../FunraidTests/DockerClientTests.swift) | Modify | Make the existing `FixtureProtocol` accessible within the test target for reuse by the overview API tests. |
| [`Funraid.xcodeproj/project.pbxproj`](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register the new app and test files. Set the marketing version to 0.3.0 and the build number to 3. |
| [`README.md`](../../README.md) | Modify | Describe the Server Overview screen and server information read permission. |

### Checkpoints and verification

1. Register the reading and tests in Xcode. Implement the API operation and run the existing Storage and Docker suites plus overview tests.
2. Register the view and add navigation, refresh, state invalidation, and the connection form. Build and run the shared scheme on iOS 26.5 and 27.2.
3. Use an iPhone or simulator to compare the live readings with the API probe. Check compact widths, larger Dynamic Type, and that pull to refresh or the refresh button obtains a new snapshot. Use request fixtures for INFO denial. For the state regression test, hold a refresh for the old profile in an injected reader that can still return after cancellation. Replace the profile, confirm the old snapshot clears, start the new load, and release the old result. Check that the new result uses the replacement profile and survives the late reply.

| Case | Expected result |
| --- | --- |
| Valid boot and server strings with finite CPU and memory values | Compute uptime from the two server timestamps. Display CPU and memory as percentages, including a valid zero for a host with a positive memory total. |
| Timezone offsets, fractional seconds, future boot time, or invalid timestamp | Decode a valid ISO 8601 pair and reject negative or invalid durations. Keep other values. |
| Memory total is zero, missing, or an unparsable integer | Memory shows **Unavailable**. Retain uptime and CPU. |
| An uptime timestamp, CPU percentage, or memory scalar has the wrong JSON type | Decode valid sibling readings and show **Unavailable** for the affected reading. |
| GraphQL field error or null metrics group | Affected values show **Unavailable** and a partial warning appears with usable readings. All readings absent produces a load error. |
| HTTP 403 or GraphQL denial at `info` or `metrics` | Show INFO permission guidance. Keep other features working with the saved key. |
| HTTP 401 or `UNAUTHENTICATED` | Show the rejected-key message and **Connection Settings**. |
| Refresh fails after a successful load | Mark the snapshot stale and show its fetch time. A profile replacement clears it and initiates a new load. The old response cannot update the new profile. |

### Verification results

- All 33 tests passed on iOS 26.5 and 27.2. The fixtures covered partial and malformed readings, INFO denial, rejected keys, and a late result from a replaced profile. Both saved live keys could read the overview.
- The iOS 27.2 simulator showed uptime and both usage readings from Unraid 7.4.1. The displayed uptime agreed with a direct API probe to the displayed minute. Manual refresh updated the sample and its timestamp. Labeled values stacked and wrapped at the largest Dynamic Type size, with combined label and value in the accessibility tree.
- The signed iOS Release build verified as version 0.3.0, build 3.
