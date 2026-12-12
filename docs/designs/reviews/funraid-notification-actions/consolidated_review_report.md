# Notification actions · Consolidated EGM review

Stages 5 through 9 are complete. The reviewers found no blockers. The design specifies the implementation and its verification requirements.

| Priority | Decision or change |
| --- | --- |
| Major | Compare visible row buttons, acknowledgment-only updates, and parallel moves against native gestures, both-page readback, and one move at a time. [Alternatives considered](../../funraid-notification-actions.md#alternatives-considered) |
| Major | Document failure behavior for denied and uncertain writes, profile replacement, and bounded pages. [Risks and mitigations](../../funraid-notification-actions.md#risks-and-mitigations) |
| Major | Define a replacement snapshot when only one page succeeds. Add both partial-readback permutations to state verification. [Technical plan](../../funraid-notification-actions.md#technical-plan) |
| Major | Cover rejected-key and denied-write recovery independently, including precedence for mixed errors. [Detailed implementation plan](../../funraid-notification-actions.md#detailed-implementation-plan) |
| Major | Specify the writer seam, action transitions, and exact file scope. [Action transitions](../../funraid-notification-actions.md#action-transitions) · [File scope](../../funraid-notification-actions.md#file-scope) |
| Nit | Clarify gesture direction, affected GraphQL paths, per-field fallback, unchanged API-issued IDs, retry eligibility, and the release evidence. |
| Nit | Specify refresh cancellation and incremental checks. Use explicit wording for the writer default, row wrapping, and mutation request assertions. |

## Traceability

| Raw finding | Disposition |
| --- | --- |
| [Stage 5](zoom_out_report.md) · Zoom Out | No actionable findings. |
| Stage 5 · Catalyst | Keep one action through readback. Both bounded pages and totals can change. Covered in Alternatives considered. |
| [Stage 6](comprehension_report.md) · All three findings | Explicit key grants, request-wide and alias paths, title fallback, unchanged ID, and latest-success action eligibility are in Goals and scope and Technical plan. |
| [Stage 7](critic_report.md) · Design and structure | Added Alternatives considered, Risks and mitigations, and layout direction in the Archive journey. |
| Stage 7 · Style | Split failure copy by outcome and named the disposable-notice release gate in Verification evidence. |
| [Stage 8](intermediate_zoom_out_report.md) | No actionable findings. |
| [Stage 9](implementation_readiness_report.md) · IR1–IR4 | Defined partial readback, rejected-key tests and recovery, writer transitions, and exact file scope. |
| Stage 9 · IR5–IR9 | Added build and test gates, explicit cancellation, writer default, row wrapping, and mutation request checks. |
