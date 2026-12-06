# Funraid Docker container list

- **Author** @jasontfox
- **Status** Approved
- **Date** 2026-12-06

---

## Overview

Funraid will add a read-only Docker list for the saved Unraid server. From an iPhone, an administrator can check which containers are running, which have updates available, and which start automatically. [Reviewed concepts brief](funraid-docker/concepts_brief.md)

## The Problem

Funraid's Storage dashboard answers questions about the server's array and parity check. To check a container, the administrator still needs to open the Unraid WebGUI.

## Goals

- List every container returned by Unraid, including stopped and paused containers.
- Show each container's name, icon, running state, update status, and autostart setting. Show **Up to date** or **Needs Update** when Unraid supplies the update status, and **On** or **Off** when it supplies the autostart setting. Use a placeholder icon or an explicit unknown label when a value is unavailable.
- Use the same saved Unraid API key for Docker and Storage. If the key lacks Docker read permission, explain the error in Docker and guide the user to generate a replacement key in Unraid and save it in Connection Settings. Keep Storage available with the current key.
- Keep iOS 26 and Unraid 7.4.0 as the minimum versions. The author confirmed Docker API compatibility with 7.4.0. The full query result and permission-denial response recorded in this design are from the live 7.4.1 server. [Live API verification](funraid-docker/concepts_brief.md#live-api-verification-on-unraid-741)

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

Docker follows Funraid's shared patterns for the saved profile, authorized requests, refresh, and unavailable data. [Shared architecture and feature patterns](../architecture.md)

### Navigation and state

Add a **Docker** navigation row to the dashboard. Open a dedicated SwiftUI list in the existing navigation stack and use the existing Catppuccin Mocha colors. Sort rows by display name and use the container ID as the row identity. Place the icon on the left and the container name above a three-column status strip. Show the running state, update status, and abbreviated autostart status in that order. Stack the status values at accessibility Dynamic Type sizes and expose their full labels to VoiceOver. Use one generic container icon for missing or failed images.

Keep the API URL and single key in the existing Keychain profile. Reuse `UnraidClient` for transport. `FunraidState` owns separate Docker reading, loading, and error state alongside its current dashboard state. A Docker load starts when the screen opens, on manual refresh, or when the saved profile changes while Docker is open. Keep Docker readings in memory. When the app returns to the foreground with Docker already open, keep the existing reading until the user refreshes or another documented load trigger occurs.

The **profile generation** is a UUID held in memory by `FunraidState`. The app creates it when the state starts and replaces it after every successful save or removal of the profile, including a key replacement at the same address. Each request captures the current UUID when it starts. Allow one Docker load for that generation. Apply a reading or error only while the captured UUID still matches and Swift has not cancelled the task. A profile change clears the old Docker reading and loading flag. Finishing an earlier request leaves the new profile's reading, error, and loading flag alone.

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

Send an independent read-only request to `/graphql` on the saved origin. The request uses the same `x-api-key` header, trusted HTTPS, redirect handling, and timeout as the dashboard. Use the following operation, verified on Unraid 7.4.1. [Live API verification](funraid-docker/concepts_brief.md#live-api-verification-on-unraid-741)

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

The shared HTTPS request returns the HTTP status and response body after handling connection failures. Storage passes those values to its existing response parser. Docker inspects the GraphQL envelope on HTTP 200 and 400 before mapping an unrelated HTTP 400 response to a generic load error. Retry once when the envelope contains one or more errors and every error is a `GRAPHQL_VALIDATION_FAILED` error whose message identifies `iconUrl` or `isUpdateAvailable` as an unknown field on `DockerContainer`. Remove the rejected fields from the fixed query and keep the other fields. Route other request failures to the Docker view. [Unraid feature flag behavior](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/decorators/use-feature-flag.decorator.ts)

A successful partial response keeps its usable rows and marks fields affected by GraphQL errors unavailable. A returned empty `containers` array is an empty inventory. A missing list or an error at the list path is a failed read.

### Row display and recovery

| API data or result | Funraid display |
| --- | --- |
| `names` | First usable name, with the Docker leading slash removed. Use **Unnamed container** if none is available. |
| `RUNNING`, `PAUSED`, `EXITED` | **Running**, **Paused**, **Stopped**. An unfamiliar or unavailable state shows **Unknown**. |
| `autoStart` | **On** or **Off** for an explicit Boolean. Unavailable values show **Unknown**. |
| `isUpdateAvailable` | **Needs Update** for `true`, **Up to date** for `false`, and **Unknown** when unavailable. Refresh reads Unraid's cached update result. |
| `iconUrl` | Show the image using the [icon download and cache policy](#icon-downloads-and-cache). Use the placeholder if the URL or image is unavailable. |
| Successful empty list | **No Docker containers found**. |
| Docker read permission denied | Show **Docker read permission required** with the replacement-key instructions below and a **Connection Settings** button. Storage retains its own reading and refresh behavior. |
| Rejected or expired key | Show **Unraid rejected the saved API key** with a **Connection Settings** action. Use the existing form to save a replacement key. |
| Other request failure | Show the shared connection message for connectivity, timeout, certificate, or redirect errors. Show **Couldn't load Docker containers** for an unusable response. Offer **Retry**. |

On any failed Docker refresh, including a permission denial, keep the last successful reading for the current profile and label it stale with its fetch time. If the first load fails, show the error in place of the list.

On the Docker error screen, tell the administrator to create a key in Unraid under **Settings → Management Access → API Keys**. Add read permission for the Docker resource (`DOCKER:READ_ANY`) and retain the permissions the current key uses, including array and server variables reads (`ARRAY:READ_ANY` and `VARS:READ_ANY`). Back in Funraid, tap **Connection Settings**, enter the key in **New API key**, and tap **Save connection**. [Unraid API key setup](https://docs.unraid.net/API/how-to-use-the-api/#managing-api-keys)

On the Docker screen, **Connection Settings** presents the existing `ConnectionView` in an edit sheet. The sheet uses the shared `FunraidState`. The form validates the candidate connection before saving and preserves the current profile if validation fails. After a successful save, dismiss the sheet and reload Docker for the new profile generation. Docker reports missing read permission on its screen if the replacement key can read Storage and still lacks Docker access.

### Code boundaries

- `UnraidClient.swift` shares authenticated request execution and returns the HTTP status and response body to the Storage and Docker parsers. Each parser handles its operation's response and permission errors.
- `FunraidApp.swift` extends `FunraidState` with Docker load state and profile-based invalidation.
- `DashboardView.swift` adds the Docker entry. New `DockerView.swift` and `DockerReading.swift` hold the list and its display data. Register both in the Xcode app target.
- Add focused decoder tests for the Docker response and the compatibility retry. Document the Docker read permission and the replacement-key flow in the README.

## Alternatives Considered

### Put container rows on the dashboard

This would show Docker beside Storage as soon as the app opens. It would also make the dashboard grow with the number of containers and fetch Docker data for users who opened Funraid to check the array. A dedicated Docker screen adds one tap and gives the container list room for all five row fields.

### Combine Docker and Storage in one request

A combined request saves a round trip when both sets of data are needed. It also makes Docker schema validation errors capable of rejecting the whole query and ties the dashboard to Docker authorization handling. Separate reads share the saved API key. Storage can load independently, and the Docker request runs when the user opens or refreshes that screen.

### Require icon and update fields on every server

A fixed Docker query needs one request on servers that expose both fields. It fails before returning any containers when either field is absent from the active schema. The compatibility retry runs once when schema validation rejects a requested optional field. This costs an extra request when the server omits a field and keeps the core inventory usable.

## Non-Functional Requirements

- **Security.** Use the saved profile's authenticated transport for GraphQL and unauthenticated HTTPS for icons. Keep diagnostics on the device and omit credentials, server addresses, icon URLs, and raw responses.
- **Request load.** Load when the Docker screen opens or its profile changes, and on manual refresh. Keep one load in flight per profile generation and allow one compatibility retry. Use the existing request timeout.
- **Inventory size.** Each load reads one server's returned inventory and stores one display record per container, so memory use grows with the container count. Use a SwiftUI `List` to render rows as needed and load icons when their rows are rendered.
- **Failure isolation.** Keep the last Docker reading in memory for its profile. Apply permission and transport errors to Docker, and keep Storage able to refresh. An unavailable icon uses the placeholder.

### Icon downloads and cache

Fetch icons over system-validated HTTPS from the saved Unraid origin or from the built-in origins `https://raw.githubusercontent.com`, `https://i.imgur.com`, and `https://www.superlogical.com`. The live Unraid inventory used these three public origins for all seven icons. Check the scheme, exact host, and effective port of the initial URL and each redirect before issuing the request. Reject embedded credentials and use the placeholder for any disallowed URL. [Live icon origins](#live-icon-origins)

Use a separate ephemeral image session with cookies and credential storage disabled. Send icon requests without the Unraid API key. Allow up to three redirects to permitted HTTPS origins and up to four concurrent icon downloads for the current profile. Stop reading at the 2 MiB download limit or after 15 seconds for the full request, whichever comes first. Use Image I/O to decode each download directly to a thumbnail with a longest edge of up to 128 pixels. Use the placeholder when the download or image decoding fails.

Keep successfully decoded thumbnails in an in-memory `NSCache` keyed by icon URL. Set its count limit to 64 and its total cost limit to 4 MiB, using each thumbnail's decoded byte size as its cost. Reuse these images when rows reappear or the list refreshes. Clear the cache when the saved profile is replaced or removed, and discard any pending image result from the old profile. Failed downloads can retry when the icon is next needed.

#### Live icon origins

The read-only GraphQL probe on Unraid 7.4.1 returned five icons from `raw.githubusercontent.com`, one from `i.imgur.com`, and one from `www.superlogical.com`. All used HTTPS on port 443. The probe checked the initial origins. The paired-iPhone check will verify image loading and redirects.

## Detailed Implementation Plan

Work from `develop` on `feature/docker-list`. Use SwiftUI, Foundation, Image I/O, and the existing XCTest target. The table defines the full implementation scope.

| File | Action | Change and reason |
| --- | --- | --- |
| `Funraid/DockerReading.swift` | Create | Define the display model. Store container ID, display name, running state, autostart, update status, validated icon URL, and the reading's fetch time. Normalize the five row fields using the mapping above. Sort by localized display name, with container ID as a tie-breaker. |
| [`Funraid/UnraidClient.swift`](../../Funraid/UnraidClient.swift) | Modify | Share the current HTTPS POST and connection error handling between Storage and Docker. Return the HTTP status and response body to each operation's parser. Retain the existing dashboard operation and tests. Add `dockerContainers(for:)` for the verified selection. Decode GraphQL errors and per-field paths before mapping records. Distinguish denied Docker scope, rejected credentials, empty inventory, and failed reads. |
| [`Funraid/FunraidApp.swift`](../../Funraid/FunraidApp.swift) | Modify | Add the Docker reading, loading flag, and error to `FunraidState`. Capture the current profile generation for each load. Require a matching UUID and a task that has not been cancelled before updating the reading or error. Require a matching UUID before clearing the loading flag. Reset Docker state on saved profile replacement or removal, and expose the generation to the Docker screen for reloads. |
| [`Funraid/DashboardView.swift`](../../Funraid/DashboardView.swift) | Modify | Add a **Docker** navigation row to the existing dashboard. Pass the current app state to the destination so Docker uses the saved profile. |
| `Funraid/DockerView.swift` | Create | Build the Mocha list, loading and empty states, and inline error with retry. Allow the name and status labels to wrap at larger Dynamic Type sizes, and expose the name and all three status values to VoiceOver. Use a system container symbol as the icon placeholder. Add an icon loader using Foundation networking, Image I/O thumbnail decoding, and the profile-scoped memory cache. Start loading when the screen opens or its profile generation changes. Connect pull to refresh to the same load action. Present the existing `ConnectionView` in edit mode when the administrator taps **Connection Settings**. |
| `FunraidTests/DockerClientTests.swift` | Create | Test field mapping, partial responses, the scoped permission error, and the one-time compatibility retry, including matching and unrelated HTTP 400 responses. Compare the dashboard and Docker requests for the same origin and key. Test image request isolation, permitted origins, redirect and download limits, thumbnail dimensions, and cache configuration, reuse, and invalidation. |
| [`Funraid.xcodeproj/project.pbxproj`](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register the two new Swift files in the app target and the tests in the existing test target. |
| [`README.md`](../../README.md) | Modify | Document the Docker screen, Docker read permission, and how to create and save a replacement key that still has access to Storage. |

### Implementation checkpoints

1. **API and display model.** Add the model and Docker read. Register the model and test file in Xcode. Run the existing Storage and new Docker API tests.
2. **Docker screen and recovery.** Add the screen, loading state, and navigation with placeholder icons. Register the view in Xcode and reuse the connection form. Build and check screen entry, refresh, permission recovery, and profile invalidation.
3. **Icon loading and release verification.** Add the icon loader and its tests. Update the README and run the full simulator and paired-iPhone verification below.

### Network test fixtures

Give the API client and icon loader internal initializers that accept an ephemeral `URLSessionConfiguration`. Keep a no-argument production path for each. Apply the timeout, credential, and redirect policy for that session during construction.

In `DockerClientTests.swift`, give each session a separate test configuration with an in-process `URLProtocol` fixture that records requests and returns queued responses or errors. Hold image responses and count requests to verify the concurrency limit, cache reuse, and invalidation. Pass synthetic redirect requests to the icon redirect delegate to verify the permitted destination and redirect count.

### Request and response behavior

1. Build the `FunraidDockerContainers` POST using the same profile and transport as Storage. Give the HTTP status and body to the Docker parser. Read the GraphQL envelope on HTTP 200 and inspect HTTP 400 for schema validation errors before generic error mapping. Treat HTTP 401 or a GraphQL `UNAUTHENTICATED` error as a rejected key. Treat HTTP 403 or an authorization error at the Docker or container list field as missing Docker read access. Preserve the existing timeout, certificate, redirect, and connectivity messages.
2. Apply the compatibility rule in **Unraid API request**. Check for one or more `GRAPHQL_VALIDATION_FAILED` errors that identify absent optional fields on `DockerContainer`. Retry at most once, after removing those fields, when all errors match that condition. Surface permission, transport, and unrelated validation errors directly to the Docker view.
3. Resolve GraphQL field errors against the response paths before sorting the rows. Keep records with valid IDs. Use the existing labels or icon placeholder for unavailable field values. Show a partial-result message when a GraphQL error causes a row to be omitted or a field value to be unavailable. A missing list is a load error, and an explicit empty list is a successful empty result.
4. Render icons using the isolated image session and memory cache in **Icon downloads and cache**. Apply the profile generation check before displaying or caching completed images. Keep the icon frame consistent on loading and failure. Hide decorative icons from VoiceOver.
5. Keep the last successful Docker reading for the current profile on a failed reload. Show its load time with a stale warning. A successfully saved new key clears that reading and triggers a Docker reload using the same replacement profile as Storage.

### Verification

| Case | Expected result |
| --- | --- |
| Successful response with running, paused, and exited containers | Each returned container has one row. Names, states, autostart, and update status use the approved labels. A duplicate display name retains a distinct row when its ID differs. |
| `containers: []` and a missing or denied list | The explicit empty list shows **No Docker containers found**. A denial identifies the Docker permission and a missing list shows a load error. |
| Null optional field or a GraphQL error that affects one row | Other rows and fields stay visible. Use **Unknown** or the icon placeholder for unavailable fields. Show the partial-result message when a GraphQL error removes a row or field value. |
| An icon URL or redirect targets an HTTPS origin outside the allowed set | Show the placeholder and send no request to the rejected origin. Allow requests to the saved origin and the built-in public origins. |
| Icon request redirects to HTTP, exceeds the redirect count or byte limit, or fails to decode | Keep the placeholder. The container row and other fields remain usable. Icon requests and redirects carry no Unraid API key or cookies. |
| A large source image fits within the download limit, and several rows request icons at once | Decode the source directly to a thumbnail whose longest edge is at most 128 pixels. At most four downloads run at once for the current profile. |
| An icon URL reappears after scrolling or refreshing, then the saved profile changes | Reuse the cached image for the same profile. A profile change clears the cache, and an old in-flight image cannot populate it. A failed image can be requested again. |
| Icon cache configuration | Configure the limits at 64 items and 4 MiB total cost. Use the decoded byte size of each thumbnail as its cost. |
| Unknown optional field at schema validation on HTTP 200 or 400 | The second request drops only the rejected optional field or fields. A failed second request produces an error. An unrelated HTTP 400, permission error, or connection failure sends one request. |
| Key replacement and delayed response | A successful replacement clears the old Docker reading and reloads with the new saved key. A delayed response from the old profile cannot change either screen. A failed connection test keeps the current saved profile usable. |
| Refresh failure with the same profile, including a Docker permission denial | The Docker view shows the error and a stale timestamp for the last successful result. A denial also offers **Connection Settings**. Storage can still refresh independently. |

- **Simulators.** Run the shared Xcode scheme on the iOS 26.5 and 27.2 simulators.
- **Paired iPhone.** Compare the Docker list with the live Unraid 7.4.1 WebGUI using the existing Tailscale connection. Verify icon rendering, pull to refresh, Dynamic Type, and VoiceOver.
- **Permission recovery.** Use a Storage-only test key. Verify that Docker shows the permission error and Storage can still refresh. Save a replacement key with `DOCKER:READ_ANY`, `ARRAY:READ_ANY`, and `VARS:READ_ANY`, and verify Docker reloads.
- **Synthetic GraphQL responses.** Verify that the optional-field fallback retries once on a matching validation error and skips the retry for an unrelated HTTP 400 response.
