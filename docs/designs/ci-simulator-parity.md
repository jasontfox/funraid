# Move the iOS 26 simulator into Internal TestFlight

## Why compare the jobs first

The [shadow trials](https://github.com/jasontfox/funraid/pull/109) showed that both simulator results can be checked independently. Two workflows still finish at different times. A single run can make the later develop pilot gate depend on both jobs and bind them to one attempt. Moving the compatibility job risks losing targeted assertions, image exports or the full suite after a targeted failure. Measure parity before retiring the original trigger.

This is the first part of the develop pilot. Keep all PR tests unconditional, including the current iOS 27 job. Keep develop pushes and dispatches on their existing iOS 27 path during this move. No release, signing, upload, reuse, required check or environment change is authorized here.

## One PR with two checkpoints

1. On a reviewed head run both the [standalone job](../../.github/workflows/ios-26-tests.yml) and its copy inside [Internal TestFlight](../../.github/workflows/internal-testflight.yml) on the same develop PR merge. Give the copy a distinct job key and display name. Limit it to PRs. Copy all steps and the job environment exactly. Keep the iOS 27 job independent. Require all three hosted jobs and verify their [evidence](ci-evidence.md) independently. Record the exact head, base, merge, tree, attempts, durations and proof links before the next push.
2. Only after parity, retire the standalone workflow in the same PR. Preserve its exact file in Git at [the reviewed baseline](https://github.com/jasontfox/funraid/blob/0e3b539af1c2b54b17965d63448101987e5c5854/.github/workflows/ios-26-tests.yml). Remove trial-only support. Renew the owner acknowledgement and require both integrated jobs on the new merge. Check for any standalone run GitHub may still schedule from the old base. Confirm the duplicate trigger is gone on the first unchanged-policy sync after promotion.

## Evidence and controls

The [verifier](../../.github/scripts/verify_evidence.py) normally maps each lane to one workflow. At the first checkpoint use a separate explicit comparison mode for the copy. Bind each proof to its actual workflow ID, path, job key, display name and PR event. Never let a manifest select its own verifier. The 26 jobs must agree on checkout, tree, policy, fixtures, Xcode, SDK, simulator device and runtime build, selectors, all 50 targeted and 221 full case IDs and outcomes and both screenshot names and byte digests. Compare recorded image versions and investigate drift. Durations, job IDs, runner instances and archive packaging may differ. Stop on any unexplained difference or missing proof.

In the final revision bind both lanes to Internal TestFlight. Update the [observer](ci-shadow.md) to verify both results independently for PR completions, only 27 for develop pushes, and both prior sources for manual comparisons. Retain historical verification of the original lane through the old revision. Policy changes always require fresh coverage. The observer on the earlier main revision should reject policy drift until promotion. No candidate proof authorizes reuse. A partial rerun cannot carry forward a successful job from another attempt. If capacity fails before execution, inspect every job and rerun the complete affected PR workflow only after ruling out test failures. Do not retry assertions.

## Alternatives and recovery

Keeping separate triggers would require correlating two run histories and partial retries for every selection. Switching immediately would lose the same-tree control. Temporary duplication costs one additional Mac job on the comparison head. Keep the original trigger if comparison fails. After integration, revert the whole PR through develop and promote the verified revert to restore the previous mappings and workflow together.

Promote the verified change to protected main through a non-delivering release branch and reconcile to develop. Require matching landed trees and two successful fresh results on reconciliation. Leave reuse, dispatch intent, delivery history changes and the ordinary 0.25.1 feature for subsequent reviewed changes.
