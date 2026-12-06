# Funraid phase 1 Goldfish design review

The five review stages covered the [phase 1 design](../../funraid-phase-1.md). The feature specification is on lines 1–117 and the implementation plan is on lines 118–157. All ten reviewer assignments completed.

## Result

Project scaffolding can proceed. The first real-iPhone connection test needs reproducible setup instructions, and its Unraid 7.4.0 results should determine the final dashboard query, permissions, and status mapping. The reviewers reported major and minor findings. The device test and app build remain implementation work.

## Prioritized findings

### A1. Turn the device test into an API contract

**Major.** Lines 29–32, 82–90, 133–135, 146, and 153. Use the first successful Unraid 7.4.0 run to record the exact GraphQL operation and response shape, the smallest read-only key permissions, and a mapping from returned states to dashboard labels. Compare the result with the WebGUI. Verify how missing and disabled disks are counted and when their slots disappear. Confirm which signal distinguishes a parity check from a rebuild or parity sync. Record an unavailable label for ambiguous values and capture sanitized fixtures for the resolved cases. Keep this evidence in front of implementation that depends on the decoder.

### A2. Explain how to connect and how to switch the one saved address

**Major.** Lines 19–20, 27, 36–40, 78, 148, and 152–155. Document Tailscale setup on the phone and Unraid, where to copy the full HTTPS URL, and how to configure a trusted LAN HTTPS address. Describe the iOS Local Network prompt and how to correct certificate trust or hostname errors. Say explicitly that switching between the two routes means editing the single saved URL, supplying a key for a changed HTTPS origin, and reconnecting.

### A3. State the Keychain rule in the architecture section

**Major.** Lines 74–78, 109–114, and 134. The detailed plan puts the URL and key in one device-only Keychain item. Use the same wording in the architecture and state that a failed connection test or Keychain update preserves the existing profile.

### A4. Specify what the tests must show

**Major.** Lines 90, 94–96, and 145–147. Define how a GraphQL error path makes only its affected fields unavailable while independent successful fields stay visible. Write test expectations for failed refresh, successful partial refresh, and first load without a previous reading. Verify that a response from a replaced profile is discarded and that an unsuccessful edit preserves the prior profile.

### A5. Collect the risks beside their mitigations

**Major.** Lines 92–116. Add a short risks section for API uncertainty, stale readings, credential handling, and the single-server limit. Point to the device verification, dashboard freshness rules, and origin-bound credential behavior already in the design.

### A6. Clarify a few UI and verification terms

**Nit.** Lines 72, 96, 110, 133, 137, and 157. Describe large-text legibility and VoiceOver separately. Specify where to show the stale label and timestamp. Explain the iOS 18 alternative in terms of compatibility testing. Name the action offered for each setup error and say which fields stay editable. Keep the provenance footer separate from the implementation steps.

## Traceability

| Action | Stage findings |
| --- | --- |
| A1 | Z2, M3, R1, R2, R3 |
| A2 | Z1, C1, C2, M1, M2 |
| A3 | D1 |
| A4 | D4, M4, R4 |
| A5 | D2 |
| A6 | D3, D5, D6, R5, R6, R7 |

## Stage reports

| Stage | Report |
| --- | --- |
| Initial zoom out | [Zoom-out report](zoom_out_report.md) |
| Comprehension | [Comprehension report](comprehension_report.md) |
| Design critique | [Critic report](critic_report.md) |
| Intermediate zoom out | [Intermediate zoom-out report](intermediate_zoom_out_report.md) |
| Implementation readiness | [Readiness report](implementation_readiness_report.md) |
