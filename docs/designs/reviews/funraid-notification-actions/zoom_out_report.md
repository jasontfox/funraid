# Initial Zoom Out Review

## Zoom Out

No actionable findings. The design limits the change to two notification moves and the first page of each list. It uses the existing connection, profile generation, refresh, and GraphQL handling. A post-action read must supersede older reads to prevent a stale update.

## Inventive Catalyst

**Nit.** Serializing moves through readback blocks actions on unrelated rows. A per-row lock could allow concurrent moves, at the cost of coordinating overlapping reads and count updates. See the design’s Goals and scope and Technical plan.

Keep one move at a time. Both pages and their counts can change after a single move. One shared readback simplifies reconciliation, and the release targets occasional single-notice triage.
