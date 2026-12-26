# Move the iOS 26 simulator into Internal TestFlight

## Why compare the jobs first

The [shadow trials](https://github.com/jasontfox/funraid/pull/109) showed that both simulator results can be checked independently. Two workflows still finish at different times. A single run can make the later develop pilot gate depend on both jobs and bind them to one attempt. Moving the compatibility job risks losing targeted assertions, image exports or the full suite after a targeted failure. Measure parity before retiring the original trigger.

## Goals and non-goals

The develop pilot will test whether a reviewed PR can supply both simulator proofs to a later release of the same Git tree. Its future gate will block delivery unless both proofs verify. The full pilot requires separately authorized delivery to internal TestFlight and a successful sync to develop. Compare the tree at each stage against the original app PR. Integration, tagging, promotion and sync must consume no additional simulator jobs when the trees match.

This change only moves the compatibility job. Keep all PR tests unconditional, including the current iOS 27 job. Keep develop pushes and dispatches on their existing iOS 27 path during this move. No release, signing, upload, reuse, required check or environment change is authorized here.

## Proposed architecture

The owner checks both checkpoints manually. Branch protections stay unchanged.

This PR changes policy. For every pushed head, repository owner jasontfox must include exactly one line `CI policy reviewed: <sha>` in the PR body, replacing the placeholder with the full lowercase 40-character current head. Update that line on every push and recheck it before merge.

1. On a reviewed head run both the [standalone job](https://github.com/jasontfox/funraid/blob/0e3b539af1c2b54b17965d63448101987e5c5854/.github/workflows/ios-26-tests.yml) and its copy inside [Internal TestFlight](../../.github/workflows/internal-testflight.yml) on the same develop PR merge. Give the copy a distinct job key and display name. Limit it to PRs. Copy all steps and the job environment exactly. Keep the iOS 27 job independent. Require all three hosted jobs and verify their [evidence](ci-evidence.md) independently. Record the exact head, base, merge, tree, attempts, durations and proof links before the next push.
2. Only after parity, retire the standalone workflow in the same PR. Preserve its exact file in Git at [the reviewed baseline](https://github.com/jasontfox/funraid/blob/0e3b539af1c2b54b17965d63448101987e5c5854/.github/workflows/ios-26-tests.yml). Remove trial-only support. Renew the owner acknowledgement and require both integrated jobs on the new merge. Check for any standalone run GitHub may still schedule from the old base. Confirm the duplicate trigger is gone on the first unchanged-policy sync after promotion.

### Checkpoint decisions

For each checkpoint resolve the live PR merge with ordered parents matching the current develop base and reviewed head. For each required workflow select the latest pull_request run for this PR and head by creation time then run ID. Require its latest attempt, exact merge checkout and successful proofs. Re-read all identities before advancing. For historical comparisons retain the [observer search](ci-shadow.md) for the newest independently verified matching result per lane available before the current run or manual observation.

- Checkpoint 1 passes when all three jobs verify for the comparison merge and the two 26 results agree on every required field below. Record that decision before changing the PR.
- Checkpoint 2 passes when both integrated jobs verify for the final head’s merge. Record that result separately and check the current acknowledgement before merging.
- A missing proof, mismatch or stale identity blocks the corresponding transition.

## Evidence and controls

The [verifier](../../.github/scripts/verify_evidence.py) normally maps each lane to one workflow. At the first checkpoint use a separate explicit comparison mode for the copy. Bind each proof to its actual workflow ID, path, job key, display name and PR event. Never let a manifest select its own verifier.

The two iOS 26 jobs must agree on checkout, tree, policy, fixtures, Xcode, SDK, simulator device and runtime build, selectors, all 50 targeted and 221 full case IDs and outcomes and both screenshot names and byte digests. The runner image label and version must also match.

Stop on any mismatch, including image drift. Durations, job IDs, runner instances and archive packaging may differ. Stop on any unexplained difference or missing proof.

In the final revision bind both lanes to Internal TestFlight. Update the [observer](ci-shadow.md) to verify both results independently for PR completions, only 27 for develop pushes, and one prior result per OS for manual comparisons. Retain historical verification of the original lane through the old revision. Policy changes require new hosted tests for both lanes. The observer on the earlier main revision should reject policy drift until promotion. No candidate proof authorizes reuse.

A partial rerun cannot carry forward a successful job from another attempt. If capacity fails before execution, inspect every job and rerun the complete affected PR workflow only after ruling out test failures. Do not retry assertions.

## Risks and mitigations

GitHub can include the skipped compatibility job in dispatch history. Teach the existing rerun guard to accept only that specific new skipped job alongside the existing names, with no runner or executed steps. Preserve upload uncertainty checks. Test this offline. Keep simulator permissions read-only. The comparison needs no environment access.

## Alternatives and recovery

Keeping separate triggers would require checking both workflows and their rerun histories for each PR. Switching immediately would prevent a direct comparison on identical code. Temporary duplication costs one additional Mac job on the comparison head. Keep the original trigger if comparison fails. After integration, revert the whole PR through develop and promote the verified revert to restore the previous mappings and workflow together.

## Promotion and reconciliation

Record the final PR test merge tree SHA after the second checkpoint. After merging into develop, promote by creating release/ci-simulator-parity at the verified develop merge and merging that branch through a PR into protected main. Never tag, publish a release or dispatch delivery for this branch. Immediately open a sync PR from main back to develop. Require its merge tree to equal that recorded second-checkpoint tree, including every policy file. List all Actions runs for that PR head and event. Confirm one Internal TestFlight run with both simulator jobs and zero iOS 26 tests workflow runs before merging. Before merging the sync PR, verify fresh iOS 26 and 27 results from that PR. Check the tree of each merged commit against the recorded SHA. Leave reuse, dispatch intent, expanded live dispatch history checks and the 0.25.1 System Log VoiceOver fix for subsequent reviewed changes.

## Detailed Implementation Plan

### Comparison head

Work in parallel on these file boundaries. Combine all three changes before opening the PR. Leave the original workflow untouched at this checkpoint.

1. The workflow builder copies the complete test job into .github/workflows/internal-testflight.yml under key test26. Name it Integrated iOS 26 simulator tests. Add a job condition limiting execution to pull_request. Keep all steps, job environment, permissions and artifact names unchanged. Keep the upload job and dependencies unchanged. In .github/scripts/testflight-rerun.py admit this additional name only when completed and skipped with runner_id null or zero and empty steps. Preserve the existing validation of run, SHA, duplicates, upload and partial histories.
2. The evidence builder edits .github/scripts/evidence.py, .github/scripts/record_evidence.py and .github/scripts/verify_evidence.py. Add keyword integrated26 default false to validate, verify, verify_run and verify_job and a verifier CLI flag --integrated26. True is valid only for lane 26 and requires workflow 456963401, path .github/workflows/internal-testflight.yml, job test26, display name Integrated iOS 26 simulator tests and PR event. Pass that mode from the recorder only when GITHUB_JOB is test26. Preserve the default standalone mapping and every other check. Use no shared mutable overrides.
3. The tester creates .github/scripts/test_evidence_parity.py using the existing test_evidence_verifier.Fixture and unittest mocks for testflight-rerun.py loaded by file path. Check the two valid layouts and reject crossed job, path, workflow, event, attempt and artifact identities. Test the new skipped job with existing history and reject executed, incomplete, unexpected or duplicate jobs, malformed steps and possible upload. Check copied steps by direct text comparison against the standalone workflow.

Run python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py' on Linux and via direct SSH to macbook in a disposable checkout of the pushed SHA. Run actionlint on changed workflows. Require exit zero. Record the exact test count, head and tree. Use the [collection procedure](ci-evidence-results.md) in three private directories, one per job. Supply --integrated26 only for the new 26 proof. Use the same Internal TestFlight run and attempt for both integrated results, downloading each job log separately. Compare the two verified 26 manifests using the fields above, including the runner image label and version. Require exact agreement before proceeding. Record each run, attempt, job, artifact, duration and comparison in the PR body.

### Final head after verified parity

Keep the PR open and the base fixed. Prepare changes to the following files in parallel without intermediate PR pushes. Commit and push one coherent revision after local checks.

1. The workflow builder removes .github/workflows/ios-26-tests.yml and removes iOS 26 tests from the workflow_run list in .github/workflows/ci-shadow.yml. Keep the integrated job unchanged.
2. The evidence builder removes the comparison mode and CLI flag from the three evidence files. Make the integrated identity mandatory for 26 using the existing per-lane mappings plus a job key mapping. Keep 27 on job test. Update .github/scripts/test_evidence.py and .github/scripts/test_evidence_verifier.py fixture keys. The original job must now fail. The tester updates test_evidence_parity.py for the final contract and compares steps with the baseline Git blob offline outside CI, so shallow checkouts need no old objects.
3. The observer builder updates .github/scripts/ci_shadow.py and .github/scripts/test_evidence_shadow.py. Remove the reverse one-lane workflow lookup. Validate completion against the Internal TestFlight ID and path. Resolve a PR once and verify both current proofs into a dictionary keyed by lane before looking for sources. Compare each against its own prior result. Preserve 27-only pushes and both manual comparisons with no current result. Recheck latest run, attempt and target after both comparisons. Reject the run on missing, carried or invalid current proof. Exercise distinct job IDs, one-lane mismatch, missing proof, stale attempt, changed base, push and manual observations. Update .github/scripts/test_evidence_shadow_proof.py only for fixture identities if necessary.

4. The workflow builder adds a dated supersession note to docs/designs/ci-shadow.md and docs/designs/ci-evidence-results.md. Preserve historical records. Specify workflow 456963401 at .github/workflows/internal-testflight.yml, both job names and keys, two current PR proofs, 27 only for pushes and two historical sources for manual comparisons. Explain that both PR lanes now use the same run and attempt.

Repeat the offline checks before the final hosted comparison. Verify each job from the same successful attempt without the trial flag. Renew the acknowledgement and recheck refs and proofs before merging. Record results on the PR, follow the promotion and reconciliation checks above and clean up verified merged branches. Do not dispatch delivery.
