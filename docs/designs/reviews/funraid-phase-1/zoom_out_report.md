# Initial zoom-out review

Target is the full [Funraid phase 1 design](../../funraid-phase-1.md). The zoom-out and inventive catalyst reviewers completed their assigned reads.

## Z1. Clarify the effect of saving one URL

**Major.** Lines 19–20, 27, 38, and 152 describe both Tailscale and direct LAN. A user can save one address. Test cases move between routes, but the design leaves the required address edit implicit. Say that a person chooses either address and edits the saved connection to use the other path.

## Z2. Confirm the API contract before locking down mapping

**Nit.** Lines 124–148 name the files and test cases while the parity and disk contracts still need verification. Keep the first device test in front of work that depends on those fields, and use its results to firm up the mapping and fixtures.

## Inventive catalyst

No false compromise detected.
