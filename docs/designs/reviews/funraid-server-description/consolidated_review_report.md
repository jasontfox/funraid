# Consolidated EGM review

The server description design is ready for implementation. All five stages completed and found no blockers. The changes below are applied to the design. App and live verification follow implementation.

| Priority | Resolved action | Traceability |
| --- | --- | --- |
| Major | Keep the [detailed plan](../../funraid-server-description.md#detailed-implementation-plan) focused on release-specific work. State the root-relative files, testable phase boundaries, and focused tests there. Link shared simulator and release procedures. | [Stage 5](zoom_out_report.md) excess procedure, [Stage 9](implementation_readiness_report.md) file and phase boundaries |
| Major | Define the roles of error paths, the shared transport, the refresh holder, app state and profile generation, and existing UI components in the [detailed plan](../../funraid-server-description.md#detailed-implementation-plan). | [Stage 6](comprehension_report.md) implementation terminology |
| Major | Explain why a server owner would maintain the description in [Overview](../../funraid-server-description.md#overview). | [Stage 7](critic_report.md) motivation |
| Major | Record the trade-offs of cached identity and skipping the array guard under [Alternatives considered](../../funraid-server-description.md#alternatives-considered). | [Stage 7](critic_report.md) missing alternatives and caveat placement |
| Major | Require a fresh `STARTED` array state before the final identity read in the [detailed plan](../../funraid-server-description.md#detailed-implementation-plan). Explain the remaining concurrent stop-and-rename race and direct the user to the WebGUI when a hostname or model discrepancy appears in readback. [Failed-save recovery](../../funraid-server-description.md#recover-from-a-failed-save) | [Stage 7](critic_report.md) stale hostname and [Stage 9](implementation_readiness_report.md) array guard |
| Major | Extend the shared request encoder to accept the description mutation's typed variables and preserve the notification move payload. [Detailed plan](../../funraid-server-description.md#detailed-implementation-plan) | [Stage 9](implementation_readiness_report.md) missing typed-variable transport |
| Nit | Mark a retained reading stale and show when it was received after a failed readback. [Failed-save recovery](../../funraid-server-description.md#recover-from-a-failed-save) | [Stage 6](comprehension_report.md) timestamp |
| Nit | Give [Evidence](../../funraid-server-description.md#evidence) its own section. | [Stage 7](critic_report.md) evidence heading |
| Nit | Link directly to the release checkpoints. [Verification and release](../../funraid-server-description.md#verification-and-release) | [Stage 9](implementation_readiness_report.md) link wording |

[Stage 8](intermediate_zoom_out_report.md) found no actionable issues. The staged changes preserve description-only writes, the existing HTTPS connection and credential, and independent settings sections.
