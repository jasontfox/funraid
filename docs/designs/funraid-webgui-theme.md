# Funraid WebGUI theme

**Author** @jasontfox

**Status** Draft for v0.18.0, build 20.

## Overview

Add a **WebGUI** section to Server Settings so an owner can read and change the appearance of the saved server’s Unraid WebGUI. Use the existing HTTPS connection and API key. Funraid itself keeps its Catppuccin Mocha appearance. [Unraid Display settings](https://docs.unraid.net/unraid-os/getting-started/set-up-unraid/customize-unraid-settings/#display-settings)

## Read and change the theme

Show the current theme with the shared bold **Theme** label. Let the owner select Azure, Black, Gray, or White in a native picker and explicitly tap **Save Theme**. Keep the last server-confirmed theme visible while a different value is selected. Enable Save only for a changed selection after a successful current read. Manual refresh keeps a selected draft. If another client changed the current theme, show the new value and require a fresh tap on Save before writing.

Show progress while saving and prevent another write. After a fresh read confirms the chosen theme, clear the draft and show the confirmed theme. Tell the owner to reload the Unraid WebGUI to see the change. If the server returns an unknown theme, show **Unavailable** and keep Save disabled. A failed refresh keeps the last reading and shows when it was received. When a write result remains unconfirmed, keep the draft and require a successful refresh and a fresh Save tap before another attempt.

Keep the other Server Settings sections independently usable. Explain a missing `DISPLAY:READ_ANY` or `CUSTOMIZATIONS:UPDATE_ANY` grant beside the WebGUI section. Use **Connection Settings** for key recovery, and clear the previous reading and draft when the saved connection changes. At large text sizes, use the shared labeled row and allow the picker and Save control to occupy separate rows.

## Technical plan

Use a named request for `display { theme }` with `DISPLAY:READ_ANY`. The schema exposes lowercase `azure`, `black`, `gray`, and `white`. Treat a missing, null, or unknown value as unavailable. Keep it separate from the existing Identity, License, Date & time, and API roles requests.

On Save, reread the theme and compare it with the displayed baseline. Call `customization.setTheme(theme: $theme) { name }` with a typed `ThemeName!` variable and `CUSTOMIZATIONS:UPDATE_ANY`. Unraid writes the display theme to `dynamix.cfg` and reloads its in-memory Dynamix configuration. The inspected resolver and service do not invoke the Identification handler or service restart commands. The write still rewrites the configuration file, so the time between preflight and mutation leaves a concurrent-edit window. Confirm the chosen theme through a superseding `display.theme` read. Treat a missing or mismatched acknowledgment and a lost connection during the write as uncertain outcomes. Resolve them through readback, with no automatic mutation retry. [Theme resolver](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/customization/customization.mutations.resolver.ts) · [Onboarding service](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/customization/onboarding.service.ts)

## Alternatives

- Applying as soon as the picker changes would turn exploring choices into writes. An explicit Save lets the owner review the selection and adjust it first.
- Sending a request to the WebGUI settings page would depend on its browser session and form contract. The GraphQL mutation uses the same API key and permission model as other Funraid requests.

## API evidence and open verification

The cached API 4.37.11 and 4.37.12 schemas used for Unraid 7.4.0 and 7.4.1 expose the same query, mutation, and four enum values. The corresponding checked write resolver and onboarding service match. Against the authorized Unraid 7.4.1 server, the viewer and admin keys returned the same known theme. Those probes read only. A live mutation and reload to verify the visual change remain release checks. [Write-capability discovery](funraid-write-capabilities-discovery.md)

## Detailed Implementation Plan

1. Add `.webGUI` to `ServerSettingsGroup` and a typed theme value to `Funraid/ServerSettingsReading.swift`. Decode the independent request in `Funraid/ServerSettingsClient.swift` with `featureResponse`, preserving the existing permission and rejected-key mapping. Add a bold-label current-theme row to `Funraid/ServerSettingsView.swift`. In `FunraidTests/ServerSettingsTests.swift`, cover the four enum values, unknown and null values, and denial with other sections loaded.
2. Add a typed mutation payload in `Funraid/ServerSettingsClient.swift` and an optional encodable variables argument to `UnraidClient.featureResponse`. Reuse the JSON encoder for GraphQL requests and preserve the notification action’s existing payload. Map denial at `customization` or `customization.setTheme` to the write grant and handle rejected keys separately. Test exact query variables, errors, acknowledgment decoding, and optional key recovery without exposing raw GraphQL errors.
3. In `Funraid/FunraidApp.swift`, keep the draft, pending task, and any inline write error separate from the WebGUI reading. Capture the connection generation, cancel the task on connection reset, and fence the preflight, write, and readback results against that generation. If fresh preflight differs from the baseline, keep the draft and update the current theme before another explicit Save. Supersede an older in-flight WebGUI read after a sent write. Keep an unconfirmed result local and gate retries on a successful manual refresh. Check duplicate Save taps, refresh ordering, concurrent edit, denial, ambiguous outcome, and connection changes with fixtures.
4. Add the picker, Save, progress, and permission and refresh recovery to `Funraid/ServerSettingsView.swift`. Verify labels, disabled and pending states, and larger text with the iOS simulators. Keep the existing Connection Settings sheet and Loader patterns. [Architecture](../architecture.md)
5. Run both simulator suites and the Release build. On an isolated Unraid host or during an explicitly approved live window, use a scoped key with `DISPLAY:READ_ANY` and `CUSTOMIZATIONS:UPDATE_ANY`. Record the original theme, change it, compare a freshly loaded WebGUI with the API, and restore the exact original after checking for a concurrent edit. Confirm the array and Docker states before and after and check the syslog for service restarts. Verify viewer denial and revoke the temporary key. Record live and tagged compatibility evidence separately. Release v0.18.0 build 20 and attempt a signed iPhone install. [Release checkpoints](funraid-write-capabilities-implementation-plan.md#review-and-release-checkpoints)
