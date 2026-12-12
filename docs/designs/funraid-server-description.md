# Funraid server description

**Author** @jasontfox

**Status** Release held after live verification coincided with a Docker service restart.

## Overview

The server description gives the owner a place to record the server’s purpose. Show it alongside the server’s name and model in Server Settings, and let the owner edit or clear it in Funraid while the array is started. This is the second release in the [write-capability implementation plan](funraid-write-capabilities-implementation-plan.md).

## Goals and scope

- Use the active HTTPS server profile and its existing API key on iOS 26 or later and Unraid 7.4.0 or later.
- Keep the Identity reading independent of License, Date & time, and API roles. Identity remains readable with `VARS:READ_ANY`. Saving also needs `ARRAY:READ_ANY` for the array-state check and `SERVERS:UPDATE_ANY` for the write.
- Display the name and model as read-only. Editing either value is outside this release.

## User journeys

### Edit or clear the description

Open **Server Settings** and find **Identity**. Show the three values in bold-label rows, including **None** for an empty description and **Unavailable** for a missing field. Tap **Edit Description** to open an editor with the current value, a single-line field, **Save**, and **Cancel**. The field has an explicit accessibility label. Use the existing Mocha list styling and native controls, with the rows stacking at accessibility text sizes.

Save becomes available after a valid change. To clear the description, delete the contents and save. Keep the exact text, including whitespace and apostrophes. Allow at most 64 UTF-16 code units and reject double quotes, backslashes, and line breaks. Explain the applicable restriction beside the field. Cancel discards the draft.

Show progress and prevent overlapping writes or dismissing the pending editor during Save. Keep the last reported description visible until a new independent read reports a value. Close the editor when readback confirms the requested value and both other identity fields. Return to Server Settings with the confirmed description.

### Resolve a conflict

Before saving, check the latest identity and require a started array. If the hostname, model, or description changed since the editor opened, show the latest values and send no write. Keep the user’s draft and require an explicit **Use Latest Reading** action to acknowledge the new baseline before Save can be attempted again. Acknowledging the reading leaves the draft in the field. If the draft already matches the current description, let the user leave the editor via **Cancel** without another write.

### Recover from a failed save

- If identity or array state is unavailable, keep the draft and say which preflight check failed. If the array reports a state other than Started, explain that editing requires a started array. The user can try again after resolving the condition or cancel.
- If the server denies a grant, identify the specific grant and offer **Connection Settings**. Explain that a replacement key needs the missing grant plus its existing grants. Offer the same settings destination when the key is rejected. Replacing the connection or key discards the open editor and clears the old profile’s readings.
- If a write may have applied but readback is missing, partial, or different, explain that the change could not be confirmed. Show available values from the latest reading. If the read found a different hostname or model, identify the changed fields and ask the user to review the identity in the Unraid WebGUI. If the read failed and an older reading is still displayed, mark it stale and show when the app received it. Preserve the draft and require a fresh complete identity reading and explicit acknowledgment before another attempt. Never automatically repeat a mutation.
- A failed read of another Server Settings section stays local to that section.

## Technical plan

Use a named `vars { name comment sysModel }` read for Identity. Preserve valid fields if a sibling field is absent or invalid. Mark such a reading partial and disable opening the editor when the baseline is incomplete or stale. A blank model is a reported value. Treat absent or null values as unavailable. A complete baseline requires an eligible nonempty hostname and a literal string for both description and model.

On Save, read `array { state }` and require `STARTED`, then fetch fresh `vars` immediately before the mutation. Use separate named operations so an error can be attributed to its own read. Require complete identity and compare it with the editor baseline exactly, including the underlying Unicode encoding when distinguishing canonically equivalent strings. Call `updateServerIdentity(name: $name, comment: $comment) { name comment }` with typed name and comment variables. Take the name from the fresh read and omit `sysModel` so the resolver uses its current value. [Server resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/servers/server.resolver.ts#L52-L63) · [Identity service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/servers/server.service.ts#L92-L191)

Require the exact name and description in the acknowledgment. After acknowledgment or an ambiguous mutation outcome, read Identity again. A complete reading with the requested description and original hostname and model confirms the current state, even if the acknowledgment was lost. Treat a malformed or mismatched acknowledgment as ambiguous. Before handling any failure after sending the mutation, distinguish a denied or rejected key from an outcome requiring readback. Use named, local errors and omit raw GraphQL response content. [Architecture](../architecture.md)

## Alternatives considered

- A save using the editor’s cached identity would need fewer reads, but could submit an outdated hostname or overwrite a description another client saved while the editor was open.
- An identity-only preflight would avoid the array read and its grant. If the array were stopped, the resolver could accept a stale hostname as a rename. Require a started array and read identity last to shorten the interval between obtaining and submitting the hostname. The API offers no atomic compare-and-set, so an intervening stop and rename can still be overwritten. Treat readback as confirmation of the current identity and use the recovery flow when identity differs.

## Evidence

The Unraid 7.4.0 and 7.4.1 tagged schema and identity resolver and service files match. On the authorized Unraid 7.4.1 server, the viewer key read Identity and array state, which was `STARTED`. Name, description, and model were present as strings. A mutation sent with a deliberately invalid hostname returned HTTP 200 and field-level `FORBIDDEN`. Neither probe changed server state. Scoped successful writes and immediate readback remain release checks. [Discovery](funraid-write-capabilities-discovery.md)

### Live release check on Unraid 7.4.1

The two scoped description-save attempts coincided with Docker stop/start cycles at 6:26 PM and 6:30 PM EST on December 12, 2026. Both interrupted the verification runner. The API resolver sends the broader `changeNames=Apply` Identification request through `emcmd`, even when the hostname and model are preserved. The timing and shared handler make the description update the likely trigger. The exact internal restart condition still needs verification on an isolated Unraid host.

Read-only checks after the interruptions confirmed the original name, description, and model and a `STARTED` array. Docker reported five running and two exited containers. Both temporary API keys were revoked. The save, clear, and restore round trip was interrupted before it could be verified. Hold publication of the write feature until the restart behavior is understood and the release scope is decided.

## Detailed Implementation Plan

1. **Build the read-only Identity section first.** Add the independent settings group and identity model to `Funraid/ServerSettingsReading.swift` and the query and decoding to `Funraid/ServerSettingsClient.swift`. Field-level errors disable affected fields and keep usable siblings. Map operation-level denial to `VARS:READ_ANY` and key rejection to the shared connection recovery. A write baseline requires a nonempty name of at most 15 ASCII letters, digits, dots, or dashes, with neither a final dot nor a final dash, plus a reported description and model. Add the rows in `Funraid/ServerSettingsView.swift` using `LabeledValueRow`. Adapt exhaustive fixtures in `FunraidTests/ServerSettingsTests.swift` and verify full readings, usable siblings, empty strings, nulls, and independent denial.
2. **Add the guarded write and verify it at the state layer before exposing Save.** Extend `featureResponse` and the shared request encoder in `Funraid/UnraidClient.swift` to take an optional encodable variables value. Keep the notification move's typed `id` payload and existing request shape. In `Funraid/ServerSettingsClient.swift`, use a typed `name` and `comment` payload for the mutation, recognize field-level and HTTP denial, and distinguish both from a rejected key or uncertain write. In `Funraid/FunraidApp.swift`, own the save task and capture the draft, baseline, and profile generation identifier. Fetch `array { state }` with `ARRAY:READ_ANY` before obtaining the final Identity reading. Require the literal `STARTED` as an app safeguard against a stale name being accepted as a rename. Missing, malformed, or errored state blocks the write. Check the generation and task cancellation after suspension and before sending the write, and clear the editor at connection reset. Read back through Identity’s `FeatureLoad`, which tracks the active read, last reading, and error. Supersede older in-flight reads and mark retained readings stale after a failed refresh. In `FunraidTests/ServerSettingsTests.swift`, verify exact variable encoding and Unicode comparison, validation boundaries, blocked preflights, denial and key rejection, conflict acknowledgment, duplicate saves, ambiguous acknowledgments and readback, and late results after a profile change. [Independent requests and permissions](../architecture.md#independent-requests-and-permissions) · [Readings, refresh, and compatibility](../architecture.md#readings-refresh-and-compatibility)
3. **Connect the editor.** Add the editor and recovery controls in `Funraid/ServerSettingsView.swift`. Reuse the existing Connection Settings form that edits the saved server and key. Apply the behavior in the Save flow below. Run the simulator suite and exercise the editor and recovery controls before release. [Visual treatment](../architecture.md#visual-treatment)

The phased steps list every Swift file to modify. No new source files are needed. At release, update `README.md`, `docs/feature-iteration-plan.md`, and `Funraid.xcodeproj/project.pbxproj` for shipped behavior, evidence, and versioning. The design and its Goldfish reports accompany the feature.

### Verification and release

Use the [shared iteration checks](../feature-iteration-plan.md#iteration-loop) for simulator and accessibility verification.

On the authorized server with the array started, use a short-lived key with the three grants listed under Goals and scope. Record the original identity privately, save a disposable description, clear it, and restore the exact original. After each mutation, verify the description, hostname, and model over the same HTTPS connection. Preserve any detected concurrent edit and revoke the temporary key even if restoration needs attention. Report tagged 7.4.0 evidence separately from live 7.4.1 results.

Follow the [approved release checkpoints](funraid-write-capabilities-implementation-plan.md#review-and-release-checkpoints) for v0.17.0 build 19. Attempt a signed install on the paired physical iPhone after publication, without launching the app.

### Save flow

| Outcome | Follow-up |
| --- | --- |
| Changed preflight identity | Replace the proposed baseline with the latest reading for review. Keep the draft and send no mutation before explicit acknowledgment and another preflight. |
| Unavailable preflight or array not started | Show a local error, keep the draft and permit a new preflight when the user retries. |
| Denied grant or rejected key | Keep the last reading and draft, and offer Connection Settings. |
| Mutation acknowledged or result uncertain | Supersede any previous Identity read. Complete the save only when the fresh reading verifies the full expected identity. |
| Readback unavailable or mismatched | Show the result as unconfirmed. Keep the draft, allow an explicit reload, and require a complete fresh baseline and acknowledgment before retry. |
| Profile changes | Cancel the owned task, clear editor and reading, and ignore late results. A sent request can still complete on the original server. |
