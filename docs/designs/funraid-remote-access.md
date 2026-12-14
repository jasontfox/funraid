# Funraid Remote Access

**Status** Approved

## Overview

A server operator who connects through Tailscale or the LAN may need to check whether Unraid Connect also has WebGUI remote access configured. Add a read-only **Remote Access** screen under **Server** that reports the saved server’s Connect configuration when its API includes the optional plugin query. The current test server verifies the unavailable state. [Concepts and live evidence](funraid-remote-access/concepts_brief.md) · [Architecture](../architecture.md)

## Goals and Non-Goals

Report the mode and configured forwarding method for Unraid Connect WebGUI remote access. Exclude account-wide inventory, probing WAN reachability, active on-demand sessions, showing forwarding ports or URLs, changing anything on the server or router, and changing Funraid’s connection path or Tailscale integration.

## User Experience

1. Open **Remote Access** under **Server**. The **Unraid Connect** section shows **Configured mode** and **Forwarding method** when applicable, with a footer **These settings describe WebGUI access. Reachability requires a separate check.**
2. A server whose GraphQL schema omits the query shows **This server does not expose Unraid Connect remote access settings.** Keep pull to refresh and the toolbar refresh button available. Unreadable data reports **Remote access settings are unavailable** and offers Retry. An unknown mode stays Unknown and hides the forwarding field.
3. Key errors offer **Connection Settings**. To resolve a feature denial, create a replacement with the Connect grant and current read grants, including Vars and Array for connection verification. Failed refresh retains the last successful reading and its fetch time. If the schema confirms `remoteAccess` is absent, replace a prior reading with the current unavailable-schema message. [Key setup](../../README.md#run-on-an-iphone)

## Technical Plan

```graphql
query FunraidRemoteAccess { remoteAccess { accessType forwardType } }
```

Use the existing saved HTTPS endpoint and key. The tagged v4.37.11 Connect resolver requires `CONNECT:READ_ANY`. It computes `accessType` from local configuration and returns a forwarding type even when disabled. Map `DISABLED` to Disabled, `ALWAYS` to Always enabled, and declared `DYNAMIC` to On demand. The tagged resolver produces the first two. On demand is a compatibility mapping for an API that returns the declared enum. The v4.37.11 and v4.37.12 settings resolvers return only Always or Disabled. For either enabled mode show `UPNP` as UPnP and `STATIC` as Manual. A missing, malformed or unrecognized forwarding value for those modes shows Unavailable. Disabled and Unknown modes hide forwarding. An unrecognized or malformed mode in a present object shows Unknown. Root or object failures remain unavailable.

Use the shared `featureResponse` to send the saved key to its HTTPS origin, handle transport and status, and decode HTTP 200 and 400 GraphQL envelopes. For the view, `FeatureLoad<RemoteAccessReading>` coalesces reads and preserves a stale display snapshot when refresh fails. When a saved profile is replaced or removed, `setProfile` resets the holder, cancels its task, and prevents a late result from the old profile. [UnraidClient](../../Funraid/UnraidClient.swift) · [FeatureLoad](../../Funraid/FeatureLoad.swift) · [FunraidState](../../Funraid/FunraidApp.swift)

A successful snapshot contains settings or a confirmed unsupported schema. Decode the mode and forwarding fields independently so a wrong JSON type affects only its field. GraphQL errors have a path array that identifies a response location. For this operation, a pathless error or an error rooted at `remoteAccess` applies to this read. An error at `remoteAccess.forwardType` can suppress only forwarding, and a path starting with another root is unrelated.

HTTP 401 or a relevant GraphQL UNAUTHENTICATED indicate key rejection before missing access. HTTP 403 or a relevant GraphQL FORBIDDEN or UNAUTHORIZED reports Connect read permission. Classify the schema as unsupported only if no settings object is returned and the error is pathless, its code is GRAPHQL_VALIDATION_FAILED, and its message begins with `Cannot query field "remoteAccess" on type "Query"`. Never display the raw error. Other validation errors and HTTP 400 without a typed cause are unavailable. A schema error carrying any response path cannot create a schema-unsupported state. HTTP 200 with a field error keeps unaffected selected fields.

## Alternatives Considered

- A screen for `servers` would duplicate the saved server and always report Online in the current tagged resolver. The tagged resolver supplies neither the account’s inventory nor a reachability reading.
- Adding `connect.dynamicRemoteAccess` or cloud status would combine different meanings. The first release shows only the reported WebGUI configuration.
- Using network or port probes to confirm access would contact an endpoint outside the saved profile and would answer a different question. This release keeps to the GraphQL read.

## Non-Functional Requirements

Use iOS 26 and Unraid 7.4.0 minimums with tagged v4.37.11 schema evidence. Connect plugin schema is optional. Use the app’s HTTPS trust, timeout, redirect rejection and key validation. No direct calls to Connect, router, account services or public URLs. No background refresh, additional dependencies or persistent cached state.

## Risks and Limits

Configured mode and forwarding method cannot establish internet reachability or whether a port is actually forwarded. Display the settings together with the WebGUI scope. The test server runs a schema without the Connect roots, so installed-plugin success and permission denial will use synthetic fixtures. Account inventory requires a verified authenticated API source that lists servers from the Connect account. Keep credentials on the saved HTTPS origin, reject authenticated redirects, request only the two reported settings, and avoid showing raw API errors. The installed-plugin usefulness and grant flow remain fixture-verified until tested on an installation that exposes the query.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/RemoteAccessReading.swift` | Create | Define `RemoteAccessReading: Sendable` with `fetchedAt: Date` and `content: Content`. Its content cases are `unsupported` and `settings(mode: RemoteAccessMode, forwarding: RemoteForwardingMethod?)`. Add Connect permission and unavailable errors. |
| `Funraid/RemoteAccessClient.swift` | Create | Add `readRemoteAccess(for:)` using shared transport and the exact [query and response rules](#technical-plan). Keep authorization ahead of schema compatibility detection. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Add `remoteAccess: FeatureLoad<RemoteAccessReading>` with optional injected reader and client default. Reset it in `setProfile`. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add a Remote Access row under Server. |
| `Funraid/RemoteAccessView.swift` | Create | Use a native list and the shared `ConnectionView` sheet for denied or rejected keys. Invoke the holder on entry, profile generation change, pull to refresh, toolbar refresh and Retry. When a refresh error leaves a previous snapshot, show **Stale · Last updated** with that snapshot’s fetch time and render it below the error. Use complete VoiceOver labels with stacked values for accessibility sizes. |
| `FunraidTests/RemoteAccessTests.swift` | Create | Reuse `FixtureProtocol` and `HeldRefresh` for response mapping and lifecycle. [Request fixtures](../../FunraidTests/DockerClientTests.swift) · [Held refresh](../../FunraidTests/ServerOverviewTests.swift) |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register the app and test sources. Update version to 0.15.0 and build 15. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Describe the optional Connect scope, grant, verification and deferred account inventory. |

### Checkpoints

1. Register the new client, model and tests in Xcode. Assert a POST to the saved HTTPS GraphQL endpoint with its `x-api-key` and only `remoteAccess { accessType forwardType }` in the named operation. Verify Disabled and Unknown omit forwarding. Always and Dynamic show known forwarding, and an absent, wrong-type, unknown or error-affected method shows Unavailable. Test an absent, wrong-type and unrecognized mode. An HTTP 200 error at `remoteAccess.forwardType` preserves the mode, an error rooted at `remoteAccess` fails the read, and an unrelated error leaves both fields intact. Assert the exact pathless unknown-root error returns unsupported, a path-bearing match and unrelated or untyped validation return unavailable, and scoped Connect denial is separate from key rejection. Test HTTP 401, 403, typed GraphQL 400 and GraphQL authentication precedence before unsupported detection.
2. Wire the view. Verify a transport failure keeps the last reading and time, a confirmed absent schema replaces it, and profile replacement clears state and ignores any held reply. On the live simulator, check the unsupported message and refresh button at default and largest Dynamic Type. Use GraphQL fixtures to verify installed-plugin responses and denial. In a separate temporary simulator bundle, verify Always enabled with Manual and Disabled without forwarding. Check that an unknown enabled forwarding method is read as Unavailable, authorization exposes Connection Settings, and other errors expose Retry. Verify labels keep their full text when stacked.
3. Run tests using the Funraid Xcode scheme on iOS 26.5 and 27.2 via SSH. Verify the iPhone Release app’s code signature and bundle version 0.15.0, build 15. Use the [GitFlow sequence](../../ARCHITECTURE.md#branches) to merge, publish the tested tree as GitHub source release `v0.15.0`, and sync develop.

[Consolidated EGM review](reviews/funraid-remote-access/consolidated_review_report.md)

### Verification results

- All 101 tests passed on iOS 26.5 and iOS 27.2. The signed iPhone Release build reported version 0.15.0 and build 15.
- The live Unraid 7.4.1 schema omitted the plugin query. The simulator showed the unavailable-schema message, including after refresh and at the largest Dynamic Type size.
- A separate simulator fixture verified Always enabled and Manual, the absence of forwarding when Disabled, Unavailable for an unreported forwarding method, and Connection Settings and Retry for their respective errors. Maximum Dynamic Type retained the full status and forwarding labels. The installed-plugin API responses and authorization behavior remain fixture-verified. Account-wide inventory was deferred because the verified server resolvers only describe the local host.
