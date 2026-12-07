# Funraid Network and Services

- **Author** @jasontfox
- **Status** Approved

## Overview

**Network and Services** lists the saved server’s network interfaces and the services the Unraid API reports. [Concepts brief and live evidence](funraid-network-services/concepts_brief.md)

## The Problem

The dashboard verifies the configured connection but leaves interface state and service status in Unraid’s web interface.

## Goals

- Show interface names and their reported operating state.
- Show service names and their reported availability or configuration state.
- Keep useful data visible if one group fails or a key lacks one read grant.

## Non-Goals

Editing addresses, network configuration, routing, WAN tests, native tailnet joins, and service actions belong to later work. This release needs no address or MAC fields.

## Critical User Journeys

1. Open **Network and Services** from the dashboard. Scan the **Interfaces** and **Reported services** lists. Pull down or use **Refresh Network and Services** for a new sample.
2. If one group lacks read access, use its **Connection Settings** action to replace the key. Keep the other group visible when its key grant still works.
3. If refresh fails, keep that section’s last successful reading and label it stale with its last update time. A valid empty list reports that no entries were returned.

## Technical Plan

Use two named operations with the same saved key and origin. Keep the calls independent because the groups require different permissions and both top-level fields are non-null. Under GraphQL error propagation, an unauthorized field can null the whole response when those fields share one request.

```graphql
query FunraidNetworkInterfaces { networkInterfaces { id name operstate } }
query FunraidServices { services { id name online } }
```

| Field | Display behavior |
| --- | --- |
| Identity and names | Keep rows with nonblank IDs and names. Keep the first valid row per ID. Sort by localized display name, with ID as the tie breaker. |
| Interface state | Normalize case and whitespace. Map `up`, `down`, `dormant`, `testing`, `notpresent`, and `lowerlayerdown` to **Up**, **Down**, **Dormant**, **Testing**, **Not present**, and **Lower layer down**. Show **Unknown** for `unknown` or an unavailable or unrecognized state. This is the interface’s state, with no inference about internet access. |
| Service state | Display **Unraid API** for `unraid-api` and **Dynamic Remote Access** for `dynamic-remote-access`. For the latter show **Enabled** or **Disabled** from the reported flag. For other services map a true or false `online` flag to **Online** or **Offline**. A missing Boolean shows **Unknown**. Online and Offline describe the API’s reported flag. |
| Valid lists | A clean empty list reports that no interfaces or services were returned. Keep rows with usable IDs and names and show a partial-data message when an entry or value is unavailable. |
| Failed lists | A missing list or a nonempty list with no usable rows shows its section error and Retry. Apply a row field error to that row if a list survives. |

HTTP 403 and a GraphQL `FORBIDDEN` or `UNAUTHORIZED` on the corresponding list operation or with no path show a permission message for that section. Use `INFO:READ_ANY` for Interfaces and `SERVICES:READ_ANY` for Reported services. HTTP 401 or GraphQL `UNAUTHENTICATED` reports a rejected key. Offer **Connection Settings** for permission and rejected-key errors. In Unraid’s **Settings → Management Access → API Keys**, create a replacement with the missing read grant and the grants already in use. [Connection requirements](../../README.md#run-on-an-iphone)

Start both groups concurrently on entry or a full refresh. A retry applies to its own group. Use the existing `FeatureLoad` for each section. It starts a single request at a time, keeps the last successful reading and labels it stale with its fetch time after an error, and ignores late replies after reset. The profile generation is an identifier the app changes when the user replaces or removes the saved connection. Clearing both holders and changing this identifier makes the open view reload with the current connection. Use native SwiftUI Mocha list sections with labels that wrap and status text accessible at larger text sizes. [Architecture](../architecture.md)

## Alternatives Considered

- One GraphQL request would save a call, but an unauthorized non-null group could remove the other list. Two requests let either section work with its own grant.
- Showing SMB, SSH, or Docker availability would imply those are enumerated by the service resolver. This release includes only the rows supported by the returned list.
- Probing WAN or interface reachability would change the scope from displaying Unraid’s reported data. Use the API readings as given in this release.

## Non-Functional Requirements

Use trusted HTTPS, the existing saved key, per-call timeout and redirect rejection. Keep in-memory snapshots, one request at a time per group, and no background polling. Keep private network details outside Git. Use the tagged v4.37.11 schema for the existing Unraid 7.4.0 minimum and the existing iOS 26 minimum.

## Risks and Limits

- The service query exposes the API service and may include Dynamic Remote Access. Omitted services have no known status.
- A virtual or inactive interface may report Unknown or Down in a healthy configuration. Render the reported state without a host-health warning.
- The live keys could read both operations. Verify denied or unavailable groups and Dynamic Remote Access in fixtures.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/NetworkServicesReading.swift` | Create | Define an inventory snapshot with rows, a partial flag and fetch time. A row stores ID, display name and state. Define group-specific permission and unavailable errors. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Expose internal `featureResponse<Envelope: Decodable>(_: Envelope.Type, for: ServerProfile, query: String, permission: any Error, unavailable: any Error) async throws -> (envelope: Envelope, acceptsData: Bool)`. Decode HTTP 200 and 400, accepting data only for 200. Preserve existing transport errors, classify HTTP 3xx and 401 using shared errors, throw the permission error for 403, and use unavailable for remaining statuses and invalid JSON. Keep request construction and execution private. Move `GraphQLFailure` and `GraphQLPath` to internal nested types of the client. Expose the existing `Tolerant` wrapper and nonblank-string helper to the feature extension. |
| `Funraid/NetworkServicesClient.swift` | Create | Add the two operations with shared list mapping, separate error classification, and exact name/state rules. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Expose `networkInterfaces` and `reportedServices` as `FeatureLoad<NetworkServicesReading>` instances with optional typed test closures and shared-client defaults. Reset both in `setProfile`. Have `refreshNetworkAndServices()` capture the current profile and await both loads concurrently. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add **Network and Services** in the Server section. |
| `Funraid/NetworkServicesView.swift` | Create | Call `refreshNetworkAndServices()` on entry, generation change, toolbar refresh, and pull to refresh. Retry only the current section’s holder using the saved profile. Show section-local errors and the existing replacement form. |
| `FunraidTests/NetworkServicesTests.swift` | Create | Verify operations use the same endpoint and key, permission of one group preserves the other, and response mapping and profile reset. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register Swift sources and set 0.10.0, build 10. |
| [README](../../README.md), [architecture](../architecture.md), and [roadmap](../feature-iteration-plan.md) | Modify | Record read grants, the feature-local API pattern, and shipped evidence. |

### Checkpoints

1. Add the internal response helper and shared decoding types and register the feature client and tests. Assert the same saved POST endpoint and key for both independent selections.
   - Decode and sort each list by display name and ID. Test blank or duplicate ID, missing name, tolerant rows and malformed fields, and an indexed GraphQL field error applied before sorting.
   - Verify all interface state labels, normalization and unknown/malformed values. Verify named services, both values of the Dynamic Remote Access flag, ordinary online/offline, and unknown Boolean.
   - Assert clean empty succeeds, missing or error-affected list fails, and usable partial rows keep their names.
   - Test HTTP 401, 403, redirect, HTTP 400 with GraphQL errors, pathless and scoped denials including an indexed path, and UNAUTHENTICATED. Use the requested section’s permission or unavailable error.
2. Register the view and connect both holders. Verify a full refresh invokes both reads, a per-section retry invokes only its reader, and one denied section keeps the authorized list visible. A failed refresh retains the previous reading and timestamp. Saving or removing a profile clears both sections and a late reply cannot replace a newer result.
3. Run the Funraid scheme on iOS 26.5 and 27.2. Compare both sections live with Unraid 7.4.1, refresh the view and check accessible labels at the largest Dynamic Type size. Verify signed version 0.10.0 and build 10, publish the GitHub source release and sync develop.

[Consolidated EGM review](reviews/funraid-network-services/consolidated_review_report.md)

### Verification results

- All 69 tests passed on both iOS 26.5 and iOS 27.2. The signed iPhone Release build reported version 0.10.0 and build 10.
- On Unraid 7.4.1, the simulator matched GraphQL for five interfaces, three Up and two Unknown, and one reported service, Unraid API Online. Checked refresh and combined VoiceOver labels at the largest Dynamic Type size.
- Both saved test keys could read both lists. Fixtures verified an authorization failure in either section, per-section retry, stale retention, and profile reset. Dynamic Remote Access status used fixture data.
