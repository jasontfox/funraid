# Rehearse 0.25.2 from protected main

## Problem statement

[PR 129](https://github.com/jasontfox/funraid/pull/129) moved the delivery guards to main. [PR 133](https://github.com/jasontfox/funraid/pull/133) showed that main blocks missing, failed and outdated simulator statuses. We still need to verify a manual dispatch against main before transferring the testflight environment from develop to main.

## Goals and non-goals

The owner’s instruction to proceed with step 7 of the CI and release delivery theme after trial cleanup authorizes source publication followed by a dry rehearsal. Signing and upload remain separate owner decisions.

Publish the annotated v0.25.2 tag and GitHub source release from protected main commit `17aa9f9f1d41e1300655d497b06bce2b7fa457e5`. Keep this operational record on a separate branch to preserve the reviewed tree. Do not merge it during the rehearsal. Do not change the upload switch, environment, credentials, branches used for delivery or prior releases. No signing or Apple calls.

## Proposed architecture

1. Follow the [delivery procedure](../internal-testflight.md). Compare the main tree with the [PR run](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/6). Require both marketing versions to be 0.25.2 and the notes to match the reviewed What to Test paragraph.
2. Revalidate both original simulator jobs before publication to detect expired evidence before creating the immutable tag. Verify the artifact digest and both image SHA-256 values against the manifest. Require ActionButtons-Standard.png and ActionButtons-Accessibility.png in ios-26-action-buttons-6 to match the [baseline](ci-baseline-results.md) byte for byte.
3. Create the annotated tag after preflight. Verify it points directly to main. Publish the GitHub source release and verify the public notes match the tagged file.
4. Dispatch Internal TestFlight once on main as jasontfox. Supply the full commit, version 0.25.2, source_run 51985185019, dry_run true and an empty dry_run_id. Keep testflight restricted to protected develop at c6b1369.
5. Require successful selector and gate jobs referencing original jobs 160771592429 and 160771592450 on attempt 6. Both simulator jobs, upload and confirmation must have skipped with no runner or steps.
6. Validate the dry-proof-1 artifact with the [delivery verifier](../../.github/scripts/delivery.py). Require one dry.json matching the commit, tag, version, tree, policy, notes, source and job references. Report the earliest rehearsal or source artifact expiry in US Eastern time.

## Alternatives considered

Automatic source selection can run new simulator jobs and hide an incorrect PR reference. Keep that fallback in offline tests. A local simulation alone cannot verify GitHub’s protected ref or job conditions. A dry dispatch on develop would exercise the previous workflow revision. Choose the protected main workflow with an explicit source.

## Risks and mitigations

Test wrong owner, stale tip, lightweight and mismatched tags, empty notes and invalid source offline. Stop if the protected tip, workflow, eligible branch or evidence changes. Recheck remote state if a publication response is missing. Preserve any published tag. A binary that differs from the reviewed version requires a new version. If the rehearsal fails, keep develop as the only eligible branch and diagnose without dispatching a live run.
