# Funraid Power

**Status** Approved

## Overview

When an Unraid server is running on battery, its operator needs to know how long it may keep running. Add a read-only Power screen to show the UPS status, charge and estimated runtime reported by the saved server. Reuse the app’s HTTPS connection, permissions recovery and manual refresh. [Concepts and live probe](funraid-power/concepts_brief.md) · [Shared architecture](../architecture.md)

## Goals and Non-Goals

Show named UPS devices reported by the API and explain missing telemetry and possible server defaults. This release excludes control, configuration, power consumption, NUT-only device support and background monitoring.

## User Experience

1. Open **Power** in the Server section. See each reported UPS name, status, charge and runtime. Expose complete labels to VoiceOver and allow them to stack at large text sizes.
2. A valid empty result says **No UPS devices reported**. A failed or placeholder-only response reports **UPS readings are unavailable** and offers Retry. If refresh fails after a successful read, keep that last snapshot below the error with **Stale · Last updated** and its original fetch time.
3. A key without Configuration read access offers **Connection Settings**. Create a replacement key under Unraid **Settings → Management Access → API Keys** with Configuration (`CONFIG:READ_ANY`), Vars and Array read access, plus any other feature read grants already in use. Enter it in Funraid’s **New API key** field and tap **Save connection**. Keep the previous profile if verification fails. [Connection setup](../../README.md#run-on-an-iphone)

## Technical Plan

```graphql
query FunraidPower {
  upsDevices { id name status battery { chargeLevel estimatedRuntime } }
}
```

The operation requires `CONFIG:READ_ANY`. Separately probed `upsConfiguration.service` was null even with a reported device. Use the device result alone. In the v4.37.11 source, the separate `upsDevices` resolver calls `apcaccess`. It returns an error when the command provides no output. The UI cannot infer whether a UPS is physically attached from that failure.

| API field | Mapping |
| --- | --- |
| Device | Keep rows with a nonblank ID and name, retain the first valid row for a duplicate ID, sort by name then ID. Ignore the exact fallback pair `ups1` and `My UPS`, and report partial data when other rows survive. If nothing survives in a nonempty list, report unavailable. |
| Status | Trim and split on whitespace. Handle the exact mixed-case default `Online` before uppercasing the other input. Recognize the complete normalized phrase `SHUTTING DOWN` before mapping individual flags. Drop unknown tokens from mixed states. If there are no recognized tokens, use Unknown and mark the reading partial. Map returned APC flags `ONLINE`, `ONBATT`, `LOWBATT`, `REPLACEBATT`, `OVERLOAD`, `OFFLINE`, and `COMMLOST` to human-readable text. Preserve recognized flags in server order, separated by a middle dot, with no duplicates. Also recognize `NOBATT`, `SLAVEDOWN`, and the complete phrase `SHUTTING DOWN` as No battery, UPS source unavailable, and Shutting down. Map `CAL`, `TRIM`, `BOOST` and `SLAVE` to Calibrating, Reducing input voltage, Boosting input voltage and Network UPS client. If the response includes only unrecognized flags, show Unknown. Suppress battery values for `COMMLOST`, `OFFLINE`, `NOBATT` and `SLAVEDOWN`. [apcaccess status contract](https://sources.debian.org/src/apcupsd/3.14.14-5/doc/apcaccess.8/) |
| Charge | Accept integers 0 through 100. Keep zero. Annotate 100% with “May be a server default.” |
| Runtime | A nonnegative integer counts seconds. Use localized compact duration with hours, minutes and seconds as needed. Keep zero. Annotate exactly 3,600 seconds with “May be a server default.” |
| Authorization | HTTP 403 or FORBIDDEN or UNAUTHORIZED without a path or at `upsDevices` and its descendants indicates a missing grant. Classify HTTP 401 or pathless/operation UNAUTHENTICATED as key rejection. Key rejection takes precedence over missing access. Unrelated error paths do not mask data. |
| Partial data | Show **Some details are unavailable** if malformed or error-affected entries are skipped or values on a usable row are missing. Affected names or IDs drop the row. Keep other rows, with Unknown for an affected status and Unavailable for affected battery values. A list-level failure makes the entire read unavailable. An explicit empty list is useful if no error affected it. |

Use `FeatureLoad<PowerReading>` to coalesce concurrent requests and retain only the last successful display snapshot. When a profile is replaced or removed, `setProfile` clears the snapshot, cancels the prior request and advances the profile generation; a late result cannot update the new profile. The view reloads when the generation changes. Decode in `UnraidClient.featureResponse` using the shared HTTPS transport and its saved key. Keep snapshots in memory and discard raw responses after decoding. Show unavailable units or fields individually and label readings as reported by Unraid.

## Alternatives Considered

- The configuration service flag would add another call and was null on the test host. The one device query answers the inventory question.
- Hiding possible default values would lose legitimate full-charge and one-hour readings. Show the reported value with a qualification for the exact fallback numbers.
- Placing all readings on the dashboard would load them during every dashboard visit. A detail link keeps the dashboard quick and makes room for the explanation.

## Non-Functional Requirements

Support iOS 26 and Unraid 7.4.0 using tagged API v4.37.11. Reuse request timeout and redirect rejection, and keep private UPS data out of Git. No new dependency.

## Risks and Limits

- The API can emit fallback values indistinguishable from full charge and a one-hour runtime. Qualify those exact values. The app cannot derive the presence of a real battery reading from either value.
- Other hardware may use NUT and yield no supported telemetry. Show unavailable and verify no-device responses with fixtures.
- Avoid broader exposure of UPS settings by selecting only identity, status and the two measurements. Keep one in-flight load and no polling. The tagged resolver reports at most one device and the display remains a normal native list.
- The live host verifies a reported device. Empty and denied reads use fixtures.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/PowerReading.swift` | Create | Define `PowerReading` with an array of `PowerDevice`, an `isPartial: Bool` and `fetchedAt: Date`. Each device has String ID and name, an array of `PowerStatus` cases, and optional Int charge and runtime. An empty status array displays Unknown. Define permission and unavailable errors. |
| `Funraid/PowerClient.swift` | Create | Add `UnraidClient.fetchPower(for:)` with the saved profile, shared `featureResponse`, optional GraphQL data/errors and tolerant list, row and scalar decoding and the [field mapping and error rules](#technical-plan). |
| `Funraid/FunraidApp.swift` | Modify | Add `power: FeatureLoad<PowerReading>` with an injected reader. Reset it in `setProfile`. |
| `Funraid/DashboardView.swift` | Modify | Add Power under Server. |
| `Funraid/PowerView.swift` | Create | Call `power.refresh(for: state.profile)` on entry or profile generation change, pull to refresh, toolbar refresh and Retry. Use the existing connection settings sheet. Display snapshot, empty and error states with Mocha colors. |
| `FunraidTests/PowerTests.swift` | Create | Cover endpoint and key, exact fallback values and genuine zeroes, unavailable telemetry, empty and partial lists, denial, stale refresh and profile reset. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Add app and fixture source build entries to their existing targets. Update the existing marketing version and build settings to 0.11.0 and 11. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Describe the Power screen, its grant and verified coverage. |

### Checkpoints

1. Register and build the operation and response model. Assert the saved HTTPS endpoint, key and exact selection. Assert missing and placeholder-only lists fail, a clean empty list succeeds, invalid numeric fields preserve siblings and an indexed field error suppresses only the affected value. Verify placeholder detection uses both ID and name. Check stable order, duplicate IDs, documented status flags, whitespace, two flags, unknown-only input and all four battery-suppression flags. Confirm only 100% and 3,600 seconds receive the fallback note and a real zero stays visible.
2. Build the dashboard link and read screen. Test CONFIG:READ_ANY denial from HTTP and GraphQL, unrelated GraphQL errors, and key rejection taking precedence over denial. Confirm a refresh failure after success preserves the snapshot and fetch time, shared loading coalesces requests, and profile reset invalidates a late response.
3. Run the shared Funraid Xcode scheme on iOS 26.5 and 27.2 via SSH. Compare the simulator name, status, charge and runtime against GraphQL on Unraid 7.4.1. Check large text and accessibility labels. Verify signed 0.11.0 build 11.
4. Follow the [GitFlow sequence](../../ARCHITECTURE.md#branches), publish the tested tree as GitHub source release `v0.11.0`, and verify the develop sync.

[Consolidated EGM review](reviews/funraid-power/consolidated_review_report.md)

### Verification results

- All 76 tests passed on iOS 26.5 and iOS 27.2. The signed iPhone Release build reported version 0.11.0 and build 11.
- On Unraid 7.4.1, the simulator matched the live UPS name, Online status, and the captured 100% charge and 48-minute, 54-second runtime. The charge explained the possible fallback. A refresh returned a new runtime and the largest Dynamic Type size retained the full accessible labels.
- The live keys both had Configuration read access. Fixture tests covered missing and placeholder devices, lost communication, permissions, partial battery data, and the stale snapshot. No UPS settings changed.
