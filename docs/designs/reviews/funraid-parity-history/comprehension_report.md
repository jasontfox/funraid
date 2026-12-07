# Parity History comprehension review

## What this proposes

Add a Parity History screen under Storage. It fetches records when opened, manually refreshed, or when the saved profile changes while the screen is open; sorts dated records newest first; and displays up to 20 with their result, duration, and reported error count. It also defines empty, partial, stale, permission, and rejected-key states, while leaving export, trends, parity actions, and polling out of scope.

## How the existing system works, per this document

The dashboard shows current parity activity, while reviewing earlier checks currently requires Unraid’s web interface. The proposed screen uses the existing guarded API operation and saved key. The document says the shared detail loader keeps the last successful list after a failed refresh and clears it when the profile is replaced or removed; it also proposes reusing the client’s ISO date parser and the existing key form.

- **Nit.** Define which missing details show a partial warning and show example count wording.
- **Nit.** Point to the existing per-feature permission instructions for replacement keys.
