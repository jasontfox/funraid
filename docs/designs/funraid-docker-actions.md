# Funraid Docker actions

**Author** @jasontfox

**Status** Implemented for v0.19.0, build 21. Docker writes were verified on Unraid 7.4.1.

## Problem and scope

The Docker inventory shows container status. This release adds details, Start, Stop, Update, and a browser link for each service with a valid Web UI URL. The Update sheet shows the app’s request and verification phases. A fresh inventory read must verify an image ID change before the app reports success. The supported API provides no per-update console.

## Evaluated options

| Decision | Options and trade-off |
| --- | --- |
| Update feedback | Use a native activity sheet with the saved API key. The WebGUI streams its own queued tasks, but the shared Docker channel cannot identify an individual GraphQL request. |
| Update eligibility | Read Unraid’s cached indicator. Forcing a registry digest refresh requires a separate mutation and adds latency. The cached indicator can lag the registry. |
| Update confirmation | Compare image IDs across preflight, acknowledgment, and readback. An acknowledgment alone can accompany an unchanged image. |
| Write concurrency | Allow one pending Docker write per profile. This keeps one activity sheet and one reconciliation flow for shared inventory, at the cost of delaying actions on unrelated containers. Per-container concurrency would require independent progress and coordinated reconciliation. |

## Container details

Keep the existing Docker inventory and make each row open its container details. Show the name, runtime state, update status, and Autostart. Show **Start** for Stopped and **Stop** for Running. Ask for confirmation with the container name for Stop and Update. Apply the same Update eligibility rules in the detail and in preflight. Require `isOrphaned == false`, `isUpdateAvailable == true`, Running or Stopped, a known nonempty image ID, and a nonempty normalized primary name. Missing orphan status makes Update unavailable. Explain unavailable actions when the state or update eligibility is unknown. Paused containers have no runtime actions in this release.

Show **Open Web UI** when Unraid provides a valid link and **Web UI unavailable** otherwise. An absolute HTTP or HTTPS URL must have a nonempty host and no embedded username or password. Parse strictly, preserving the returned scheme, host, port, path and query. Reject relative URLs, unresolved placeholders, and malformed values. Open through the system browser using the SwiftUI environment’s open URL action. The browser receives the URL alone and handles its own authentication. If opening is rejected, leave the detail available with an explanation. Unraid may resolve the template to a LAN address, so the link can require a LAN route or an advertised subnet route even when the API works over Tailscale. [Tagged Web UI resolver](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/docker-container.resolver.ts#L152-L197)

Use native navigation, confirmations, and the existing Docker colors and status labels. Actions and results remain readable at accessibility text sizes. Label progress with the action and container name. Disable writes while the latest read is stale or refreshing, while it lacks the fields required for the selected action, and while a write or its reconciliation is pending for the profile. The detail follows an acknowledged replacement ID. If its container disappears without an acknowledged replacement, show it as unavailable with a route back to the inventory.

## API and target identity

Unraid 7.4.0 bundles API 4.37.11 and 7.4.1 bundles 4.37.12. Use the active trusted HTTPS endpoint and saved key. Read with `DOCKER:READ_ANY` and write with `DOCKER:UPDATE_ANY`. Read access continues to work for viewer keys. Verify scoped-key provisioning separately on 7.4.0 because 7.4.1 fixed saving permission-only keys in the WebGUI. [7.4.0 release notes](https://docs.unraid.net/unraid-os/release-notes/7.4.0/) · [7.4.1 release notes](https://docs.unraid.net/unraid-os/release-notes/7.4.1/) · [Unraid API authentication](https://docs.unraid.net/API/how-to-use-the-api/) · [Tagged schemas](https://github.com/unraid/api/blob/v4.37.12/api/generated-schema.graphql)

Extend the existing `FunraidDockerContainers` read with optional `webUiUrl`, `imageId`, and `isOrphaned` alongside `iconUrl` and `isUpdateAvailable`. Treat absent, null, malformed, or path-errored optional values as unavailable. Keep the rest of the row usable and disable only functions that depend on an unavailable value. For GraphQL validation errors naming an absent optional DockerContainer field, reuse the existing single degraded retry, omitting only the qualified fields. Preserve partial lists, absent-versus-empty handling and the existing icon rules. The server computes update availability from cached image metadata. A fresh inventory read returns the indicator from Unraid’s current cache. The separate `refreshDockerDigests` mutation forces a registry digest check and is outside the Update flow. The template link field is feature-flagged and can return null when a template, Web UI entry, or LAN IP is missing. [Container field resolver](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/docker-container.resolver.ts)

| Named operation | Selection inside `docker` | Server behavior |
| --- | --- | --- |
| `FunraidStartDockerContainer` | `start(id: $id) { id state }` | Starts the given Docker ID and rereads it by the same ID. |
| `FunraidStopDockerContainer` | `stop(id: $id) { id state }` | Stops the given Docker ID with a 10-second grace period, inspects for Exited up to five times at 500 ms intervals, and rereads it by the same ID. |
| `FunraidUpdateDockerContainer` | `updateContainer(id: $id) { id names state imageId }` | Resolves the installed ID to its primary name, awaits the Docker Manager script, then returns a container matching that name or the old ID. The script recreates from its user template and attempts to preserve the prior running or stopped state. |

Send the exact opaque inventory ID in a typed `$id: PrefixedID!` variable, one action per request. Names are for display and validation. Normalize the primary name by removing one leading slash from the first API name. Keep the existing fallback for display. A response with a new ID must have the exact same primary name before the detail can follow it. Recheck the active generation, snapshot, target ID, and current eligibility when the user commits an action. Before dispatch, read inventory again and apply the same action eligibility rules to the confirmed target. Abort with refreshed details if the target is ineligible or the ID, normalized primary name, or action-relevant state or image has changed. Never resolve a stale action by name and send it to a different ID. [Mutation resolver](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/docker.mutations.resolver.ts) · [Docker service](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/docker.service.ts) · [Primary-name helper](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/utils/docker-container-name.ts)

## Results and recovery

Use the shared transport and response mapper. HTTP 401 or GraphQL `UNAUTHENTICATED` prompts key recovery. Treat HTTP 403 or GraphQL denial at `docker` or the requested mutation path as missing Docker write permission. Keep readable rows and link to **Connection Settings** with instructions to add Docker write access alongside existing grants. Handle the corresponding read-permission error on preflight or refresh. Keep raw errors, IDs, names, Web UI URLs, images, and credentials out of diagnostic output.

After any dispatched action that may have taken effect, supersede in-flight Docker reads with a new inventory read through `FeatureLoad`. Use that fresh reading for the list. An acknowledged Start or Stop needs the same returned ID and fresh target state of Running or Stopped respectively to show success. An acknowledged Update needs the returned ID and matching primary name in fresh inventory, with the same nonempty image ID as the response and a different image ID from preflight. A new container ID alone, a vanished update indicator, and a successful GraphQL envelope can each occur without verifying the new image. Show the runtime state from the readback, giving explicit feedback if it differs from the preflight state. The update indicator reflects Unraid’s cached report independently of the image check.

Distinguish a rejected key or grant, an action aborted before dispatch, and an unconfirmed outcome after dispatch. Missing or malformed results, stale targets in server errors, generic server failures, and transport losses can leave uncertain state. A stopped container may be transitional after the command, and the updater can emit a failure message while still exiting normally. A failed reconciliation retains the last successful snapshot with its stale label. If the result cannot be confirmed, report what the fresh inventory actually shows or say that refresh failed. Keep an unresolved Update visible until the user closes the sheet. Fresh inventory alone cannot attribute a changed image or a same-name replacement to an update whose mutation response was lost.

Require a successful refresh and fresh confirmation before another write to the unresolved target. If an Update still appears eligible and its previous result remains uncertain, require the user to check for completion in the WebGUI and explicitly acknowledge that check before enabling another Update. Use the newest eligible ID on a new confirmation. Never automatically repeat a write.

Store pending actions, captured IDs and result state in `FunraidState` scoped to its profile generation. Suppress late updates on profile change and clear the detail selection and sheet. Run dispatched work independently of the detail’s SwiftUI view task so navigation cannot clear the pending state or silently cancel verification. The update sheet is modal while writing or verifying and has a **Done** button when settled. A profile change or an interruption of the HTTP request cannot promise server-side cancellation.

## Update activity

Present the named Update sheet immediately after confirmation. Show indeterminate **Checking container**, **Updating**, and **Checking result** as the app enters those phases. Show the confirmed image change and observed state, or the specific permission, preflight, refresh, or uncertainty result. The activity indicator represents the app request, and the sheet contains no simulated console transcript or estimate of server-side progress.

## Detailed Implementation Plan

Use 300-second URLSession request and resource limits for the Update mutation only, with the shared authentication, redirect handling, and test injection. Use the standard 15-second limits for inventory reads, preflight, verification, Start, and Stop. A dispatched mutation whose response is lost to timeout or disconnect, including early proxy termination, enters the unconfirmed flow and triggers a fresh readback. Never retry automatically.

### Implementation checkpoints

1. Extend the Docker read model and client mapping for optional Web UI and update evidence. Add request, path-specific denial, parsing, redirection and timeout coverage. Build with the existing inventory UI and exercise supported, absent, null, invalid and path-denied optional fields. Include the single retry when multiple optional fields are absent.
2. Add named mutations and profile-scoped coordinator state using the existing request transport and `FeatureLoad` supersession. Build before adding controls. Check exact typed opaque IDs and stale confirmation against [API and target identity](#api-and-target-identity). Check denied, malformed and mismatched responses, exact-image confirmation, stale readback, and the unresolved refresh and retry gate against [Results and recovery](#results-and-recovery). Include same-ID and replacement-ID updates, unchanged and mismatched images, changed state, absent targets, concurrent refresh, and profile changes. Inject a timeout and a disconnect deterministically after dispatch. Assert an unconfirmed result, a fresh inventory read, and exactly one mutation request. Use synthetic data for cache inconsistencies and long delays.
3. Add container details and the activity/result sheet and register any new Swift file in the project. Build and test iOS 26.5 and 27.2 when available. Check compact layout, accessibility text sizes, VoiceOver, confirmation, user-driven recovery, and the native browser action on LAN and Tailscale. Verify that a rejected open has visible feedback. Ensure the UI can exercise all operation outcomes with the test transport.

### Live release verification

Use an isolated Unraid host and an expressly authorized disposable Docker Manager container with no production mounts, dependencies, network traffic, or registry secrets. On Unraid 7.4.1, use a scoped key with Docker read and update grants to demonstrate Stop and Start, and check that a viewer key is denied Docker writes. On Unraid 7.4.0, independently provision a scoped key, confirm inventory reads, and verify authorized Docker actions on a disposable fixture before claiming Docker write support on the minimum release.

Before each Update trial, reset the disposable container to the known older image and use existing Unraid tools to confirm cached update availability. Use a mutable tag with a newer registry digest. Exercise Running and Stopped cases and compare the returned ID and primary name against fresh inventory. Require that the fresh nonempty image ID matches the returned image and differs from the old image. Report observed runtime and update status and any discrepancies. Use a separate reset trial to observe WebGUI progress. For a deliberately disconnected update, check that the UI reports an unconfirmed outcome, reads back actual state, and never retries automatically. Also exercise a failed update and verify on-device browser routes and template URL behavior.

Measure cold pull and recreation against the 300-second Update limits, and Start, Stop, and each inventory request against the 15-second limits. Account for Stop’s grace period and server inspection. Record early proxy termination and confirm that it follows the unconfirmed flow. A measured failure to complete within the fixed bounds, including an early proxy cutoff on the successful path, blocks the relevant acceptance check and requires an explicit design revision. Record versions, result class, ID and image equality, name match, observed state transitions and duration. Revoke temporary keys.

### Discovery evidence

The cached tagged schemas and independently retrieved Docker mutation resolver, service, and container-field resolver match between Unraid API 4.37.11 and 4.37.12.

On December 12, 2026, the approved viewer harness returned HTTP 200 and zero GraphQL errors for a metadata-only Docker list read on the previously identified Unraid 7.4.1 host. Seven rows had image IDs and absolute HTTP or HTTPS Web UI links with a host and no embedded credentials. Zero rows were eligible for Update. Earlier viewer tests validated the three GraphQL signatures with execution skipped. This confirms response shape and eligibility inputs. The discovery harness only read metadata and validated signatures. See the release verification results below for the subsequent write trials. [Prior live evidence](funraid-write-capabilities-discovery.md#live-evidence)

### Update console evidence

The WebGUI Docker action enqueues a browser task, receives a task ID, streams that task’s Nchan channel, and replays captured output using byte offsets on reconnect. Its task command uses the WebGUI session and CSRF path. The GraphQL update runs the same script directly outside that queue. The script publishes Docker progress to the shared Docker channel, where the capture hook attributes messages to the current WebGUI task by task type. The mutation creates and returns no WebGUI task ID. The shared messages and completion marker cannot identify a single GraphQL update, and another publisher can produce indistinguishable messages. The WebGUI channel and task log have no documented support for authenticating or correlating a GraphQL update with the saved API key. [WebGUI task creation](https://github.com/unraid/webgui/blob/7.4.1/emhttp/plugins/dynamix/include/DefaultPageLayout/HeadInlineJS.php#L181-L206) · [Browser subscribers](https://github.com/unraid/webgui/blob/7.4.1/emhttp/plugins/dynamix/include/DefaultPageLayout/BodyInlineJS.php#L97-L160) · [Task log replay](https://github.com/unraid/webgui/blob/7.4.1/emhttp/plugins/dynamix/include/TaskCommand.php#L84-L108) · [Task capture](https://github.com/unraid/webgui/blob/7.4.1/emhttp/plugins/dynamix/include/TaskQueue.php#L234-L266) · [Nginx routes](https://github.com/unraid/webgui/blob/7.4.1/etc/rc.d/rc.nginx)

The tagged GraphQL schemas expose Docker runtime logs and stats and a general log-file subscription. Runtime logs are produced by a container process. They give no correlation, progress or replay for the updater. The graph also has a plugin-install subscription with an operation ID specifically for plugin installs. There is no supported authenticated, ordered per-update console for this release. The update script can emit a missing-template or pull failure, continue, and emit the end marker. The service can then return the unchanged original container. This is why the app compares image IDs independently of the WebGUI output and API acknowledgment. [Tagged schema](https://github.com/unraid/api/blob/v4.37.12/api/generated-schema.graphql) · [Tagged Docker update script](https://github.com/unraid/webgui/blob/7.4.1/emhttp/plugins/dynamix.docker.manager/scripts/update_container) · [Docker update service](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/docker.service.ts)


### Release verification results

App commit `1eae892a0746d234a56b426d4830f42e4d1321db` passed 141 tests on each of iOS 26.5 and iOS 27.2, including 29 Docker tests, and built unsigned for a generic iOS device in Release. Simulator checks with fixtures covered named confirmations, browser rejection, pending and successful updates, timeout with an unconfirmed result and the manual WebGUI retry gate, navigation to a replacement container, and maximum Dynamic Type.

On Unraid 7.4.1 with API `4.37.12+023a3ca0`, the viewer key received field-level `FORBIDDEN`. The temporary role-free key used only `DOCKER:READ_ANY` and `DOCKER:UPDATE_ANY`. Inventory reads completed in 0.322 seconds or less.

| Trial | Time | Verified result |
| --- | --- | --- |
| Stop | 12.905 s | Same container ID and image, with the requested stopped state. |
| Start | 2.896 s | Same container ID and image, with the requested running state. |
| Update while running | 21.723 s | Response and fresh inventory agreed on replacement ID, primary name, and newer image ID. The replacement was running. |
| Update while stopped | 6.840 s | Response and fresh inventory agreed on replacement ID, primary name, and newer image ID. GraphQL reported `EXITED` and Docker Engine reported `created`. |

The stopped-trial wrapper hit a cross-layer normalization assertion after verifying state. Read-only SSH inspection corroborated the intended stopped result, and a dedicated restore followed. The native update script can leave a null update indicator even when the new image is independently verified.

The final native fixture reset and routine digest refresh verified the old image, `RUNNING` state, Docker Manager ownership, update availability, and Autostart off. The seven unrelated containers retained their runtime states and images, and the array state stayed the same. The temporary key was revoked and its absence verified.

The live trials did not deliberately disconnect or fail an update, exercise the browser's WebGUI progress, check physical iPhone browser reachability over LAN or Tailscale, or provision a scoped key on Unraid 7.4.0. Compatibility evidence for 7.4.0 comes from the tagged API schema and implementation comparison. The write trials apply to 7.4.1.
