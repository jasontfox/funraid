# Working from protected main

## Goal

Give contributors and agents one consistent path from a short-lived feature or hotfix to an independently authorized internal release. Reflect the verified 0.25.2 cutover. Avoid duplicated delivery instructions by linking to the operational guide. Preserve the development and test requirements in the current project.

## Decisions

Use CONTRIBUTING.md as the short entry point. Keep architecture focused on branch ownership and protection. Keep the iteration plan focused on checkpoints. Place release commands, evidence, verification and recovery in docs/internal-testflight.md. Point agents to those same rules and retain direct SSH for automated simulation and internal TestFlight for physical validation. Replace interim freeze text after verification. Mark superseded plans historical without rewriting past evidence.

Keep the mock worktree untouched. Its proposed testing guidance is pending. Use synthetic fixtures in CI and explicitly authorized servers only. No links to unmerged tooling. No permissions, app changes or release intent.

## Acceptance

An independent reader can walk through feature, hotfix, docs and failed notes scenarios, find the protected proof and recover metadata without a second upload. Verify relative links and active guidance, run normal protected checks and restore missing guidance by PR if needed.

[Internal confirmation](https://github.com/jasontfox/funraid/actions/runs/52079620270/job/161035349271) and [retirement PR 134](https://github.com/jasontfox/funraid/pull/134) establish the cutover. Explicitly exclude proposed mock guidance from this migration. Preserve the existing authorization boundaries and leave the mock owner's local edits for their own branch.

For failed notes require the same accepted Apple build ID and tagged notes, metadata alone, proof that upload did not rerun and exact readback. Explain when to use direct App Store Connect metadata editing. Unknown upload state must stop retries.

## Detailed Implementation Plan

1. In parallel, the contributor writer creates CONTRIBUTING.md and modifies README.md, ARCHITECTURE.md, AGENTS.md and docs/feature-iteration-plan.md. Cover branch origins, feature and hotfix examples, narrow docs eligibility, policy changes and one exact current-head acknowledgement, PR evidence, merge commits and safe cleanup. Create docs/designs/README.md to mark legacy plans historical. Link the active guides. Inspect pending mock guidance read-only and preserve its owner's changes separately.
2. The release writer modifies docs/internal-testflight.md. Replace the bootstrap notice with verified controls. Include tag and release checks, exact dry and live inputs, status and artifact inspection, prior attempt reconciliation, archive verification, processing and group readback, and metadata-only recovery. Keep tester receipt separate. Reconcile instructions against the actual workflow and scripts.
3. An independent tester walks four scenarios and checks links, old advice and mock overlap before opening one PR. Verify both hosted lanes because the diff goes beyond exempt prose. Require the protected publisher, merge at the reviewed head, verify remote ancestry and clean up with an exact lease. No release or configuration changes.


Expanding the architecture page alone would reduce links but bury routine instructions among API design decisions. A short contributor entry adds one link to maintain. Test the README path through all four scenarios. Fail on conflicting branch origins, stale bootstrap or direct install advice, stale dry proof used for delivery, or ambiguous upload state treated as safe to retry.

Before merge compare the mock owner's pending diff against the new guides read-only. Keep the new branch and TestFlight rules authoritative on main. Defer all mock-specific test guidance to that owner when integrating their branch. Record overlapping lines and verify no edits to their worktree. Inventory historical instructions and check index links without labeling current architecture or active designs obsolete.
