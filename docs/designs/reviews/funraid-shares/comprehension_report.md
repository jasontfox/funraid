# Shares comprehension review

## What this proposes

Add a read-only Shares screen to the dashboard. It fetches share names and used/free readings from the saved Unraid server, sorts the rows, and keeps each usable name or reading visible when another field is unavailable. It also describes how the screen handles permission errors, refresh failures, stale data, and profile changes.

## How the existing system works, per this document

The existing Storage screen shows array and drive state, while finding a share or checking its space requires opening Unraid separately. The app has a saved server connection, an authenticated client, connection settings for replacing a key, and shared refresh, connectivity, and UI patterns. The document points to architecture documentation for those shared patterns but does not describe their behavior in detail.

- **Major, draft lines 45–47.** Add the settings path, explain the permission names, and make clear who preserves the existing grants.
- **Major, draft lines 69–74.** Explain how profile generations, error paths, and independent scalar decoding affect this feature.
- **Nit, draft lines 18, 43, 49, 72.** Define the palette, saved snapshot, and reused connection messages in context.
