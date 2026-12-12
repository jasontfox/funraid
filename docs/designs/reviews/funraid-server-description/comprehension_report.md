# Comprehension Review

## What this proposes

Add an Identity section to Server Settings that shows the saved server’s name, description, and model, and lets users edit or clear only the description. Saving requires a complete current identity reading and a started array; conflicts require the user to acknowledge a new baseline, and uncertain writes require fresh readback before retrying. The implementation plan assigns reading, validation, guarded writes, editor state, and release verification to existing app components.

## How the existing system works, per this document

The document says the app already uses an active HTTPS server profile and API key, and that Identity can be read with `VARS:READ_ANY` independently of other Server Settings sections. It describes the planned identity read as a named `vars` query and the write as an `updateServerIdentity` mutation using the shared transport. It also says the server protects against name changes while the array is running, but the API has no atomic compare-and-set operation, so the app must verify results through readback.

## Findings

1. **Severity: Major**

   **Affected Scope:** Technical plan and implementation plan, lines 40–44 and 52–54.

   **Discrepancy Description & Rationale:** The plan depends on project-specific implementation concepts—“path-aware decoding,” “shared transport,” `FeatureLoad`, `FunraidState`, “generation,” `LabeledValueRow`, and the “shared connection form”—without defining their responsibilities or linking to their documentation. The file names help locate some implementation points, but do not explain how these concepts behave or how the proposed changes should use them. Briefly define the relevant contracts or link to documentation so an implementer unfamiliar with the app can follow the plan.

2. **Severity: Nit**

   **Affected Scope:** Failed-save recovery, line 35.

   **Discrepancy Description & Rationale:** “Show the latest identity or a stale timestamp” does not explain what the timestamp represents or how it tells the user that the displayed reading is stale. Specify its meaning and source so the intended recovery message is clear.

## Disposition

- Defined GraphQL error paths, `featureResponse`, `FeatureLoad`, the profile generation identifier, `LabeledValueRow`, and the existing Connection Settings form in the Detailed Implementation Plan. Linked the shared conventions for requests, refresh, and visual treatment.
- Clarified under Recover from a failed save that a retained reading is marked stale after a failed readback and shows when the app received it.
- The first paraphrase correctly captures the feature and save safeguards. The second identifies the shared connection behavior and distinguishes the proposed reads and writes.
