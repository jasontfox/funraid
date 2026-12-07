# Storage Detail comprehension review

## What this proposes

Add a Storage Detail screen from the dashboard that shows array capacity and filesystem capacity, slot status, and reported I/O errors for returned data and pool devices. It uses a single GraphQL query on screen entry, manual refresh, and profile changes. The screen preserves usable partial results, shows prior readings after a failed refresh, and guides users to Connection Settings for authorization failures.

## How the existing system works, per this document

The dashboard shows array and parity state, plus an expandable attached-drive table with slot codes; it does not show capacity for the array or those filesystems. The app already has a saved connection, refresh pattern, and error recovery, which this proposal intends to reuse. Parity drive and check status remain on the dashboard.

- **Major.** Define which groups count as useful when the response is partial.
- **Nit.** Identify the reused dark Catppuccin Mocha palette.
