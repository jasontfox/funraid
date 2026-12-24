# Action buttons review

## Intent check

### What this proposes

Give existing commands a shared, more visible button style across Funraid while keeping navigation and other non-command controls native. On Docker detail screens, order the eligible actions as Update, any required WebGUI check, Start, Open Web UI, then Stop; include the container’s displayed name in Update and Stop. Preserve existing eligibility rules, operations, permissions, confirmations, and iOS 26 support, while leaving Update All and detail-screen checks for later increments.

### How the existing system works, per this document

The app already decides which Docker actions are available based on container state and connection or inventory status. If an update was sent but its result could not be verified, the app blocks further updates until the user checks the result in Unraid’s WebGUI and acknowledges it in Funraid; that acknowledgment does not itself check registries or install an image. Commands already have callbacks and existing pending, activity-sheet, and result behavior that the presentation change should preserve.

| File | Blocker | Major | Nit |
| --- | --- | --- | --- |
| docs/designs/funraid-action-buttons.md | 0 | 5 | 7 |
| docs/designs/funraid-action-buttons-implementation-plan.md | 0 | 8 | 4 |

## Traceability

| Findings | Section | Resolution |
| --- | --- | --- |
| C1, C2 | What people see, Trade-offs and checks | 97a5280 separates acknowledgment and links and names runtimes |
| C3, C4 | What people see | 9923245 explains states, verification and actor |
| C5, C6, C7 | What people see, Trade-offs and checks | 8e0824e defines current inventory, names and VM observations |
| S1, S2 | Why change the controls? | a9b6e42 specifies appearance and limits the behavior claim |
| S3, S4, S5 | Why change the controls?, What people see, Interaction and accessibility | f415b89 bounds error recovery and grounds the design in the visible Docker control |

The feature document contains no implementation section. Stage 9 reviews the separate implementation plan.
See [implementation readiness](implementation_readiness_report.md) for mapping R1–R3, D1–D3 and P1–P6 to the plan fixes. No open findings.
