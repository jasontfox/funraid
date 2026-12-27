# Verify one passing simulator job from a failed PR run

## Decision

Keep full retries in production. Add an offline evaluator that can answer whether an owner reopening an unchanged PR could safely request only the missing simulator. In PR #137 each of the first two attempts lost a different hosted Mac before assignment. The passing artifacts from those attempts later became inaccessible. A native rerun cannot reliably preserve them. A distinct first-attempt run could preserve the original proof and save two starts in this example. It cannot guarantee capacity or savings. Retain parallel checks on healthy PRs because serial suites delay them.

## Eligibility

Apply the trust contract in the CI runner reliability decision at ad67620, reviewed against the identical CI files on main at c8f4695. Require exactly two ordered first attempts for one owner PR into main. Bind repository, workflow, actors, PR, branch, current base and head independently. Require one owner close and reopen after the matching protected failure, no earlier success or competing work, complete history and unique event attribution. Decline uncertain associations. Verify each logged checkout against its own ordered parents and tree and the latest against the current merge ref. Allow different merge commits with identical inputs and tree. Policy edits require normal fresh checks and owner review.

Keep the first run failed. Verify that it requested both lanes fresh, exactly one was never assigned and only that absence failed coverage. Require the canonical Actions check, exact failure annotation and no runner or steps. An acquired cancellation or assertion failure remains visible and disqualifies recovery. Both delivery jobs must have skipped. Independently verify the assigned peer’s checkout, steps, toolchain, complete inventory, original upload receipts and archive bytes. Require the targeted cases and both screenshots for iOS 26. Apply actual expiry capped at 30 days for evidence and seven days for images.

## Outcomes and limits

An invalid current candidate blocks. Before selection, incomplete source evidence means two fresh checks. Otherwise identify the one eligible original job. After selection, any loss or mismatch blocks. Require an unexecuted skip on the retained lane and complete fresh proof on the other. Reconstruct the pair independently at publication, including a successful gate, skipped delivery and a final reread. Ignore superseded completions. Report both original run, attempt and job identities with direct links only for a verified pair. A second miss ends recovery.

Use synthetic records in both lane orders and mutate every boundary above. Require zero false approvals and unchanged general reuse and delivery behavior. No workflow consumes these results. Live access, attribution, timing and exclusion of stale merges remain unproven. No status writes, dispatches, signing or uploads are authorized by a verdict.
