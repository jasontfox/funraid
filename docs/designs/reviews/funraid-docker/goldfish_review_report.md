# Docker critic review repairs

**Target** [Docker design](../../funraid-docker.md) (round 1, feature lines 1–131)

**Round 1 status** Resolved

The author approved all seven findings. The five grouped edits are applied in the target design.

## Prioritized findings and proposed edits

### Docker opens the existing connection form (`egm-design-1-1`)

**Major · Propose fix**

The implementation plan already says `DockerView` presents `ConnectionView` in edit mode. Add that route in **Row display and recovery** so the user journey can be read on its own.

> On the Docker screen, **Connection Settings** presents the existing `ConnectionView` in an edit sheet. The sheet uses the shared `FunraidState`. After a successful save, dismiss the sheet and reload the open Docker screen for the new profile generation.

### Make the version evidence explicit (`egm-design-1-2`, `egm-style-1-1`)

**Major and Nit · Propose fix**

Retain the author's confirmed minimum. The captured full query and permission-denial response identify 7.4.1. State the scope of the recorded evidence in **Goals**.

> Keep iOS 26 and Unraid 7.4.0 as the minimum versions. The author confirmed Docker API compatibility with 7.4.0. The full query result and permission-denial response recorded in this design are from the live 7.4.1 server.

### Define the optional-field retry (`egm-design-1-3`)

**Major · Propose fix**

Bring the existing HTTP handling from the detailed plan into **Unraid API request** and define the validation signal. Use the same criterion in the implementation plan so the two sections agree.

> Inspect the Docker GraphQL envelope on HTTP 200 and 400. Retry once only if every error is a `GRAPHQL_VALIDATION_FAILED` error whose message identifies `iconUrl` or `isUpdateAvailable` as an unknown field on `DockerContainer`. Remove the rejected fields from the fixed query and keep the other fields. Route other errors to the Docker view.

### State the operational limits together (`egm-structural-1-1`)

**Major · Propose fix**

Replace the **Non-Functional Requirements** paragraph with brief bullets covering security, request load, and isolation. A fixed container limit would conflict with listing every returned container. Describe the actual request and rendering behavior instead.

> - **Security.** Use the saved profile's authenticated transport for GraphQL and unauthenticated HTTPS for icons. Keep diagnostics on the device and omit credentials, server addresses, icon URLs, and raw responses.
> - **Request load.** Load when the Docker screen opens or its profile changes, and on manual refresh. Keep one load in flight per profile generation and allow one compatibility retry. Use the existing request timeout and load icons as list rows are rendered.
> - **Failure isolation.** Keep the last Docker reading in memory for its profile. Apply permission and transport errors to Docker, and keep Storage able to refresh. An unavailable icon uses the placeholder.

### Use concrete language for the alternatives (`egm-style-1-2`, `egm-style-1-3`)

**Nit · Propose fix**

In **Alternatives Considered**, replace “The approved Docker screen” with “A dedicated Docker screen.” Replace “The author approved separate reads using the same saved API key” with “Separate reads share the saved API key.” Replace “A single fixed Docker query is simpler on servers that expose both fields” with “A fixed Docker query needs one request on servers that expose both fields.” Replace “The approved approach retries once” with “The compatibility retry runs once.”

## Round 2 proposed repairs

**Round 2 status** Resolved

The author approved all five findings. The four grouped edits are applied in the target design.

The second round reviewed feature lines 1–135. [Critic findings](critic_report.md#round-2)

### Apply the stale-reading rule to permission denial (`egm-design-2-1`)

**Major · Propose fix**

Move the stale-reading rule below the results table in **Row display and recovery** so it applies to each failure category. Preserve the error and settings action in the permission-denied row.

> On any failed Docker refresh, including a permission denial, keep the last successful reading for the current profile and label it stale with its fetch time. If the first load fails, show the error before any rows are available.

### Explain how the inventory scales (`egm-structural-2-1`)

**Major · Propose fix**

Add this bullet in **Non-Functional Requirements**. It explains the real load without adding a container cap that would hide returned containers.

> **Inventory size.** Each load reads one server's returned inventory and stores one display record per container, so memory use grows with the container count. Use a SwiftUI `List` to render rows as needed and load icons when their rows are rendered.

### Specify credential and request recovery (`egm-structural-2-2`, `egm-style-2-2`)

**Nit · Propose fix**

Add a rejected-key row in **Row display and recovery**. Define the copy in the other-failure row and leave the stale-reading policy below the table.

> **Rejected or expired key.** Show **Unraid rejected the saved API key** with a **Connection Settings** action. Use the existing form to save a replacement key.

> **Other request failure.** Show the shared connection message for connectivity, timeout, certificate, or redirect errors. Show **Couldn't load Docker containers** for an unusable response. Offer **Retry**.

### Clarify returning to the foreground (`egm-style-2-1`)

**Nit · Propose fix**

Replace the final sentence of the first state paragraph in **Navigation and state**. Keep the approved screen entry, profile change, and manual refresh triggers.

> Keep Docker readings in memory. When the app returns to the foreground with Docker already open, keep the existing reading until the user refreshes or another documented load trigger occurs.

## Round 3 proposed repairs

**Round 3 status** Resolved

The author approved the four proposed edits and added a small profile-scoped icon cache. The author-confirmed 7.4.0 minimum remains as documented.

The third round reviewed feature lines 1–139. [Critic findings](critic_report.md#round-3)

### Retain the author-confirmed minimum (`egm-design-3-1`)

**Major · Contest**

The design's **Goals** explicitly record the author's confirmation of 7.4.0 compatibility and identify 7.4.1 as the version of the recorded probes. The reviewed evidence supports that distinction. Preserve the author's version decision and the recorded version labels.

### Define the icon download policy (`egm-design-3-2`)

**Major · Propose fix**

The live Unraid response returned seven HTTPS icon URLs, all on origins other than the saved Unraid origin. Allow those destinations while making the request policy and resource limits explicit. Add an **Icon downloads** paragraph in **Non-Functional Requirements**, refer to it from the `iconUrl` row, and replace the unconstrained SwiftUI image request in the implementation plan with the specified loader. Add verification for oversized responses and unsafe redirects.

> Fetch icon URLs supplied by Unraid over system-validated HTTPS, including URLs on other origins. An icon host receives the device's network request. Use a separate ephemeral image session with cookies and credential storage disabled. Send the URL without the Unraid API key. Allow at most three HTTPS redirects and apply the same HTTPS and credential rules after each redirect. Stop after 2 MiB or the existing 15-second timeout, whichever comes first. Show the placeholder when the download or image decoding fails.

Use Foundation networking and system image decoding in the Docker view's implementation scope. Keep the placeholder and the rest of the container row available when an image fails.

### Carry accessibility into the feature requirements (`egm-structural-3-1`)

**Nit · Propose fix**

Add this sentence in **Navigation and state**, where the row is described.

> Keep the container name and status labels readable at larger Dynamic Type sizes and expose them to VoiceOver.

### Name the container information directly (`egm-style-3-1`)

**Nit · Propose fix**

Replace the last sentence of **The Problem** with this wording.

> The Docker list shows container state, update status, and autostart in Funraid using the saved server connection.

### Keep icon loading timing in one place (`egm-style-3-2`)

**Nit · Propose fix**

Keep the request timeout in **Request load** and remove “and load icons as list rows are rendered” from that bullet. Keep row-driven image loading under **Inventory size**.

## Round 4 proposed repairs

**Round 4 status** Resolved

The author approved both proposed edits. The design now specifies the thumbnail, cache, and concurrent download limits, and the verification plan covers each limit. The redundant sentence in **The Problem** was removed.

The fourth round reviewed feature lines 1–145. [Critic findings](critic_report.md#round-4)

### Bound image decoding and concurrent downloads (`egm-design-4-1`)

**Major · Propose fix**

Keep the URL-keyed `NSCache` and the existing transfer limit. Add the following limits in **Icon downloads and cache**. Use Image I/O to make the sized thumbnail directly from downloaded data. Add verification for large source images and the concurrent download limit.

> Allow up to four concurrent icon downloads for the current profile. Decode each image directly to a thumbnail with a longest edge of up to 128 pixels. Give the memory cache a 4 MiB total cost limit in addition to the 64-item count limit. Use the thumbnail's decoded byte size as its cost.

### Keep the problem statement focused on the gap (`egm-style-4-1`)

**Nit · Propose fix**

Remove the last sentence of **The Problem**. The preceding sentence explains why the administrator currently opens the WebGUI, and **Overview** already lists the information Funraid will show.

## Round 5 proposed repairs

**Round 5 status** Resolved at the five-round cap

The fifth round reviewed feature lines 1–145 and raised two major findings. The author approved both repairs and chose to advance to the intermediate review. The design now lists the three public origins observed in the live inventory and gives Docker access to the HTTP 400 body before generic error mapping. [Critic findings](critic_report.md#round-5) · [Live icon origins](../../funraid-docker.md#live-icon-origins)

### Restrict icon destinations (`egm-design-5-1`)

**Major · Propose fix**

The accepted icon policy isolates credentials and bounds resource use. It still lets an icon URL initiate an HTTPS request to any origin the device can reach. The seven live icon URLs were all outside the saved Unraid origin, so a same-origin-only rule would have shown placeholders for all seven.

In **Icon downloads and cache**, allow the saved Unraid origin and a small built-in list of exact origins for verified public icon sources. Apply that rule to the initial URL and every redirect before contacting the destination. Use the placeholder for other destinations. Identify the supported origins from the live icon fixtures before implementation and document the selected origins so the effect on icon coverage can be verified. Add verification for a blocked initial URL and a blocked redirect.

### Preserve the HTTP 400 body for Docker validation (`egm-design-5-2`)

**Major · Propose fix**

The existing `UnraidClient.reading(from:statusCode:fetchedAt:)` checks the status before decoding the Storage response. HTTP 400 reaches its generic error case. [Storage response parser](../../../../Funraid/UnraidClient.swift#L79)

In **Unraid API request** and **Code boundaries**, specify that the shared execution path returns the HTTP status and response data after applying connection error handling. Storage continues to use its existing response parser. Docker inspects the HTTP 400 envelope before mapping the status to a generic Docker error, and only retries when the documented optional-field validation rule matches. Include both a matching and an unrelated HTTP 400 in request verification.

### Decision at the cap

The author accepted the fixes and advanced to the intermediate review at the cap.

## Implementation readiness proposed repairs

**Implementation readiness status** Resolved

The three reviewers audited the detailed plan at lines 152–191. The author approved all six repairs, and the finalized plan includes them. [Implementation-readiness findings](implementation_readiness_report.md) · [Approved implementation plan](../../funraid-docker.md#detailed-implementation-plan)

### Label the write scope (`egm-codebase-details-1-1`)

**Major · Propose fix**

Add an **Action** column to the file table. Mark `Funraid/DockerReading.swift`, `Funraid/DockerView.swift`, and `FunraidTests/DockerClientTests.swift` as **Create**. Mark `Funraid/UnraidClient.swift`, `Funraid/FunraidApp.swift`, `Funraid/DashboardView.swift`, `Funraid.xcodeproj/project.pbxproj`, and `README.md` as **Modify**. The plan calls for no file deletions.

### Set buildable checkpoints (`egm-codebase-details-1-2`)

**Major · Propose fix**

Add three implementation checkpoints under the file table.

1. **API and display model.** Add the model and Docker read, register the model and test file in Xcode, and run the existing Storage and new Docker API tests.
2. **Docker screen and recovery.** Add the screen, loading state, and navigation with placeholder icons. Reuse the connection form and test entry, refresh, permission recovery, and profile invalidation with the new view registered in Xcode.
3. **Icon loading and release verification.** Add icon loading and its tests, update the README, then run the full simulator and paired-iPhone checks.

### Define how tests control both sessions (`egm-codebase-details-1-3`)

**Major · Propose fix**

Give the API client and icon loader internal initializers that accept an ephemeral `URLSessionConfiguration`. Keep a no-argument production path for each. Apply each session's production timeout, credential, and redirect policy when constructing its session. In `DockerClientTests.swift`, supply a separate test configuration for each session with an in-process `URLProtocol` fixture that records requests and returns queued responses or errors. Use held image responses and request counts to verify concurrency, cache reuse, and invalidation. Exercise the icon redirect delegate with synthetic redirect requests to verify the permitted destination and redirect count. [Foundation session configuration](https://developer.apple.com/documentation/foundation/urlsessionconfiguration/protocolclasses) · [Foundation redirect delegate](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate/urlsession(_:task:willperformhttpredirection:newrequest:completionhandler:))

### Make the row layout verifiable (`egm-style-1-1`)

**Nit · Propose fix**

Replace “Use a readable layout for all five fields” with “Allow the name and status labels to wrap at larger Dynamic Type sizes, and expose the name and all three status values to VoiceOver.” Keep the system symbol as the icon placeholder.

### State when to show a partial-result message (`egm-style-1-2`)

**Nit · Propose fix**

Use “Show a partial-result message when a GraphQL error causes a row to be omitted or a field value to be unavailable. A missing list is a load error.” Use the existing labels or icon placeholder for unavailable field values.

### Separate the verification steps (`egm-style-1-3`)

**Nit · Propose fix**

Split the last verification paragraph into simulator runs, paired-iPhone comparison and accessibility checks, a permission-recovery check, and synthetic GraphQL checks. Require Docker, Array, and Vars read access on the replacement key used for verification.
