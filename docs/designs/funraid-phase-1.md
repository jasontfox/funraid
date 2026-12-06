# Funraid phase 1 design

- **Author** @jasontfox
- **Status** Proposed
- **Date** 2026-12-05

---

## Overview

Funraid is a native iPhone app for managing Unraid. Phase 1 gives an administrator a read-only dashboard for one saved server on iOS 26 or later. The dashboard shows the server name and Unraid version, the state of the array, and whether a parity check is running. [Approved concepts brief](../../concepts_brief.md)

## The Problem

An administrator checking Unraid from an iPhone needs to know whether the server is reachable, whether its storage needs attention, and whether a parity check is still running. The dashboard should answer those questions on one screen, at home or away. If Funraid cannot get a current reading, the administrator needs to see that information is unavailable.

## Goals

- Connect to one saved server running Unraid OS 7.4.0 or later using one editable HTTPS URL and a user-supplied Unraid API key.
- Reach the server over the iPhone's existing Tailscale connection on home Wi-Fi and cellular. Support a trusted LAN HTTPS URL for direct local access through the same server profile.
- Display the server name, Unraid version, array state, and whether a parity check is running. Clearly label unavailable status.
- Warn when the array is running in degraded mode and show the affected disk slots and conditions that Unraid reports. If Unraid confirms degradation and omits the slots, show the available missing or disabled disk counts and mark slot details unavailable.
- Use Catppuccin Mocha for the app and pair status colors with readable labels. [Catppuccin palette](https://catppuccin.com/palette/)

## Non-Goals

Docker management is the next release after the read-only dashboard. App-scoped Tailscale access stays a long-term goal. A second saved address and automatic route selection can be reconsidered for a later release.

## Open Questions

- Which read-only API key permissions and field values reliably expose the required dashboard data on Unraid 7.4.0? The real-device test will verify both.
- Verify that parity checks, paused checks, parity syncs, and rebuilds are distinguishable. The API exposes array activity, and its parity state is derived from resync fields. [Unraid parity status source](https://github.com/unraid/api/blob/v4.37.11/api/src/core/modules/array/parity-check-status.ts)

### Live verification on Unraid 7.4.1

- The API returned a started, green array with no missing disks and a disabled count of one. The server's local state confirmed `DISK_OK` for all six assigned drives, with only the unpopulated second parity slot marked `DISK_NP_DSBL`. The GraphQL array lists omit slots with no device. Suppress the disabled count when the array is started and green, the only returned parity slot is healthy Parity 1, all returned data drives are healthy, and the counters report zero missing and one disabled. [Unraid array source](https://github.com/unraid/api/blob/v4.37.12/api/src/core/modules/array/get-array-data.ts)
- During a scheduled parity check, the WebGUI showed 41.7% complete. GraphQL returned `COMPLETED`, `mdResyncPos: "0"`, and a last completion timestamp from the previous week. The server's local `var.ini` confirmed `check P` at position `1654403384` with a measurement interval of `30`. Unraid tracks a state-file watcher issue that can leave both array and parity status stale. [Unraid API issue #2134](https://github.com/unraid/api/issues/2134)
- The live `mdResync` value exceeded GraphQL's signed 32-bit `Int` range. Funraid uses the string-valued position and measurement interval that Unraid uses in its parity calculation. The inactive label is “No check reported” because GraphQL exposes no freshness signal for those readings. [Unraid schema](https://github.com/unraid/api/blob/v4.37.12/api/generated-schema.graphql) · [Unraid parity status source](https://github.com/unraid/api/blob/v4.37.12/api/src/core/modules/array/parity-check-status.ts)
- The administrator confirmed that Funraid displayed **Running** on the physical iPhone during the scheduled parity check.

## Critical User Journeys (CUJs)

### Connect and reopen

- **Given** an iPhone can reach Unraid 7.4.0 over its existing Tailscale connection or at a trusted LAN HTTPS address
- **When** an administrator enters the server URL and a scoped API key and connects
- **Then** Funraid verifies the connection, shows the dashboard, and reuses the saved profile on the next launch

### Check a degraded array

- **Given** Unraid reports a running, degraded array
- **When** the administrator opens or refreshes the dashboard
- **Then** the dashboard shows the degraded warning with the reported slots and conditions. If the slots are absent, it shows any reported missing or disabled counts and marks slot details unavailable.

### Recover from a failed connection

- **Given** a saved server has become unreachable or its credentials are no longer accepted
- **When** Funraid requests an update
- **Then** the dashboard labels the current status unavailable and offers retry or editing the connection as appropriate

## Technical Plan (Architecture)

```text
SwiftUI connection form ── test and save ──> Saved server profile
                                                     │
                                              URL and Keychain key
                                                     │
SwiftUI dashboard <── status and errors ── Unraid client + response mapping
                                                     │
                                         URLSession / HTTPS / GraphQL
                                                     │
                                    iOS routing over Tailscale or LAN
                                                     │
                                                  Unraid
```

### App components

Use one Xcode app target and SwiftUI screens for connection setup and the dashboard. The root view opens setup when there is no saved profile. Otherwise it opens the dashboard with a way to edit the connection. Use named colors in the asset catalog for Mocha and keep warning text and icons legible with larger text and VoiceOver. The app target contains the screens, server client, profile storage, and asset catalog. The detailed plan will identify each file.

### Server profile and transport

The single on-device profile holds the HTTPS URL and the association with its Keychain key. The user enters the address and key. Test the candidate connection before saving a new profile or replacing the current one. Commit the address and credential as one logical replacement so a failed save cannot pair the old key with a new server. Require explicit key entry when the HTTPS origin changes. On profile removal, clear the saved key and dashboard readings.

The connection client uses URLSession and standard iOS certificate validation. Send the Unraid API key in the `x-api-key` header only to the configured HTTPS origin. Refuse redirects to a different origin. Direct LAN connections follow the iOS Local Network permission flow. The iPhone routes a Tailscale URL through its existing connection. [Unraid API authentication](https://docs.unraid.net/API/how-to-use-the-api/) · [Apple local network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

### GraphQL reads and status mapping

Send read-only queries to the server's `/graphql` endpoint. Verify the API contract on an actual 7.4.0 server before treating the tagged schema as a runtime guarantee. The first query should check the following fields. [Tagged GraphQL schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql)

| Dashboard field | Candidate API data |
| --- | --- |
| Server name and Unraid version | `vars.name` and `vars.version` |
| Array state and disk warnings | `array.state`, data and parity disk slots and statuses, and `vars.mdNumMissing` and `vars.mdNumDisabled` for counts. Use `vars.mdColor` to corroborate the single-parity exception. |
| Parity check in progress | `array.parityCheckStatus.status` and `vars.mdResyncAction`, `vars.mdResyncPos`, and `vars.mdResyncDt` |

Map the response to dashboard values outside the SwiftUI views. Read the GraphQL error list even when HTTPS succeeds. Display trustworthy values from partial responses and mark affected fields unavailable. Treat unknown values and omitted disk entries as incomplete evidence. Reserve healthy and idle labels for confirmed states. Verify the narrowest read-only key permissions against the selected queries. [Unraid API key permissions](https://docs.unraid.net/API/programmatic-api-key-management/) · [Unraid array source](https://github.com/unraid/api/blob/v4.37.11/api/src/core/modules/array/get-array-data.ts)

### Refresh and failures

Fetch when the dashboard opens and let the user refresh manually. Bound the request with a timeout, keep one refresh in flight, and ignore responses from a profile that was replaced while fetching. Distinguish an unreachable server, certificate trust error, rejected or underprivileged key, unsupported Unraid version, and unavailable API data. Offer retry for reachability and direct the user to connection settings for a bad address or key. Keep credentials and raw server responses out of diagnostic logs.

After a failed refresh for an unchanged server profile, keep its last successful dashboard reading in memory and display it with a prominent stale label and the last successful refresh time. Show unavailable status when there is no previous reading. Use the current values from a partial success and mark its missing fields unavailable. Clear the in-memory reading when the app relaunches or the saved profile is replaced or removed.

## Alternatives Considered

### Save a separate LAN URL and switch manually

A second URL would let a Tailscale user reach the same server directly on home Wi-Fi while the iPhone is disconnected from Tailscale. It adds another address to set up and a connection choice to make. The author rejected this option to keep phase 1 setup to one editable address.

### Show current readings only

Clearing the dashboard after every failed refresh would keep the screen limited to what Funraid can verify at that moment. It would also hide the last reading during a temporary outage. The author chose to keep the last reading in memory with a stale label and timestamp.

### Set the minimum to iOS 18

An iOS 18 target would reach phones still on that version and require testing the older SwiftUI behavior. The author chose iOS 26 as the minimum.

## Non-Functional Requirements

- Keep the API key and server address on the phone. Use the Keychain item for the saved profile, require trusted HTTPS, and limit credential transmission to the configured origin. Use synthetic or sanitized API responses in tests and documentation.
- Perform refresh work on demand in the foreground. Keep one refresh in flight and use a finite request deadline. Move networking and response decoding off the SwiftUI rendering path.
- Use clear state labels and icons with the Mocha colors. Verify readable controls and headings at large Dynamic Type sizes and with VoiceOver. [Apple accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility)

## Detailed Implementation Plan

### Deployment target

Set the app and test targets to iOS 26. Build with an Xcode version that supports that target. Run the tests on iOS 26 and on a current release if it is newer. [Apple Xcode compatibility](https://developer.apple.com/xcode/system-requirements/)

### Target Files to Create or Modify

Work in the order below. All files are new except `README.md`.

| File | Change and purpose |
| --- | --- |
| `Funraid.xcodeproj/project.pbxproj` | Create an iPhone app target and a unit-test target. Set the approved deployment target on both. Generate Info.plist from the target configuration and include the Local Network usage description for direct LAN connections. Use the configured Xcode signing team for the device build. |
| `Funraid.xcodeproj/xcshareddata/xcschemes/Funraid.xcscheme` | Commit the shared scheme so a local Xcode checkout or a later CI runner can build and run the same tests. |
| `.gitignore` | Keep Xcode per-user files and local build output out of the repository. |
| `Funraid/UnraidClient.swift` | Define the read-only GraphQL request, response types, and error categories. Send the named dashboard query to `/graphql` with the API key header and a 15-second request deadline. Check HTTP status and the GraphQL error list. Keep recognized unaffected fields from partial responses. Check the normalized origin before sending an authenticated request or following a redirect. Link failures to retry, connection settings, certificate setup, or permission guidance. |
| `Funraid/ServerProfileStore.swift` | Validate a root HTTPS URL with a host and optional port and normalize it to its origin. Store the URL and API key together in one app-scoped, device-only Keychain item. Update the item only after a successful connection test against the candidate URL. Preserve the existing item on a failed test or save. Provide load, save, and remove operations for the app state. |
| `Funraid/DashboardReading.swift` | Define the server name, version, array state, disk warnings, parity activity, and fetched time that the dashboard needs. Map unfamiliar or missing values to unavailable. Keep missing and disabled counts separate, show reported slot details, and fall back to the available counts when the array is confirmed degraded. Identify parity activity using the field mapping verified against the Unraid WebGUI. |
| `Funraid/FunraidApp.swift` | Own app state on the main actor and route to the setup screen or dashboard. Load the saved profile once at launch, validate a new profile using the same Unraid client, and keep a single active refresh. Associate each request with the active profile so a delayed response cannot update a replacement profile. Keep a last successful reading and timestamp in memory and clear them on relaunch, replacement, or removal. |
| `Funraid/ConnectionView.swift` | Provide an HTTPS URL field, a secure API key field, and a Connect action with progress and editable errors. Use the same form for initial setup and changes. Require key entry for a changed origin and keep the existing profile usable after a failed edit. |
| `Funraid/DashboardView.swift` | Render the four approved fields, with a text warning for degraded arrays and paused or running parity activity when known. Provide refresh and connection editing. During a failed refresh show the last reading with a stale label and timestamp, or unavailable values if the app has had no successful read. |
| `Funraid/Assets.xcassets/Contents.json` | Set up the shared color asset catalog. |
| `Funraid/Assets.xcassets/MochaBase.colorset/Contents.json` | Use Mocha Base for the screen background. |
| `Funraid/Assets.xcassets/MochaSurface.colorset/Contents.json` | Use Mocha Surface 0 for grouped rows and cards. |
| `Funraid/Assets.xcassets/MochaText.colorset/Contents.json` | Use Mocha Text for readable content. |
| `Funraid/Assets.xcassets/MochaAccent.colorset/Contents.json` | Use Mocha Mauve for interactive accents. |
| `Funraid/Assets.xcassets/MochaWarning.colorset/Contents.json` | Use Mocha Yellow alongside warning labels and icons. |
| `FunraidTests/UnraidClientTests.swift` | Verify request formatting with stubbed networking. Cover same-origin credential handling, a cross-origin redirect, timeout, HTTP and GraphQL failures, partial data, and selected Unraid version handling. |
| `FunraidTests/DashboardReadingTests.swift` | Use synthetic responses to verify started, stopped, degraded with disk slots, degraded with counts, and unavailable states. Cover running and paused parity checks, idle, rebuilds, and unknown operation codes. |
| `FunraidTests/FunraidStateTests.swift` | Use test storage and request results to verify stale labels and timestamps, a failed replacement preserving the old profile, relaunch clearing the reading, and an old request completing after the profile changes. |
| `README.md` | Document local Xcode setup, the minimum iOS and Unraid versions, how to find the Tailscale or trusted LAN HTTPS URL, and the verified permissions for an Unraid API key. Keep the existing release conventions. |

### Verification Plan

1. **Prove the connection first.** On a real iPhone, connect to Unraid 7.4.0 using trusted HTTPS via Tailscale over Wi-Fi and cellular. Then test a trusted LAN URL with Tailscale off, including the iOS Local Network prompt and denied permission.
2. **Verify the API contract.** Start with the candidate read permissions for the array and server variables. Verify the narrowest key that can run the dashboard query and record the outcome in the README. Compare the returned server name, version, array state, disk details and counts, and parity activity with the Unraid WebGUI. Use a test array or sanitized captured responses for unhealthy states. Prefer unavailable status whenever the selected fields cannot establish the operation or affected disk.
3. **Build and run the tests.** Build the shared Funraid scheme in Xcode and run its unit tests on iPhone simulator runtimes covering the approved minimum and a current iOS version. Use a physical iPhone if a matching minimum simulator runtime is unavailable.
4. **Exercise the app.** On an iPhone, save and reopen a profile, refresh the dashboard, interrupt the connection, and recover. Check a revoked key and an untrusted certificate. Verify the stale timestamp and ensure a failed URL or key edit preserves the previous profile. Check warning meaning, contrast, VoiceOver, and large text with Catppuccin Mocha. [Catppuccin palette](https://catppuccin.com/palette/)

*Drafted with EGM*
