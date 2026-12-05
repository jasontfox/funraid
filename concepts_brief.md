# Funraid iOS app

**Author** @jasontfox

Working brief for the EGM review.

## Direction

Build toward full Unraid administration through small releases. Phase 1 provides a read-only dashboard with the most important server statuses.

## Phase 1 dashboard

- Server name
- Unraid OS version
- Array status. When the array is running in degraded mode, show a warning with the affected disk slots and the conditions Unraid reports, such as missing or disabled.
- Whether a parity check is running

## Compatibility

Phase 1 requires Unraid OS 7.4.0 or later and uses the built-in [Unraid GraphQL API](https://docs.unraid.net/API/).

## Saved server

Phase 1 supports one saved Unraid server. Its connection settings and API key belong to its server profile.

## Phase 1 connection

The saved server has one editable HTTPS URL. For Tailscale access, the user sets up Tailscale on the iPhone and on Unraid, then enters the server's full Tailscale HTTPS URL. This address works at home and away while the iPhone is connected to the tailnet. A trusted LAN HTTPS URL can be entered for direct local access. The user supplies an Unraid API key.

## Proposed architecture

Build a native SwiftUI app. Use URLSession for direct HTTPS requests to the built-in Unraid GraphQL API and store the API key in the iOS Keychain. Keep the server connection and API response handling separate from the screens. Use the same server connection for the dashboard and future management features.

## Alternatives weighed

A second saved URL with a manual switch would give Tailscale users a direct local connection while the iPhone is disconnected from Tailscale. The user chose one editable URL to keep phase 1 setup simple. Automatic route selection can be reconsidered when there is a need to store more than one URL.

## Release order

1. Prove the connection on a real iPhone using Wi-Fi and cellular over Tailscale. Verify that the least-privileged API key that can read the dashboard fields works against Unraid OS 7.4.0. Check how the API represents a degraded array and a running parity check on that version.
2. Ship the phase 1 read-only dashboard for one saved server.
3. Add Docker management in the next release. Choose the first Docker operations during release planning, and verify what permissions they require.

## Later goals

Explore letting Funraid join a Tailscale network directly, with the connection scoped to the app. This is a long-term goal with no release commitment.
