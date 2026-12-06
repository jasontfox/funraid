# Funraid Docker management discovery

**Author** @jasontfox

## Starting point

The next release adds a read-only Docker container list for the Unraid server already saved in Funraid. The app currently connects over trusted HTTPS using a Keychain-backed profile.

## First workflow

Open Funraid to see every Docker container Unraid returns, including stopped and paused containers. Each row shows the container icon, name, running state, update status (**Up to date** or **Update available**), and whether autostart is **On** or **Off**.

## What the Unraid API supports

- The API can list containers with their IDs, names, and states. Container reads require `DOCKER:READ_ANY`. [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql#L2150-L2175) · [Docker query source](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker.resolver.ts#L59-L92)
- The schema includes `autoStart`, `iconUrl`, and `isUpdateAvailable`. The last two are nullable and gated by a server feature flag in the tagged resolver. Verify both on a live server and use a placeholder icon or **Unknown** update status when a value is unavailable. [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql#L2175-L2207) · [Docker container resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker-container.resolver.ts)

## Working assumptions

Reuse the existing server profile, transport, and single saved key for all Unraid API requests. If Docker read access is missing, explain the error in Docker and direct the user to generate a new key in Unraid and replace it in Connection Settings. Keep the Storage dashboard usable with the current key. Verify the read permission and container fields on a live server and compare the list with the Unraid WebGUI.

## Future scope

Container controls are deferred. Starting, stopping, and restarting a container require `DOCKER:UPDATE_ANY`. [Docker mutation source](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/docker/docker.mutations.resolver.ts#L18-L41)
