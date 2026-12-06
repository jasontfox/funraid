# Funraid architecture and feature patterns

Use this guide as the starting point for each feature design. Link to the shared patterns and document the decisions specific to the feature. The Storage dashboard established the connection and refresh model. The Docker design extends it with a separately authorized read. [Storage design](designs/funraid-phase-1.md) · [Docker design](designs/funraid-docker.md)

## One connection for all Unraid features

- Keep one active Unraid server profile with one trusted HTTPS base address and one API key in Keychain. Every Unraid API operation uses that profile. Route remote access through the iPhone's existing Tailscale connection. The same profile supports a trusted LAN HTTPS address.
- Share request construction, system certificate validation, timeout handling, and transport errors through `UnraidClient`. Send the key in `x-api-key` only to the configured origin. Reject redirects on authenticated API requests.
- Use Connection Settings to replace the saved key. Verify a candidate connection before saving it and preserve the current profile if verification fails.

## Independent requests and permissions

- Keep separately authorized features on separate operations. Share the connection and transport while giving each feature its own loading, data, and error state. A feature permission error belongs on that feature's screen.
- Explain the missing read permission and link to Connection Settings. The administrator can create a replacement key in Unraid with the new permission and the permissions they already use. A feature with broader requirements should continue to use this same saved key.
- Pass the HTTP status and response body from the shared request to each operation's parser. HTTP 200 can include a denied field, a missing result, or partial data. Map authorization errors to the affected feature using their paths. Treat an explicit empty list as a valid result. Treat a missing list as unavailable.

## Readings, refresh, and compatibility

- Keep API response types and display models separate from SwiftUI. Use server-provided IDs for list identity and map unavailable fields to readable labels or placeholders. Retain usable data when GraphQL errors affect other fields.
- Load read screens on entry and support manual refresh. Allow one load at a time for each feature and current profile. If a refresh fails, keep the last successful reading for that profile in memory and label it stale with its fetch time. Clear readings and change the in-memory profile token when the profile is replaced or removed. Each request captures the token at the start and can update the screen only while that token is current.
- Keep core data available when optional fields vary by Unraid version or server configuration. Verify the request against the active schema on a live server. When schema validation identifies an absent optional field, a bounded retry can omit that field while preserving the core selection. Report permission and unrelated errors directly to the user.

## Interface and verification

- Use native SwiftUI navigation, lists, and forms with the Catppuccin Mocha palette. Pair status color with text. Check that status labels remain readable with Dynamic Type and VoiceOver.
- Load remote icons over trusted HTTPS without the API key. Define the permitted origins for the feature and check the initial destination and each redirect before sending a request. Cache successful thumbnails in bounded memory by URL and profile when they are displayed repeatedly. Invalidate the cache on profile change and keep a placeholder available while an image loads or fails.
- Verify the API response separately from the screen. Record the server version and a sanitized response shape for successful, partial, and denied reads. Use synthetic test data for cases the live server cannot provide. Keep probe credentials outside the repository and leave credentials, server addresses, and raw responses out of diagnostics.
- Run the shared Xcode scheme and verify the feature on an iPhone against the Unraid WebGUI. For any new read permission, test that an existing profile still serves the features its key can access and that saving a replacement key unlocks the new feature.
