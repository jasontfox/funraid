# Network and Services comprehension review

## What this proposes

Add a **Network and Services** screen that shows the saved server’s network interfaces and services as reported by the Unraid API. Fetch the two lists independently so a permission or request failure in one does not hide data from the other. Show reported states, section-specific errors and retries, partial-data messages, and the time of the last successful result.

## How the existing system works, per this document

The dashboard verifies the saved connection, but interface state and service status are available only in Unraid’s web interface. The app already has a saved profile, shared authenticated requests, `FeatureLoad` holders, and a connection replacement form; the plan uses these for the new screen. The document does not describe how those existing pieces work.

- **Major.** Define profile generation, the per-section loader, and HTTP/GraphQL read results.
- **Nit.** Explain the two non-null root fields and give exact grants.
