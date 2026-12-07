# Server Overview comprehension review

## What this proposes

Add a refreshable Server Overview screen for the saved server, showing its name, Unraid version, uptime, CPU usage, and memory usage. It fetches the readings together, displays usable values when some readings fail, and offers retry or connection settings when the overview cannot load or the saved key is rejected. A failed refresh keeps the last successful snapshot visible as stale. Replacing the saved profile clears that snapshot and starts a new load.

## How the existing system works, per this document

The dashboard already identifies the saved server and reports Storage and Docker state. It has a saved address and key, a shared client for authenticated requests, shared state for the saved profile and load state, and an existing connection settings form for editing the key. The proposal uses those existing pieces for the new screen and its recovery flow, while keeping Storage and Docker usable if the overview fails.

## Findings

The fresh reviewer completed the assigned reads and identified no comprehension gaps.
