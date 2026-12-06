# Docker comprehension review

## What this proposes

**Feature scope (lines 1–127).** Funraid adds a read-only Docker screen that uses the saved Unraid connection to show every returned container’s name, icon, state, update status, and autostart setting. It handles missing Docker permission on the Docker screen and lets the administrator replace the saved key while keeping Storage available. The plan uses a separate Docker request, retries once when the server rejects an optional field, and defines how to display missing data, empty results, and request failures.

**Detailed implementation scope (lines 128–162).** The implementation adds a Docker display model, client handling, app state, dashboard entry, screen, tests, project registration, and README guidance. Loads are tied to the saved profile so a delayed response from an old profile cannot replace current data. Verification covers response mapping, permission errors, fallback requests, key replacement, stale results, and device accessibility.

## How the existing system works, per this document

The app has a dashboard for Storage and a saved Unraid API URL and key in a Keychain profile. Storage uses `UnraidClient` and has its own reading and refresh behavior. Docker will use the same connection and transport while loading independently. The existing connection form tests a replacement profile before saving it, and a failed test leaves the current profile usable. The document refers readers to shared architecture and feature patterns for established behavior.

## Findings

1. **Major · Profile generation, lines 136, 147, and 149.** The plan uses a profile generation to decide whether a response can update the current reading. The generation’s meaning, when it changes, and what qualifies as an active task need definitions. Readers need to understand how replacing or removing the profile prevents in-flight work from updating the UI.
2. **Nit · Docker permission recovery, lines 21, 44, 98, and 141.** Spell out how `DOCKER:READ_ANY` relates to the permission the administrator selects in Unraid. The journey describes a Connection Settings action. Include the guidance that tells the administrator which permission to add and which existing permissions the replacement key should retain.

The independent reviewer read the complete target and the comprehension instructions. The review used the design alone. [Docker design](../../funraid-docker.md)
