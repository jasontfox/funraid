# Implementation Readiness

Three fresh Goldfish reviewers completed the detailed plan, their personas, and the supplied local context. The Readiness and Codebase Details reviewers also read the Implementation Readiness Standard. External links were outside the review.

| Reviewer | Severity | Finding | Resolution |
| --- | --- | --- | --- |
| Readiness | Major | [Save flow](../../funraid-server-description.md#save-flow) blocked a save if the array was not started, while the detailed steps left the source and rationale implicit. | Name the `array { state }` operation, required grant, exact `STARTED` check, and fail-closed behavior in step 2 of the [detailed plan](../../funraid-server-description.md#detailed-implementation-plan). The app applies this guard to reduce the chance that the resolver accepts a stale hostname as a rename. |
| Codebase Details | Major | [Detailed Implementation Plan](../../funraid-server-description.md#detailed-implementation-plan) called for “`featureResponse` … with typed variables,” but the helper accepted only a query and the private request payload supported only the notification ID. [Shared transport](../../../../Funraid/UnraidClient.swift) | Extend the same encoder and response helper to accept typed variables. Preserve the existing notification request shape and define the identity mutation's payload and result handling in step 2. Update the [batch file list](../../funraid-write-capabilities-implementation-plan.md#implementation-files). |
| Codebase Details | Major | [Detailed Implementation Plan](../../funraid-server-description.md#detailed-implementation-plan) lacked exact root-relative file paths and testable boundaries for the read, save, and UI work. | List the files to modify in each step and pin focused verification to the read-only section, the guarded state flow, and the editor. |
| Style | Nit | [Verification and release](../../funraid-server-description.md#verification-and-release) linked to the whole implementation plan with the label “approved release checklist.” | Link directly to Review and release checkpoints and use its name. |

All four findings were resolved in the design. The codebase review also confirmed that the existing refresh holder supports retaining and superseding readings, connection replacement invalidates settings state, and the shared row stacks labels and values at accessibility text sizes.
