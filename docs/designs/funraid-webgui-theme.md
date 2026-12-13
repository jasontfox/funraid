# Funraid WebGUI theme

**Author** @jasontfox

**Status** Implemented and verified for v0.18.0, build 20.

## Overview

Add a **WebGUI** section to Server Settings to view and change the saved server’s WebGUI theme. Use the existing HTTPS connection and API key. Funraid itself keeps its Catppuccin Mocha appearance. [Unraid Display settings](https://docs.unraid.net/unraid-os/getting-started/set-up-unraid/customize-unraid-settings/#display-settings)

## Read and change the theme

Show the current theme with the shared bold **Theme** label. Let the owner select Azure, Black, Gray, or White in a native picker and explicitly tap **Save Theme**. Keep the last server-confirmed theme visible while a different value is selected. Enable Save for a changed selection when the latest read for this connection succeeded and no refresh is in progress. Manual refresh keeps a selected draft. If the Save check finds that another client changed the theme, show the new value and require a fresh tap on Save.

Show progress while saving and prevent another write. After a fresh read confirms the chosen theme, clear the draft and show the confirmed theme. Tell the owner to reload the Unraid WebGUI to see the change. If the server returns an unknown theme, show **Unavailable** and keep Save disabled. A failed refresh keeps the last reading and shows when it was received. When a write result remains unconfirmed, keep the draft and require a successful refresh and a fresh Save tap before another attempt.

Explain a missing `DISPLAY:READ_ANY` or `CUSTOMIZATIONS:UPDATE_ANY` grant beside the WebGUI section. Use **Connection Settings** for key recovery, and clear the previous reading and draft when the saved connection changes. At large text sizes, use the shared labeled row and allow the picker and Save control to occupy separate rows.

## Technical plan

Use the GraphQL query `FunraidWebGUITheme { display { theme } }` with `DISPLAY:READ_ANY`. The schema exposes lowercase `azure`, `black`, `gray`, and `white`. Treat a missing, null, or unknown value as unavailable. Keep it separate from the existing Identity, License, Date & time, and API roles requests.

On Save, require a successful preflight read of a known theme matching the displayed baseline. If the read fails, preserve the draft, show refresh or permission recovery, and send no write. Use the GraphQL mutation `FunraidSetWebGUITheme` to call `customization.setTheme(theme: $theme) { name }` with a typed `ThemeName!` variable and `CUSTOMIZATIONS:UPDATE_ANY`. Unraid writes the display theme to `dynamix.cfg` and reloads its in-memory Dynamix configuration. Live verification must confirm service continuity. Another client can change the theme after the preflight, and the write can overwrite that change. The API offers no conditional write, and readback confirms only the final value. Confirm the chosen theme with a fresh `display.theme` read that replaces any earlier in-flight reading. Discard the replaced read’s result even if it arrives later. An acknowledgment is valid when `customization.setTheme.name` exactly matches the selected lowercase `ThemeName`. An absent, invalid, or mismatched acknowledgment or a lost connection during the write leaves its outcome uncertain. Read back after a valid acknowledgment or uncertain outcome. Definite permission denial or a rejected key uses local recovery without readback. Never retry the mutation automatically. [Theme resolver](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/customization/customization.mutations.resolver.ts) · [Onboarding service](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/customization/onboarding.service.ts)

## Alternatives

- Applying at picker selection would turn browsing choices into server writes.
- Sending a request to the WebGUI settings page would depend on its browser session and form contract. The documented GraphQL mutation avoids that dependency.

## API evidence

The cached API 4.37.11 and 4.37.12 schemas used for Unraid 7.4.0 and 7.4.1 expose the same query, mutation, and four enum values. Both tagged write resolvers delegate to the same inspected code that updates and reloads Dynamix configuration. Against the authorized Unraid 7.4.1 server, the viewer and admin keys returned the same known theme. [Write-capability discovery](funraid-write-capabilities-discovery.md)

## Detailed Implementation Plan

1. Add `.webGUI` to `ServerSettingsGroup` and a typed theme value to `Funraid/ServerSettingsReading.swift`. Decode the independent query in `Funraid/ServerSettingsClient.swift` with `featureResponse`, preserving permission and rejected-key mapping. Add a read-only current-theme row with a bold **Theme** label in `Funraid/ServerSettingsView.swift`. Run focused `FunraidTests/ServerSettingsTests.swift` tests for all four enum values, missing, null and unknown values, and denial with other sections loaded.
2. In `Funraid/UnraidClient.swift`, generalize `Operation.variables` and the request helper to accept optional `any Encodable` and pass the argument through `featureResponse`. Use `NotificationActionVariables` with `id` and add `SetWebGUIThemeVariables` with `theme` in `Funraid/ServerSettingsClient.swift`. Implement `Operation.encode(to:)` with the shared encoder to preserve the notification JSON and omit `variables` when absent. Accept an acknowledgment only when `customization.setTheme.name` exactly matches the selected lowercase `ThemeName`. Classify absent, invalid and mismatched names as ambiguous. Map definite denial at `customization` or `customization.setTheme` to the write grant and map rejected keys to **Connection Settings**. Run focused request and response tests for the exact variables, unchanged notification payload, query-only omission, acknowledgment cases, denial and rejected-key mapping without exposing raw GraphQL errors.
3. In `Funraid/FunraidApp.swift`, keep the draft, pending task, and inline write error separate from the WebGUI reading. Capture the current connection generation. Advance it and cancel the task when the profile changes. Require the captured generation to match before sending a write and before handling any response. On preflight failure, denial or unavailable theme, retain the draft and block the write. On preflight conflict, update the displayed confirmed theme, retain the selection, and require a new explicit Save. After an acknowledged or uncertain write, supersede any older in-flight WebGUI read and start a fresh readback. A matching known theme clears the draft. A different known theme updates the displayed confirmed value. A different known, unknown, or failed readback retains the draft, marks confirmation uncertain, and requires a successful manual refresh of a known theme before a new explicit Save. Definite denial or a rejected key uses local recovery without readback. Run focused state tests for these transitions, duplicate Save taps, refresh ordering, and profile changes.
4. Add the picker, Save, progress, and permission and refresh recovery to the read-only row in `Funraid/ServerSettingsView.swift`. Reuse the existing Connection Settings sheet and Loader patterns. Compile this checkpoint and verify labels, disabled and pending states, and larger text in the iOS simulators. [Architecture](../architecture.md)

## Verification and release

Run both simulator suites and the Release build after the focused checkpoints pass. Perform live write verification on an isolated Unraid host or during an expressly authorized live test window. Use a scoped key with `DISPLAY:READ_ANY` and `CUSTOMIZATIONS:UPDATE_ANY`. Record the original theme, change it, compare a freshly loaded WebGUI with the API, and restore the original only if a fresh read still reports the temporary theme. Preserve a concurrent edit. In an otherwise quiet window, confirm the array and Docker container runtime states stay unchanged and check syslog for Docker service restarts. Verify viewer denial and revoke the temporary key. Record tagged compatibility, live reads, and the live mutation and continuity result separately.

Release v0.18.0 build 20 after live verification. Track the signed physical iPhone install as an independent follow-up and verify the installed version and build without launching the app. [Review and release checkpoints](funraid-write-capabilities-implementation-plan.md#review-and-release-checkpoints)

## Verification evidence

- **Simulator and fixture checks.** The shared Funraid scheme passed 125 tests on iOS 26.5 and 125 on iOS 27.2 at implementation commit `88a9cf120f626fd4aaffbc579b76be81b85f41d1`. The fixture-based accessibility UI smoke check also passed.
- **Live permission and theme checks on Unraid 7.4.1.** The viewer key received a denial at `customization.setTheme` and the original Gray theme stayed in place. A temporary key with `DISPLAY:READ_ANY` and `CUSTOMIZATIONS:UPDATE_ANY` changed Gray to Black. The mutation returned `name: black` and an independent `display.theme` read returned `black`. The visual confirmation wrapper timed out and exited nonzero just before the user confirmed Black in the freshly loaded WebGUI. A guard read still showed Black before restoration. The restore returned `name: gray`, an independent read returned `gray`, and final viewer and admin reads both confirmed Gray.
- **Live continuity and cleanup.** The array and Docker container runtime snapshots matched before and after the change. Syslog showed no Docker service or daemon restart lines in the monitored interval. The temporary key was revoked and its absence was confirmed.
