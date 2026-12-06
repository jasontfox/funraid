# Intermediate zoom-out review

Target is the full [Funraid phase 1 design](../../funraid-phase-1.md). The reviewer also read the three earlier reports and approved sources.

## M1. Keep both supported connection paths within one saved URL

**Major.** Lines 19–20, 27, 38–40, and 152. Explain that starting with either address is supported and that switching to the other requires editing the profile and reconnecting. This resolves the ambiguity using the approved scope.

## M2. Make the real-device setup reproducible

**Major.** Lines 38–40, 78, 148, and 152. Add the phone and server Tailscale prerequisites, a trusted local HTTPS setup link, the Local Network prompt, and a certificate-error recovery path. These details make the first connection test reproducible.

## M3. Use device verification to finalize status mapping

**Nit.** Lines 82–90 and 153. The design puts verification ahead of implementation checks. Use the device run to settle the parity and disk semantics and fixtures. Unrelated project scaffolding can proceed in parallel.

## M4. Define how partial GraphQL errors affect displayed fields

**Nit.** Line 90. Trace a GraphQL error path to the dashboard fields it affects before declaring any value healthy or idle. Retain successful independent fields.
