# Implementation readiness review

Target is lines 118–157 of the [Funraid phase 1 design](../../funraid-phase-1.md). The readiness, codebase details, and style reviewers completed their assigned reads.

## R1. Record the dashboard operation after the first device test

**Major.** Lines 133 and 153. The file list calls for a named GraphQL operation and response decoder. The device test is meant to establish the contract. Record the operation name and selections, response fields, and the smallest working read permissions before settling the decoder.

## R2. Define disk-state and degradation mapping

**Major.** Lines 135, 146, and 153. Use WebGUI comparisons and captured responses to specify how the relevant array and disk states map to warning labels, slot details, and missing or disabled counts. Include cases where the API omits an affected slot.

## R3. Distinguish actual parity checks from rebuilds and syncs

**Major.** Lines 135, 146, and 153. The tagged parity calculation can report running or paused for resync activity. Verify operation identifiers against the WebGUI. Give running checks, paused checks, rebuilds, and unknown signals distinct expected results. Use an unavailable parity status when the evidence is ambiguous.

## R4. Turn test categories into observable outcomes

**Major.** Lines 145–147. For partial GraphQL data, name successful fields that stay visible and failed fields that become unavailable. Specify that a delayed response from an old profile is discarded. Verify that an unsuccessful profile replacement preserves the saved connection.

## R5. Name the actions shown for request failures

**Nit.** Line 133. Describe what the UI offers for each failure, including Retry, Edit Connection, and certificate or permission guidance.

## R6. Clarify what is editable after a setup error

**Nit.** Line 137. Say that the address and key fields stay editable while the validation message is shown.

## R7. Keep drafting provenance outside the implementation steps

**Nit.** Line 157. Separate the EGM provenance footer from implementation content.
