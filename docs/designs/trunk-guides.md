# Working from protected main

## Goal

Give contributors and agents one consistent path from a short-lived feature or hotfix to an independently authorized internal release. Reflect the verified 0.25.2 cutover. Avoid duplicated delivery instructions by linking to the operational guide. Preserve the development and test requirements in the current project.

## Decisions

Use CONTRIBUTING.md as the short entry point. Keep architecture focused on branch ownership and protection. Keep the iteration plan focused on checkpoints. Place release commands, evidence, verification and recovery in docs/internal-testflight.md. Point agents to those same rules and retain direct SSH for automated simulation and internal TestFlight for physical validation. Replace interim freeze text after verification. Mark superseded plans historical without rewriting past evidence.

Keep the mock worktree untouched. Its proposed testing guidance is pending. Use synthetic fixtures in CI and explicitly authorized servers only. No links to unmerged tooling. No permissions, app changes or release intent.

## Acceptance

An independent reader can walk through feature, hotfix, docs and failed notes scenarios, find the protected proof and recover metadata without a second upload. Verify relative links and active guidance, run normal protected checks and restore missing guidance by PR if needed.
