# Funraid architecture and feature patterns

Use this guide as the starting point for each feature design. Link to the shared patterns and document the decisions specific to the feature. The Storage dashboard established the connection and refresh model. The Docker design extends it with a separately authorized read. [Storage design](designs/funraid-phase-1.md) · [Docker design](designs/funraid-docker.md)

## Feature modules

- Use the existing app target. Give each feature a SwiftUI view, a display model such as `DockerReading`, and a named API operation with its own response mapping and error handling. Use `FunraidState` to coordinate the shared profile and expose the feature's reading, loading, and error state.
- Add one clearly named entry in the existing dashboard navigation for a new management area. Extend the existing screen when the feature adds detail to an area users already visit, as with Storage. Keep the dashboard useful without loading every feature's data.
- Reuse the existing connection form, transport, profile generation, palette, and refresh behavior. Extract a shared component when multiple features need the same behavior and can use it without feature-specific branches.

## One connection for all Unraid features

- Keep one active Unraid server profile with one trusted HTTPS base address and one API key in Keychain. Every Unraid API operation uses that profile. Route remote access through the iPhone's existing Tailscale connection. The same profile supports a trusted LAN HTTPS address.
- Share request construction, system certificate validation, timeout handling, and transport errors through `UnraidClient`. Send the key in `x-api-key` only to the configured origin. Reject redirects on authenticated API requests.
- Use Connection Settings to replace the saved key. Verify a candidate connection before saving it and preserve the current profile if verification fails.

## Independent requests and permissions

- Keep separately authorized features on separate operations. Share the connection and transport while giving each feature its own loading, data, and error state. A feature permission error belongs on that feature's screen.
- Explain the missing read permission and link to Connection Settings. The administrator can create a replacement key in Unraid with the new permission and the permissions they already use. A feature with broader requirements should continue to use this same saved key.
- Pass the HTTP status and response body from the shared request to each operation's parser. HTTP 200 can include a denied field, a missing result, or partial data. Map authorization errors to the affected feature using their paths. Treat an explicit empty list as a valid result. Treat a missing list as unavailable.

Use an `UnraidClient` extension for a feature’s GraphQL operations and response types when that keeps the feature easier to find. Use the shared `featureResponse` helper for decoding and HTTP status handling, then classify GraphQL failures in the feature. [Network and Services implementation plan](designs/funraid-network-services.md#detailed-implementation-plan)

## Readings, refresh, and compatibility

- Keep API response types and display models separate from SwiftUI. Use server-provided IDs for list identity and map unavailable fields to readable labels or placeholders. Retain usable data when GraphQL errors affect other fields.
- For a summary of independent measurements, decode each scalar separately so a value with an unexpected type leaves its siblings readable. For point-in-time telemetry, label a successful snapshot with its fetch time as well. [Server Overview design](designs/funraid-server-overview.md)
- Load read screens on entry and support manual refresh. Allow one load at a time for each feature and current profile. If a refresh fails, keep the last successful reading for that profile in memory and label it stale with its fetch time. Clear readings and change the in-memory profile token when the profile is replaced or removed. Each request captures the token at the start and can update the screen only while that token is current.
- Use `FeatureLoad` for a detail screen that follows this lifecycle. It owns the in-flight request, last successful reading, error, and invalidation. `FunraidState` resets each holder when the saved profile changes. Views keep their own operation, display model, and messages. [Virtual Machines implementation plan](designs/funraid-vms.md)
- Keep core data available when optional fields vary by Unraid version or server configuration. Verify the request against the active schema on a live server. When schema validation identifies an absent optional field, a bounded retry can omit that field while preserving the core selection. Report permission and unrelated errors directly to the user.

- For a potentially large read, verify which API arguments limit the upstream work and returned payload. Use available metadata to skip expensive reads, cap decoding and rendering separately, and keep raw logs out of diagnostics. [System Log design](designs/funraid-system-log.md)

## Visual treatment

- Use native SwiftUI navigation, lists, and forms in Catppuccin Mocha. Use the existing background, surface, text, accent, and warning colors. Pair status color with visible text.
- Use bold labels and regular-weight values for a single resource summary. Reuse `LabeledValueRow` for paired rows to preserve native alignment and stack the label above its value at accessibility text sizes. For inventories, use a compact list with the item name at the top and a leading icon when it identifies the item. Use the Docker status strip for three short, comparable values. Give longer values more room and stack or wrap them at larger Dynamic Type sizes. Expose the full status labels to VoiceOver.
- Show the inventory first. Use detail navigation or a disclosure group for secondary fields. Use clear text for an empty result, a missing value, a failed refresh, and missing permission. Use **Unknown** for an unrecognized or unavailable status and show a stale reading's last update time.
- Load remote icons over trusted HTTPS without the API key. Define the permitted origins for the feature and check the initial destination and each redirect before sending a request. Cache successful thumbnails in bounded memory by URL and profile when they are displayed repeatedly. Invalidate the cache on profile change and keep a placeholder available while an image loads or fails.

## Verification

- Verify the API response separately from the screen. Record the server version and a sanitized response shape for successful, partial, and denied reads. Use synthetic test data for cases the live server cannot provide. Keep probe credentials outside the repository and leave credentials, server addresses, and raw responses out of diagnostics.
- Run the shared Xcode scheme and compare the feature with the Unraid WebGUI using an iPhone or a simulator connected to the test server. Check compact widths, larger Dynamic Type, and accessible labels. For any new read permission, test that an existing profile still serves the features its key can access and that saving a replacement key unlocks the new feature.
