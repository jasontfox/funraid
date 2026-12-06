# Funraid iOS app

**Author** @jasontfox

**Date** 2026-12-05

## Overview

Funraid is a native iPhone app for Unraid administrators. The first release gives someone a quick way to check one server's array and parity status at home or away. Later releases build toward full Unraid administration.

## Goals vs. Non-Goals

### Phase 1

- Show the server name, Unraid OS version, array status, and whether a parity check is running. When the array is running in degraded mode, show a warning with the affected disk slots and the conditions Unraid reports, such as missing or disabled. If Unraid confirms degradation and omits the affected slots, show the available missing or disabled disk counts and mark slot details unavailable.
- Support one saved server with one editable HTTPS URL and a user-supplied Unraid API key. For Tailscale access, the user sets up Tailscale on the iPhone and Unraid, then enters the server's full Tailscale HTTPS URL. The same URL can be used at home and away while the iPhone is connected to the tailnet. A trusted LAN HTTPS URL supports direct local access. [Unraid Tailscale setup](https://docs.unraid.net/unraid-os/system-administration/secure-your-server/tailscale/)
- Use the built-in GraphQL API on Unraid OS 7.4.0 or later. Keep the dashboard read-only. [Unraid API documentation](https://docs.unraid.net/API/)
- Use Catppuccin Mocha as the app's color theme. [Catppuccin palette](https://catppuccin.com/palette/)

### Later

Docker management is the first release after the dashboard. App-scoped Tailscale connectivity stays a longer-term goal without a release commitment.

## Analysis

- **The API may limit disk details.** The tagged API source filters array disk lists to entries with a device name. An absent disk slot may disappear from the list. The schema also offers aggregate missing and disabled counts to investigate. Verify both against the WebGUI on 7.4.0 with a read-only key. [Unraid 7.4.0 release notes](https://docs.unraid.net/unraid-os/release-notes/7.4.0/) · [Array data source](https://github.com/unraid/api/blob/v4.37.11/api/src/core/modules/array/get-array-data.ts) · [Tagged GraphQL schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql)
- **A resync can be mistaken for a parity check.** The tagged parity status code derives activity from resync fields. Check whether the API can distinguish a running or paused parity check from a rebuild or parity sync. Use an unavailable or broader activity label only where the API and the WebGUI comparison justify it. [Tagged parity status source](https://github.com/unraid/api/blob/v4.37.11/api/src/core/modules/array/parity-check-status.ts) · [Unraid array health and maintenance](https://docs.unraid.net/unraid-os/using-unraid-to/manage-storage/array/array-health-and-maintenance/)
- **Make current and unavailable data explicit.** The reviewers proposed a fetch when the dashboard opens and manual refresh. Missing or unrecognized values should show as unavailable. If a refresh fails and the previous data stays visible, label it with the last successful refresh time. Use readable text for degraded, unavailable, and parity states alongside the Mocha colors. Check contrast and VoiceOver during the first iPhone pass. [Apple color guidance](https://developer.apple.com/design/human-interface-guidelines/color)
- **Give setup failures an actionable message.** The reviewers proposed a connection test during setup, with distinct messages for an unreachable server, certificate trust problems, a rejected or underprivileged key, and an unsupported API response. Verify trusted HTTPS on both connection paths and check the iOS Local Network permission flow for direct LAN use. Any diagnostics added for Phase 1 should stay on the device and omit secrets, server URLs, and raw responses. [Apple local network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) · [Apple transport security](https://developer.apple.com/documentation/security/preventing-insecure-network-connections)
- **Keep server and credential handling in one place.** The reviewers proposed binding the API key to the configured HTTPS origin, testing replacement credentials before saving them, and mapping GraphQL responses to dashboard states outside SwiftUI. Keep the required key permissions as narrow as the API allows. Check Docker permissions when its first operations are chosen. [Unraid API key management](https://docs.unraid.net/API/programmatic-api-key-management/)

## Alternatives Weighed

A second saved URL with a manual switch would give a Tailscale user a direct local connection while the iPhone is disconnected from Tailscale. The user chose one editable URL to keep Phase 1 setup simple. Revisit automatic selection if a later release supports multiple addresses.

## Key Decisions & Staging for Next Steps

Build a native SwiftUI app that uses URLSession for direct HTTPS requests to Unraid and the iOS Keychain for the API key. Keep connection and response handling separate from screens so later management features can use the same connection.

1. Prove the connection on a real iPhone over Wi-Fi and cellular through Tailscale. Also check direct access with a trusted LAN URL. On Unraid 7.4.0, verify the smallest read-only key scope and compare the dashboard fields with the WebGUI. Use a test array or captured responses for degraded disks and rebuilds.
2. Ship the read-only dashboard for one saved server. Have an Unraid administrator check that they can locate array status and recognize degraded or unavailable information on an iPhone.
3. Add Docker management in the next release. Choose its first operations and their permissions during release planning.

## Goldfish review coverage

| Lens | Result |
| --- | --- |
| Design | Completed |
| Codebase details | Completed |
| Zoom-out | Completed on retry |
| Comprehension | Completed |
| Implementation readiness | Completed |
| Structural | Completed |
| Inventive catalyst | Completed |
