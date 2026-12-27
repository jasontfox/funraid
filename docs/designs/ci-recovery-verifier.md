# Verify one passing simulator job from a failed PR run

## Problem statement

In PR #137 each of the first two attempts lost a different hosted Mac before assignment. The passing artifacts from those attempts later became inaccessible. Repeating both simulator suites consumed four Mac starts.

## Goals and non-goals

Determine offline whether an owner reopening an unchanged PR could safely request only the missing simulator. A distinct run could save two starts in this example. Keep full retries in production. Leave signing, delivery, successful history and all workflows unchanged.

## Alternatives considered

A native rerun risks losing the first attempt’s evidence. Serial suites add about eight minutes on healthy PRs. A live observer needs token permissions and real event attribution that we have yet to establish. Start with injected records so we can test negative cases without provisioning Macs or changing permissions. Relaxing the shared success requirement could admit failed runs to delivery, so isolate the new decision.

## Proposed architecture

A read-only fixture reader supplies GitHub run and attempt records, PR timelines, statuses, checks, annotations, jobs, logs, original archives and Git objects. The PR evaluator applies the trust contract from the CI runner reliability decision at ad67620. CI files match main at c8f4695. The evaluator derives the source from history and passes only a validated run and its successful job to shared archive checks.

1. Require exactly two ordered first attempts for one owner PR into main. Bind repository, workflow, actors, PR, branch, current base and head independently.
2. Read complete run, status and PR event histories. Require one owner close and reopen after the matching protected failure, no earlier success or competing work and a unique link from reopen to the current run.
3. Verify each logged checkout against its own ordered parents and tree. Match the current checkout to the live merge ref. Allow different merge commits with identical inputs and tree. Policy edits require normal fresh checks and owner review.
4. Keep the first run failed. Verify that it requested both lanes fresh, exactly one was never assigned and only that absence failed coverage. Require the canonical Actions check, exact failure annotation and no runner or steps. Both delivery jobs must have skipped.
5. Verify the assigned peer’s checkout, steps, toolchain, complete inventory, original upload receipts and archive bytes. Require the targeted cases and both screenshots for iOS 26. Apply actual expiry capped at 30 days for evidence and seven days for images.

## Outcomes

The evaluator returns a verdict, reason, candidate identity and original job references. Invalid current candidates block. Before selection, incomplete source proof requires two fresh checks. Otherwise retain the one eligible job. After selection, any loss or mismatch blocks. Require the retained job to have skipped with no runner or steps and the other to have run fresh. Reconstruct both proofs independently at publication, including a successful gate, skipped delivery and a final reread. Ignore superseded completions. Report both original run, attempt and job identities with direct links only for a verified pair.

## Risks and mitigations

An acquired cancellation or assertion failure remains visible and disqualifies recovery. A second miss ends recovery. Reject ambiguous associations, forged links and truncated history. Limit archive sizes as in existing verification and examine at most one predecessor to avoid unbounded downloads. Exercise both lane orders and mutate every boundary above. Require zero false approvals in the fixture matrix. Offline tests cannot establish live access, attribution, savings or exclusion of stale merges. No verdict can authorize a status write, dispatch, signing or upload.

## Detailed implementation plan

Use the evaluator contract under “Interface between PRs” and regression matrix in docs/designs/ci-runner-reliability-implementation-plan.md and the numbered trust contract in docs/designs/ci-runner-reliability.md from Git revision ad67620540cc718c3ffcfd0c0d066fda9a14cf65. Retrieve both with git show. No new packages, workflow edits or deletions.

### 1. Share archive checks

The archive builder extracts the body of verify after verify_run into a private job verifier in .github/scripts/verify_evidence.py. Preserve the existing verify return tuple and all public run checks. In .github/scripts/shadow_proof.py add recovery_proof(run, lane, commit, jobs, artifacts, log, archives, now, *, base, head, current_merge). Check both commit and current_merge against the supplied ordered base and head and equal trees. Require the run head to match. Reject policy differences against base or trusted HEAD. Never pass a reviewed override. Accept the original job and artifact lists, successful job log bytes and ZIP bytes keyed by integer artifact ID. Use a private temporary directory and existing size bounds, record formats and job verification. Return the existing proof dictionary plus artifacts keyed by name with id and digest, and expires_at as UTC text capped by each creation time plus retention. Reject at equality. Run existing verifier and shadow proof tests before integration.

### 2. Evaluate and test in parallel

The evaluator builder creates `.github/scripts/pr_recovery.py`. The independent tester creates `.github/scripts/test_evidence_recovery.py` in parallel. Use `evaluate(current_id, attempt, phase, reader, proposed=None)`. Calling `reader()` returns a new dictionary with these fields.

- `now` is a UTC datetime. `pr` is a GitHub pull request record. `main` and `merge` are the current branch and PR merge reference SHAs. `checkout` is the selector's actual checkout SHA.
- `runs` lists workflow runs for the head in chronological order. `timeline` and `statuses` contain PR events and head statuses. Require an independently resolved `run_id` on the reopen event. Reject conflicting PR associations. When either run has empty associations, require `pulls` to contain the complete branch history with exactly one PR matching the branch and head. Verify both selector checkouts against the same ordered parents and tree, using the active selector checkout during selection. Missing attribution disables retention.
- `pulls` is the complete list of GitHub PR records from GET /repos/jasontfox/funraid/pulls with state=all and head=jasontfox:<branch>. The completeness guarantee includes every page of this query. Match head.ref and head.sha to both runs. Require the sole matching record to equal `pr`, including number, repositories and base. Apply this rule to both runs when either association is empty.
- `publisher` is the protected run (workflow 468547338 on main, ci-shadow.yml) with the triggering source record under `workflow_run`. Match the failure status URL to that publisher.
- `by_run` maps integer run IDs to dictionaries containing the GitHub attempt record under `attempt`, lists of `jobs` and `artifacts`, `logs` keyed by job ID, `archives` keyed by artifact ID, and `checks` and `annotations` keyed by check ID. Logs and archives are bytes.
- Require `complete=True` on the snapshot as the transport guarantee for all pages. These fixture extensions require separate live validation.

Use local Git objects, `verify_evidence.merge_parents`, `evidence.identity`, `evidence.same_policy` and `publisher.workflow_blob`. Build synthetic commits with `git commit-tree` without moving refs. Validate the current PR and latest attempt before source eligibility. A reviewed policy change requires fresh checks. An unreviewed change blocks.

Verify the original selector’s checkout and both fresh summaries against the output of ci_gate and ci_shadow. Require the failed coverage step to report only the unassigned job as rejected. Match the exact annotation and optional capacity notice from runner-replay.md at the pinned revision. Validate six canonical source job names and unique IDs. Verify the failed run’s peer through recovery_proof without modifying its conclusion.

| Phase | Required current evidence |
| --- | --- |
| select | The run is in progress. Its checkout matches the merge ref. The selector can still be running. |
| compare | Apply selection rules to a completed ordinary run with a successful selector. Report potential retention only. |
| gate | Require a successful selector, skipped retained job, verified fresh peer and running gate. Delivery may still be absent. |
| publish | Require completed success, skipped delivery jobs and unique FUNRAID_PROOF and FUNRAID_MERGE lines matching the chosen pair. Use recover.run.attempt.job for the retained lane and fresh for its peer. |

Gate and publish require `proposed` as `(lane, run_id, attempt, job_id)` with integer IDs. Repeat the full read and validation before returning a positive verdict. Reject changed inputs except advancing time.

Return JSON fields `verdict, reason, pr, base, head, tree, source_merge, current_merge, retained, origins, links`. Use decimal run.attempt.job strings and canonical job URLs keyed by lane. Use null for unknown identities and empty maps on rejection. Never expose exception text.

| Condition | Verdict | Reason |
| --- | --- | --- |
| Invalid current candidate, phase or IDs | block | invalid_current |
| Proven newer run supersedes publish event | ignore | superseded |
| Source unavailable before selection | fresh | unavailable |
| Invalid proposal or mismatch after selection | block | mismatch |
| Eligible original peer | retain | eligible |
| Independently verified pair | verified | pair_verified |

### 3. Acceptance

The tester runs `python3 -B -m unittest discover -v -s .github/scripts -p 'test_evidence*.py'`. In a disposable clone containing the pinned revision, require 11 controls, 76 passing replay cases, 36 timing rows and eight sensitivity points. Run both recipes from the root.

```bash
set -eo pipefail
for recipe in runner-replay runner-timing; do
  git show "ad67620:docs/designs/$recipe.md" |
    sed -n '/^```python$/,/^```$/p' | sed '1d;$d' |
    PYTHONPATH=.github/scripts python3 -B -
done
```

Cover both #137 orders with distinct synthetic runs, clean and missing pairs, each trust-contract mutation, duplicate receipts, forged links, missing runners, expiry during reread and supersession. Assert verdicts, direct identities and unchanged failed records. Prepare incomplete-page and denied-read cases for observation. Require zero false approvals in these cases, a clean `git diff --check` and unchanged workflows. The coordinator checks the remote head and requests owner review before merge. Existing protected checks must verify both lanes fresh.
