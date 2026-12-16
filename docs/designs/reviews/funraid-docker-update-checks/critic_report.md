# Design critic review

- Major · Goal. The detail trigger is an open product decision. The plan can implement the inventory action and show its resulting statuses in detail. A new detail trigger requires approval of the server-wide behavior.
- Major · Alternatives considered. Added the cached GraphQL reads, direct or server-assisted per-image checks, and an explicitly labeled server-wide check from detail.
- Major · Risks and mitigations. The app makes at most one request while it waits and issues no scheduled or automatic retries. Show that server work may continue after an unconfirmed request and ask the user to wait before another explicit check.
- Major · User interaction. Documented ordinary refresh coalescing, the superseding post-check read, and serialization with existing actions.
- Major · User interaction. The user generates a key with the extra grant in Unraid, then enters it in Funraid Connection Settings.
- Nit · Unraid contract. Use **Update check finished** so the completion text does not imply each image returned a known result.
