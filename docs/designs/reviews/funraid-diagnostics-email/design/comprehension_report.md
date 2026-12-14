## What this proposes

Add a Diagnostics review screen that shows app and iOS versions plus a concise report of recent handled failures. People can open it proactively or from a persistent **Report error** offer; they review a fixed snapshot, then copy it or use an email composer. Reports stay local until the user copies them or hands them to an email app, and the feature excludes free-form logs and server-provided content.

## How the existing system works, per this document

The app already presents errors, retries operations, preserves stale readings in some cases, and verifies management actions. The design records failures when the app accepts a user-facing error or unconfirmed result, while excluding recovered, cancelled, superseded, and background failures that never become actionable. It describes connection state and profile generations as the boundaries for an in-memory history: successful profile replacement or removal resets history, a launch starts empty, and foreground/background transitions preserve it.

## Findings

- **Major** in **Recording decisions**. “Active profile generation” and “old requests” need a definition that explains how the app assigns a failure to the current connection. Defined the in-memory connection token and when the app changes it.
- **Nit** in **User experience**. “Root offer” was unclear. Named the dashboard and setup action directly.
- **Nit** in **Email and copy**. Draft and queued states needed a source. Identified the native composer results and their user-visible meaning.
