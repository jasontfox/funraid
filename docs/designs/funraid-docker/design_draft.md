# Funraid Docker container list

- **Author** @jasontfox
- **Status** Draft
- **Date** 2026-12-06

## Overview

Funraid will add a read-only Docker list for the saved Unraid server. From an iPhone, an administrator can check which containers are running, which have updates available, and which start automatically. [Reviewed concepts brief](concepts_brief.md)

## The Problem

Funraid's Storage dashboard answers questions about the server's array and parity check. To check a container, the administrator still needs to open the Unraid WebGUI. The Docker list brings the information needed for a quick container check into the same app and uses the existing server connection.

## Goals

- List every container returned by Unraid, including stopped and paused containers.
- Show each container's name, icon, running state, update status, and autostart setting. Show **Up to date** or **Update available** when Unraid supplies the update status, and **On** or **Off** when it supplies the autostart setting. Use a placeholder icon or an explicit unknown label when a value is unavailable.
- Use the same saved Unraid API key for Docker and Storage. If the key lacks Docker read permission, explain the error in Docker and guide the user to generate a replacement key in Unraid and save it in Connection Settings. Keep Storage available with the current key.
- Keep the existing minimum versions, iOS 26 and Unraid 7.4.0. The author confirmed 7.4.0 compatibility. The recorded live probe confirmed the requested container fields on Unraid 7.4.1. [Live API verification](concepts_brief.md#live-api-verification-on-unraid-741)

## Non-Goals

- Container controls, including starting, stopping, restarting, applying updates, and changing autostart, belong to a later release.

## Live API Verification

- On Unraid 7.4.1, a key scoped to Storage returned HTTP 200 with server version and array state and no GraphQL errors. The same key returned HTTP 200 from the Docker query with GraphQL code `FORBIDDEN` at path `["docker"]` and `data.docker: null`. Use that response as a permission-denied test fixture. The iPhone error and replacement-key flow are part of app verification.

## Critical User Journeys

### Read the container list

- **Given** the saved key can read Docker on the configured server
- **When** the administrator opens **Docker** from the dashboard
- **Then** Funraid shows every returned container with its name, icon, running state, update status, and autostart setting. Pull to refresh obtains a new reading from Unraid.

### Recover from missing Docker read access

- **Given** the saved key can read Storage and lacks Docker read access
- **When** the administrator opens **Docker**
- **Then** Docker shows the required permission and a **Connection Settings** action. The administrator can create a new key in Unraid with Docker read access and their current permissions, then replace the saved key. Funraid loads Docker with the replacement key after the connection test succeeds.

## Technical Plan

### Navigation and state

Add a **Docker** navigation row to the dashboard. Open a dedicated SwiftUI list in the existing navigation stack and use the existing Catppuccin Mocha colors. Sort rows by display name and use the container ID as the row identity. Show status in text so color is supplementary. Use one generic container icon for missing or failed images.

Keep the API URL and single key in the existing Keychain profile. Reuse `UnraidClient` for transport. `FunraidState` owns separate Docker reading, loading, and error state alongside its current dashboard state. A Docker load starts when the screen opens, on manual refresh, or when the saved profile changes while Docker is open. Allow one Docker load at a time. Clear the previous Docker reading on profile replacement or removal and ignore any response from its earlier requests. Keep Docker readings in memory and refresh in the foreground.

```mermaid
flowchart LR
    Dashboard[Dashboard] --> Docker[Docker list]
    Dashboard --> StorageRead[Storage request]
    Docker --> DockerRead[Docker request]
    Profile[One Keychain profile] --> Client[UnraidClient]
    StorageRead --> Client
    DockerRead --> Client
    Client --> Unraid[Saved Unraid HTTPS endpoint]
```

### Unraid API request

Send an independent read-only request to `/graphql` on the saved origin. The request uses the same `x-api-key` header, trusted HTTPS, redirect handling, and timeout as the dashboard. Use the following operation, verified on Unraid 7.4.1. [Live API verification](concepts_brief.md#live-api-verification-on-unraid-741)

```graphql
query FunraidDockerContainers {
  docker {
    containers {
      id
      names
      state
      autoStart
      iconUrl
      isUpdateAvailable
    }
  }
}
```

If schema validation explicitly rejects `iconUrl` or `isUpdateAvailable`, retry the Docker request once with the rejected fields removed. Keep the core `id`, `names`, `state`, and `autoStart` fields. A successful partial response keeps its usable rows and marks fields affected by GraphQL errors unavailable. A returned empty `containers` array is an empty inventory. A missing list or an error at the list path is a failed read. [Unraid feature flag behavior](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/decorators/use-feature-flag.decorator.ts)

### Row display and recovery

| API data or result | Funraid display |
| --- | --- |
| `names` | First usable name, with the Docker leading slash removed. Use **Unnamed container** if none is available. |
| `RUNNING`, `PAUSED`, `EXITED` | **Running**, **Paused**, **Stopped**. An unfamiliar or unavailable state shows **Unknown**. |
| `autoStart` | **On** or **Off** for an explicit Boolean. Unavailable values show **Unknown**. |
| `isUpdateAvailable` | **Update available** for `true`, **Up to date** for `false`, and **Unknown** when unavailable. Refresh reads Unraid's cached update result. |
| `iconUrl` | Load a trusted HTTPS image without the Unraid API key. Use the placeholder if the URL or image is unavailable. |
| Successful empty list | **No Docker containers found**. |
| Docker read permission denied | Explain `DOCKER:READ_ANY` and offer **Connection Settings**. Storage retains its own reading and refresh behavior. |
| Other request failure | Show the relevant error and a retry action. If a prior result exists for this profile, mark it stale and show when it was loaded. |

Use the existing connection form to replace the key. It validates the candidate connection before saving and leaves the current profile usable if validation fails. Reload Docker after a saved profile change. A key that passes Storage setup can still need Docker read access, which Docker reports on its own screen.

### Code boundaries

- `UnraidClient.swift` shares authenticated request handling between the dashboard and Docker. Docker has its own GraphQL response mapping and permission error.
- `FunraidApp.swift` extends `FunraidState` with Docker load state and profile-based invalidation.
- `DashboardView.swift` adds the Docker entry. New `DockerView.swift` and `DockerReading.swift` hold the list and its display data. Register both in the Xcode app target.
- Add focused decoder tests for the Docker response and the compatibility retry. Document the Docker read permission and the replacement-key flow in the README.

## Alternatives Considered

### Put container rows on the dashboard

This would show Docker beside Storage as soon as the app opens. It would also make the dashboard grow with the number of containers and fetch Docker data for users who opened Funraid to check the array. The approved Docker screen adds one tap and gives the container list room for all five row fields.

### Combine Docker and Storage in one request

A combined request saves a round trip when both sets of data are needed. It also makes Docker schema validation errors capable of rejecting the whole query and ties the dashboard to Docker authorization handling. The author approved separate reads using the same saved API key. Storage can load independently, and the Docker request runs when the user opens or refreshes that screen.

### Require icon and update fields on every server

A single fixed Docker query is simpler on servers that expose both fields. It fails before returning any containers when either field is absent from the active schema. The approved approach retries once only when schema validation rejects a requested optional field. This costs an extra request when the server omits a field and keeps the core inventory usable.

## Detailed Implementation Plan

Work from `develop` on `feature/docker-list`. Use the existing SwiftUI, Foundation, and XCTest targets. The source and test files below are the full implementation scope.

| File | Change and reason |
| --- | --- |
| `Funraid/DockerReading.swift` | Create the display model. Store container ID, display name, running state, autostart, update status, validated icon URL, and the reading's fetch time. Normalize the five row fields using the mapping above. Sort by localized display name, with container ID as a tie-breaker. |
| [`Funraid/UnraidClient.swift`](../../../Funraid/UnraidClient.swift) | Share the current HTTPS POST and transport error handling between Storage and Docker. Retain the existing dashboard operation and tests. Add `dockerContainers(for:)` for the verified selection. Decode GraphQL errors and per-field paths before mapping records. Distinguish denied Docker scope, rejected credentials, empty inventory, and failed reads. Add an internal transport initializer for deterministic request tests with no real credentials. |
| [`Funraid/FunraidApp.swift`](../../../Funraid/FunraidApp.swift) | Add the Docker reading, loading flag, and error to `FunraidState`. Capture the current profile generation for each load. Apply a successful or failed response only if its generation is still current and the task is active. Reset Docker state on saved profile replacement or removal, and expose the generation to the Docker screen for reloads. |
| [`Funraid/DashboardView.swift`](../../../Funraid/DashboardView.swift) | Add a **Docker** navigation row to the existing dashboard. Pass the current app state to the destination so Docker uses the saved profile. |
| `Funraid/DockerView.swift` | Create the Mocha list, loading and empty states, and inline error with retry. Use a readable layout for all five fields and a system container symbol as the image fallback. Start loading when the screen opens or its profile generation changes. Connect pull to refresh to the same load action. Present the existing `ConnectionView` in edit mode when the administrator taps **Connection Settings**. |
| `FunraidTests/DockerClientTests.swift` | Create response and request tests with synthetic container rows and a stub transport. Cover field mapping, partial responses, the scoped permission error, and the one-time compatibility retry. Compare the dashboard and Docker requests for the same origin and key. |
| [`Funraid.xcodeproj/project.pbxproj`](../../../Funraid.xcodeproj/project.pbxproj) | Register the two new Swift files in the app target and the tests in the existing test target. |
| [`README.md`](../../../README.md) | Document the Docker screen, Docker read permission, and how to create and save a replacement key that still has access to Storage. |

### Request and response behavior

1. Build the `FunraidDockerContainers` POST using the same profile and transport as Storage. Read the GraphQL envelope on HTTP 200 and inspect HTTP 400 for schema validation errors. Treat HTTP 401 or a GraphQL `UNAUTHENTICATED` error as a rejected key. Treat HTTP 403 or an authorization error at the Docker or container list field as missing Docker read access. Preserve the existing timeout, certificate, redirect, and connectivity messages.
2. Retry when all returned errors are schema validation errors that explicitly identify an absent `DockerContainer.iconUrl` or `DockerContainer.isUpdateAvailable`. Remove those fields from the fixed selection and submit at most one retry. Keep other supported fields. Surface permission, transport, and unrelated validation errors directly to the Docker view.
3. Resolve GraphQL field errors against the response paths before sorting the rows. Keep records with valid IDs and make affected values unavailable. Show a partial-result message if errors make usable rows or their data incomplete. Treat a missing list as an error and an explicit empty list as a successful empty result.
4. Render icons using SwiftUI's unauthenticated image loading for valid HTTPS URLs. Keep the icon frame consistent on loading and failure. Hide decorative icons from VoiceOver and expose the name and three status values as readable text.
5. Keep the last successful Docker reading for the current profile on a failed reload. Show its load time with a stale warning. A successfully saved new key clears that reading and triggers a Docker reload using the same replacement profile as Storage.

### Verification

| Case | Expected result |
| --- | --- |
| Successful response with running, paused, and exited containers | Each returned container has one row. Names, states, autostart, and update status use the approved labels. A duplicate display name retains a distinct row when its ID differs. |
| `containers: []` and a missing or denied list | The explicit empty list shows **No Docker containers found**. A denial identifies the Docker permission and a missing list shows a load error. |
| Null or failed optional field in one row | Other rows and fields stay visible. The affected row uses **Unknown** or the icon placeholder. |
| Unknown optional field at schema validation | The second request drops only the rejected optional field or fields. A failed second request produces an error. Permission, connection, and unrelated validation failures send one request. |
| Key replacement and delayed response | A successful replacement clears the old Docker reading and reloads with the new saved key. A delayed response from the old profile cannot change either screen. A failed connection test keeps the current saved profile usable. |
| Refresh failure with the same profile | The Docker view shows the error and a stale timestamp for the last successful result. Storage can still refresh independently. |

Run the shared Xcode scheme on the iOS 26.5 and 27.2 simulators. Install on the paired iPhone and compare the Docker list with the live Unraid 7.4.1 WebGUI using the existing Tailscale connection. Verify icon rendering, pull to refresh, Dynamic Type, and VoiceOver. With a Storage-only test key, check that Docker shows the permissions error while Storage still refreshes. Save a replacement key with both read scopes and verify Docker reloads. Exercise the optional-field fallback with a synthetic response.
