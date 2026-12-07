# Funraid Plugins concepts brief

**Author** @jasontfox

The Plugins screen should answer which Unraid OS plugins the saved host reports. Docker already covers installed containers. The Community Applications catalog, package actions, and update checking are separate capabilities. [Unraid Plugins](https://docs.unraid.net/unraid-os/using-unraid-to/customize-your-experience/plugins/) · [Community Applications](https://docs.unraid.net/community-applications/)

## Evidence

- Unraid 7.4.1 returned HTTP 200 and 12 unique `.plg` filenames with both test keys for `installedUnraidPlugins`. The resolver requires `CONFIG:READ_ANY` and enumerates local OS manifest files. It returns an empty list if the directory cannot be read, so describe an empty response as no plugins reported. [Resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/unraid-plugins/unraid-plugins.resolver.ts) · [Manifest enumeration](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/unraid-plugins/unraid-plugins.service.ts)
- The same host returned a clean empty response for `plugins { name version }`. That resolver lists packages loaded into Unraid API, which are separate from the OS plugins listed by filename. The tagged minimum schema has no OS-plugin detail query, and the live server rejected the named `installedUnraidPluginsDetailed` field at validation. OS plugin versions are deferred. [API plugin resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/plugin/plugin.resolver.ts) · [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql)

The documented Community Applications catalog is a WebGUI plugin. The tagged GraphQL schema contains no catalog query. Record catalog browsing as separate discovery, starting with a supported data source. [Community Applications](https://docs.unraid.net/community-applications/) · [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql)

The tagged v4.37.11 schema used for minimum Unraid 7.4.0 compatibility exposes the exact `installedUnraidPlugins: [String!]!` selection. Live testing ran on Unraid 7.4.1. [Minimum tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql#L3371)
