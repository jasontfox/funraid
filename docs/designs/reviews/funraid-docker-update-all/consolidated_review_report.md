## What this proposes

Add an Update All action to the Docker list. A person reviews the eligible containers and exclusions, confirms once, then the app rechecks each reviewed target and updates containers serially, verifying every success against fresh inventory. Failures and interruptions stop or skip work under stated rules; no queue is persisted or resumed.

## How the existing system works, per this document

The current list has a server-wide Check for Updates action that refreshes cached image status, while pull to refresh only reads inventory. Updating one container already has an operation, Docker read/update grants, and WebGUI verification requirements for uncertain outcomes. The proposal reuses that operation and saved connection, but the document does not explain its exact request/acknowledgment contract.

## Traceability

| File | Blocker | Major | Nit |
| --- | --- | --- | --- |
| docs/designs/funraid-docker-update-all.md | 0 | 9 | 5 |
| docs/designs/funraid-docker-update-all-implementation-plan.md | 0 | 9 | 2 |

| Findings | Section | Resolution |
| --- | --- | --- |
| Z1 | Execution and recovery | Explain manual verification after termination |
| C1–C4 | Review before installing, Execution and recovery, Acceptance checks | Name exclusion rules, exact receipts, grant handling and fixtures |
| B1–B4 | Alternatives considered, Risks and mitigations | Explicit options and operational risks |
| S1–S5 | Review before installing, Execution and recovery, Risks and mitigations | Example, normalization, concise interruption warning and identity checks |
Implementation findings and repairs are mapped in [the readiness report](implementation_readiness_report.md).
