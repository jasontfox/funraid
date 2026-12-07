# Notifications comprehension review

## What this proposes

Add a Notifications screen that fetches the first page of unread entries from the saved Unraid server, displays each entry’s message, severity, and time, and reports a usable unread total. The screen should support refresh, retain the last successful page after a refresh failure, and offer a route to replace a key when notifications access is denied. Read-state changes, archiving, push alerts, links, and additional pages are out of scope.

## How the existing system works, per this document

The app already has a saved HTTPS origin and key, a shared request path, an ISO 8601 parser, and a detail loader that keeps the last good reading after failures and resets on profile changes. The dashboard shows current system status, while users must open Unraid’s web interface to read notices and alerts. The proposal uses the saved connection and existing shared behavior for the new screen.

- **Major.** Identify the non-null schema groups and linked key grants guidance.
- **Nit.** Define the holder and profile generation terms where first used.
