# Implementation readiness · c5f1d01

| Source | Severity | Section | Finding and response in c7912cb |
| --- | --- | --- | --- |
| R1 | Major | Build the shared control | Specify progress semantics. The live transition announces the busy label once. |
| R2 | Major | Migrate independently | State which name to use. Use the existing displayed name and fallback. |
| R3, D2 | Major | Verify before merging | Give a concrete layout harness and smoke tests. Use a hosted XCTest case, fixture procedures and visual checks. |
| D1 | Major | Detailed Implementation Plan | Bound file operations and ownership. The listed assignments form the allowlist and project edits are sequential. |
| D3 | Major | Deliver from a verified tag | Specify input and validation test ownership. Delivery tests the workflow step in temporary Git repositories. |
| P1, P2 | Major | Verify before merging, Deliver from a verified tag | Break dense instructions into ordered checks. |
| P3, P4, P5 | Nit | Verify before merging, Build the shared control, Migrate independently | Name VM observations, opacity and array symbols. |
The style recheck raised P6 (nit) on primary and secondary fill versus foreground. The revised text names both layers. Fresh reviewers confirmed the fixes to R1–R3, D1–D3 and P1–P6. No unresolved findings.
