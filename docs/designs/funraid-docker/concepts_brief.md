# Funraid Docker container list

**Author** @jasontfox

**Date** 2026-12-06

## Overview

An Unraid administrator opens Funraid on an iPhone and uses the saved server connection to see which Docker containers are running, whether updates are available, and which containers are set to start automatically. The list includes stopped and paused containers. Each row shows the container name, icon, running state, update status, and autostart setting.

## Analysis

- **Every feature uses the same saved Unraid API key.** Reuse the HTTPS transport and Keychain-backed profile, and give Docker its own request and load state. If Unraid denies Docker access, show a Docker-specific error explaining that `DOCKER:READ_ANY` is required. The user can generate a new key in Unraid with Docker read access and their existing permissions, then replace the saved key in Connection Settings. The current key continues to serve Storage until a replacement is verified. [Unraid Docker query source](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker.resolver.ts#L59-L92)
- **The tagged schema and the active server can differ.** Unraid can omit `iconUrl` and `isUpdateAvailable` from the active schema when a feature flag is off. Requesting an absent field can fail schema validation before any container data is returned. Preserve the inventory through a query that works without those fields. Verify field availability on the live server before committing to how the app retrieves icons and update status across supported versions. [Docker container fields](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/graph/resolvers/docker/docker-container.resolver.ts) · [Unraid feature flag behavior](https://github.com/unraid/api/blob/v4.37.12/api/src/unraid-api/decorators/use-feature-flag.decorator.ts)
- **Display what Unraid actually knows.** Use **Running**, **Paused**, or **Stopped** for the corresponding states, with **Unknown** for an unrecognized or unavailable state. Show **Update available** or **Up to date** for an explicit update result, and **Unknown** when the status is unavailable. Unraid reads this value from its update cache. Autostart is **On** or **Off** when reported, with **Unknown** as the fallback. Use a generic icon when the container icon is unavailable. Fetch remote icons over trusted HTTPS without attaching the Unraid API key. [Container state and autostart source](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker.service.ts#L91-L118) · [Update status source](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker-manifest.service.ts#L35-L61)
- **An empty list and a failed request need different messages.** Load when the user opens Docker and provide manual refresh. Distinguish a successful empty result, missing Docker permission, and a retrieval failure. Keep usable rows when individual fields fail. On a failed refresh, label the last successful list with its load time. Hold it in memory for the current server profile and discard it when that profile changes. Any diagnostics stay on the device and exclude API keys, server addresses, icon URLs, and raw responses.

## Goals vs. Non-Goals

- **In scope.** View all containers Unraid returns for the saved server, with the requested row fields. Unraid's Docker list includes stopped containers by default. Keep the existing profile format and iOS and Unraid minimum versions. [Unraid container list source](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker.service.ts#L135-L152)
- **Future scope.** Container actions, including start, stop, restart, update, and changing autostart, belong to a later release.

## Alternatives Weighed

- **Docker entry from the dashboard.** Proposed starting point. A dedicated list gives container names and status room on an iPhone. Placing every container inside the Storage dashboard would lengthen that screen and combine two features with different access requirements.
- **Combine Docker and Storage in one request.** A single request saves a round trip when both features load together. Independent reads preserve the current sign-in and Storage behavior if Docker permission is absent or the Docker request fails.
- **Require icon and update fields in the inventory query.** This is simpler on a server that exposes both. A compatible inventory query keeps the list available when the server omits one of them. The live check will determine the smallest approach that can preserve these fields wherever they are supported.

## Key Decisions & Staging for Next Steps

1. **Verify the read-only API contract.** Compare the returned container count, running states, autostart, icons, and cached update status with the WebGUI. The author confirmed 7.4.0 compatibility, and the recorded 7.4.1 probes confirmed the full query and the Docker denial for a key limited to Storage. If a supported configuration lacks a requested field across the entire list, bring that result back for a release decision.
2. **Draft the design using those results.** Specify the inventory query and any optional fields, the Docker entry point, and the behavior for access denial, empty lists, and stale data. Keep the smallest working query and avoid additional persistence.
3. **Verify the app.** Use fixtures for running, paused, and stopped containers, update availability, autostart, field omissions, and failures. On an iPhone, compare the Docker screen with the WebGUI and confirm Storage works with a key limited to Storage reads.

### Live API verification on Unraid 7.4.1

One development key successfully read both Storage and Docker through separate HTTPS requests. The full Docker query succeeded with `id`, `names`, `state`, `autoStart`, `iconUrl`, and `isUpdateAvailable` in the same request.

The API returned seven containers, five running and two stopped. Autostart was enabled for five and disabled for two. All seven returned HTTPS icon URLs and explicit up-to-date results.

A key limited to Storage returned server version and array state with HTTP 200 and no GraphQL errors. With that same key the Docker query returned HTTP 200 with GraphQL `FORBIDDEN` at path `["docker"]` and `data.docker: null`. The iPhone permission error and replacement-key verification will use this scoped key after the screen is built.

## Goldfish review coverage

Independent reviews of the discovery draft covered design, codebase integration, scope, comprehension, implementation readiness, structure, and inventive alternatives. The API details above were checked against tagged Unraid source and the live probe results recorded here.
