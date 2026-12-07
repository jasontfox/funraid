# Funraid Notifications concepts brief

**Author** @jasontfox

Show the first unread page of notices, warnings, and alerts on the saved server. Include the server-reported unread count when usable. Reading the screen leaves server notifications unchanged. [Unraid notification settings](https://docs.unraid.net/unraid-os/getting-started/set-up-unraid/customize-unraid-settings/#notification-settings)

The exact read on Unraid 7.4.1 returned nine unique unread notifications and a cached unread count of nine. Five were notices and four were warnings. All returned subjects, descriptions, and parseable timestamps. One-row requests worked at offsets zero and one. The limited key returned HTTP 200 and `FORBIDDEN` at `notifications`. Counts come from a cached overview. The tagged resolver pages the matching files by birth time, then parses and orders the returned page by notification timestamp. [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql) · [Resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/notifications/notifications.resolver.ts) · [Notification service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/notifications/notifications.service.ts)
