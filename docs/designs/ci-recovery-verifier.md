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

An acquired cancellation or assertion failure remains visible and disqualifies recovery. A second miss ends recovery. Reject ambiguous associations, forged links and truncated history. Limit archive sizes as in existing verification and examine at most one predecessor to avoid unbounded downloads. Exercise both lane orders and mutate every boundary above. Require zero false approvals. Offline tests cannot establish live access, attribution, savings or exclusion of stale merges. No verdict can authorize a status write, dispatch, signing or upload.

## Detailed implementation plan

Use the PR 1 interface and regression matrix in docs/designs/ci-runner-reliability-implementation-plan.md and the numbered trust contract in docs/designs/ci-runner-reliability.md from Git revision ad67620540cc718c3ffcfd0c0d066fda9a14cf65. Retrieve both with git show. No new packages, workflow edits or deletions.

### 1. Share archive checks

The archive builder extracts the body of verify after verify_run into a private job verifier in .github/scripts/verify_evidence.py. Preserve the existing verify return tuple and all public run checks. In .github/scripts/shadow_proof.py add recovery_proof(run, lane, commit, jobs, artifacts, log, archives, now). Accept the original job and artifact lists, successful job log bytes and ZIP bytes keyed by integer artifact ID. Use a private temporary directory and existing size bounds, record formats and job verification. Return the existing proof dictionary plus artifacts keyed by name with id and digest, and expires_at as UTC text capped by each creation time plus retention. Reject at equality. Run existing verifier and shadow proof tests before integration.

### 2. Evaluate and test in parallel

The evaluator builder creates .github/scripts/pr_recovery.py. The independent tester creates .github/scripts/test_evidence_recovery.py in parallel. Use evaluate(current_id, attempt, phase, reader, proposed=None). The fixture reader is a callable with no arguments returning a fresh snapshot. Use UTC datetime now, native pr, main and merge SHA strings, runs in chronological order for this head, timeline, statuses, publisher (protected workflow run with triggering workflow_run), and by_run keyed by integer run ID. Each by_run entry contains attempt (native record), jobs, artifacts, logs keyed by job ID, archives keyed by artifact ID, checks and annotations keyed by check ID. Require complete=True on the snapshot as the transport guarantee for all pages. Require explicit PR associations and a timeline reopen event with independently resolved run_id. Missing attribution disables retention. These fixture extensions require separate live validation.

Use local Git objects, verify_evidence.merge_parents, evidence.identity and same_policy, and publisher.workflow_blob. Build synthetic commits with git commit-tree without moving refs. Validate the current PR and latest attempt before source eligibility. A reviewed policy change requires fresh checks, an unreviewed change blocks. Ignore a superseded publish event only when a newer run is established. Verify source selector checkout and fresh summaries, failed gate summaries and coverage step against ci_gate and ci_shadow output. Match the exact annotation and optional capacity notice from runner-replay.md at the same revision. Validate the six canonical job names and unique IDs. Verify the failed run’s peer through recovery_proof without modifying its conclusion.

For select use an in-progress current run with the checked-out merge from the reader’s merge ref, before selector completion. For gate require successful selector and both terminal simulator jobs with the gate running. For publish require completed success, both delivery jobs skipped and unique FUNRAID_PROOF and FUNRAID_MERGE lines matching the chosen pair. Gate and publish require proposed as (lane, run_id, attempt, job_id) with integer IDs. Compare models select on a completed ordinary run and never produces verified. Repeat the full read and validation before returning a positive verdict and reject changed inputs except advancing time.

Return JSON fields verdict, reason, pr, base, head, tree, source_merge, current_merge, retained, origins and links. Use decimal run.attempt.job strings and canonical job URLs keyed by lane. Use null for unknown identities and empty maps on rejection. Use fixed reasons invalid_current, superseded, unavailable, mismatch, eligible and pair_verified for block on current errors, ignore, fresh, block after selection, retain and verified respectively. Reject malformed phase, IDs and proposals. Never expose exception text.

### 3. Acceptance

The tester runs verbose unittest discovery for test_evidence*.py under .github/scripts and both Python recipes from runner-replay.md and runner-timing.md at the pinned revision using the companion commands with git show as input. Cover both #137 orders with distinct synthetic runs, clean and missing pairs, each trust-contract mutation, duplicate receipts, forged links, missing runners, expiry during reread and supersession. Assert verdicts, direct identities and unchanged failed records. Prepare incomplete-page and denied-read cases for observation. Require zero false approvals, git diff --check and unchanged workflows. The coordinator checks the remote head and requests owner review before merge. Existing protected checks must verify both lanes fresh.
