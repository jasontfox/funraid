# Rehearse 0.25.2 from protected main

## Problem statement

[PR 129](https://github.com/jasontfox/funraid/pull/129) moved the delivery guards to main. [PR 133](https://github.com/jasontfox/funraid/pull/133) proved enforcement. We still need to show that a real main dispatch can verify its release inputs and reuse the tested merge before moving signing access.

## Goals and non-goals

Require owner authorization for the step 7 source publication and dry rehearsal before any release write. The owner directed us to proceed to step 7 after the four trial branches were removed. This covers the following source publication and rehearsal only.

Publish the annotated v0.25.2 tag and GitHub source release from protected main commit `17aa9f9f1d41e1300655d497b06bce2b7fa457e5`. Keep this operational record on a separate branch to preserve the reviewed tree. Do not merge it during the rehearsal. Do not change the upload switch, environment, credentials, branches used for delivery or prior releases. No signing or Apple calls.

## Proposed architecture

Use the [existing delivery workflow](../internal-testflight.md). Compare the main tree to the [PR run](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/6), require two 0.25.2 marketing versions and compare the notes with the reviewed What to Test paragraph. Revalidate both original simulator jobs and the iOS 26 screenshots before publication. Require ActionButtons-Standard.png and ActionButtons-Accessibility.png in the run’s ios-26-action-buttons-6 artifact with verified digests and byte equality to the [baseline](ci-baseline-results.md). This preflight catches expired evidence before creating an immutable tag. The workflow repeats verification at dispatch to catch intervening changes. Keep the testflight environment restricted to protected develop at c6b1369.

After confirming the tag points directly to main and the public release notes match the tagged file, dispatch Internal TestFlight once on main as jasontfox. Supply the full commit, version 0.25.2, source_run 51985185019, dry_run true and an empty dry_run_id. Require successful selection and gate verification of both original jobs. Validate the dry-proof-1 artifact from the dispatch run with the [delivery verifier](../../.github/scripts/delivery.py). Require a single dry.json binding the exact commit, tag, version, tree, policy, notes, source and job references. Require zero runners and steps for both simulator jobs, upload and confirmation. Record the earliest expiry among the rehearsal and source evidence.

## Alternatives considered

Omitting the source could start fresh simulator jobs and conceal a broken link to the original PR. Test automatic selection with offline fixtures. Reuse the existing verifier to check the artifact independently of the workflow summary.

## Risks and mitigations

Test wrong owner, stale tip, lightweight and mismatched tags, empty notes and invalid source offline. Stop if the protected tip, workflow, eligible branch or evidence changes. Recheck remote state after ambiguous writes. Preserve any published tag. A changed binary requires a new version. If the rehearsal fails, keep develop as the only eligible branch and diagnose without dispatching a live run.
