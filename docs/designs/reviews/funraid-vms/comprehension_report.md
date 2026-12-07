# Virtual Machines comprehension review

## What this proposes

Add a read-only Virtual Machines screen that lists active and inactive guests, shows each guest’s reported state, and supports refresh and API-key permission recovery. It defines how to map and sort returned rows, handle empty or incomplete results, and show errors while retaining the previous snapshot after refresh failures.

## How the existing system works, per this document

The app already uses an authenticated POST, a saved server profile and key, refresh controls, and shared connectivity messages. Several existing sections use a profile-scoped load holder that coalesces requests and clears or ignores outdated work when a profile changes; the core dashboard keeps its own refresh flow to verify candidate connections.

- **Major.** Explain which GraphQL error codes and paths show permission guidance or a service failure.
- **Nit.** Identify the upstream schema version and explain the decoder, profile generation, and test dependencies.
