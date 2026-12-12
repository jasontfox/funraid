# Critic Review

## Design and structure

- **Major.** The design selected bounded pages, serialized moves, native gestures, and readback without evaluating viable alternatives. Added **Alternatives considered** with concrete trade-offs for visible buttons, local reconciliation, and parallel moves. The earlier Notifications design covers trade-offs for read-only access. [Feature design](../../funraid-notification-actions.md#alternatives-considered)
- **Major.** The technical plan covered failures across several paragraphs without identifying the risks and mitigations together. Added a peer section for authorization, ambiguous writes, profile replacement, and first-page limits. Moved live verification evidence to its own section. [Feature design](../../funraid-notification-actions.md#risks-and-mitigations)
- **Nit.** The archive gesture was described as a right swipe without qualifying the layout direction. The journey now specifies a right swipe in left-to-right layouts and a left swipe in right-to-left layouts. [Feature design](../../funraid-notification-actions.md#archive-an-unread-notification)

## Style

- **Nit.** The recovery paragraph combined several failure cases and left the alert content vague. Split the cases and stated what users learn from each. [Feature design](../../funraid-notification-actions.md#recover-from-a-failed-action)
- **Nit.** The successful-write fixture was described as a priority, leaving the release gate unclear. The design now requires the disposable-notification round trip and separate scoped-key provisioning evidence before release. [Feature design](../../funraid-notification-actions.md#verification-evidence)
