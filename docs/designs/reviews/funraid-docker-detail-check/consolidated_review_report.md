## What this proposes

Add a **Check for Updates** action to container detail that runs the same server-wide update check as the inventory screen. Keep progress and feedback shared across both screens; after the server acknowledges the check, reload inventory so the selected container’s status updates in place. Preserve existing installation and WebGUI verification actions as separate operations.

## How the existing system works, per this document

The app sends an argument-free `refreshDockerDigests` request using the saved connection, then reads the inventory again after acknowledgment. The server may contact registries, while ordinary refreshes only read cached status; the check does not install images or retry automatically. Checks are gated against loading, errors, other Docker work, and batch UI, and switching profiles clears local tracking while the prior server may continue working.

## Traceability

| File | Blocker | Major | Nit |
| --- | --- | --- | --- |
| docs/designs/funraid-docker-detail-check.md | 0 | 2 | 3 |
| docs/designs/funraid-docker-detail-check-implementation-plan.md | 0 | 7 | 5 |

C1 and C3 in User journey define orphaned, missing and unavailable states. C2 in Existing operation and constraints enumerates sheet phases. D1 in Acceptance covers replacement IDs. S1 in Alternatives considered explains reuse.
See [implementation readiness](implementation_readiness_report.md) for the verification and delivery changes.
