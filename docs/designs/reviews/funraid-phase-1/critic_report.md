# Feature design critique

Target is lines 1–117 of the [Funraid phase 1 design](../../funraid-phase-1.md). The design critic, structure, and style reviewers completed their assigned reads.

## D1. State the Keychain storage decision in the architecture

**Major.** Lines 74–78 and 109–114. The architecture refers to a profile associated with a Keychain key and promises atomic replacement. Spell out how the address and key are committed together. The detailed plan already chooses one Keychain item for both on line 134, so mirror that decision in the architecture.

## D2. Collect the concrete risks and mitigations

**Major.** Lines 92–116. Failure handling and security requirements appear under separate headings. The feature specification rubric calls for an explicit risks section. Collect the design’s relevant API uncertainty, stale data, credential handling, and single-server limits beside their mitigations.

## D3. Separate large text and VoiceOver checks

**Nit.** Line 72. Specify readable text at large Dynamic Type sizes and separately require meaningful VoiceOver labels.

## D4. Define when to trust partial data

**Nit.** Line 90. Replace the broad direction to display trustworthy values with an explicit mapping from a GraphQL error path to the affected dashboard fields.

## D5. Define where stale status is visible

**Nit.** Line 96. Specify a visible stale label and last successful refresh time alongside the retained reading.

## D6. Explain the iOS 18 alternative plainly

**Nit.** Line 110. Replace the vague reference to older SwiftUI behavior with the concrete cost of an additional compatibility target and smoke test.
