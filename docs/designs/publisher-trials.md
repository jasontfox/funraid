# Require the protected simulator status

## Problem statement

[Bootstrap](https://github.com/jasontfox/funraid/pull/129) installed a publisher on main. Its tests used simulated status writes. We need live proof that GitHub accepts the publisher’s green status on a current head and blocks missing, failed and outdated checks.

## Goals and non-goals

Prove the [publisher](bootstrap-trunk.md) and require its exact commit status on main. Keep main at 17aa9f9, preserve the planned release tree, close every trial unmerged and keep develop inactive. Do not dispatch delivery, tag, release or transfer signing access.

## Proposed architecture

### Before enforcement

Use the [bootstrap evidence definitions](bootstrap-trunk.md#evidence-definitions). The candidate gate checks GitHub’s temporary merge of current main and the PR head. Its log must identify that exact merge and report one FUNRAID_PROOF marker for iOS 26 and one for iOS 27. The protected publisher independently checks both decisions. Upload and confirmation are the two credential jobs and must always skip.

1. **Docs** — Start with this design as a docs-only change. Require two docs markers, a green publisher status and a mergeable PR. Require the candidate gate and protected publisher to agree on the synthetic merge, both skipped simulators and both skipped credential jobs.
2. **Attribution** — Confirm the status on the exact head, context `Funraid / protected simulator`, publisher run URL, creator and GitHub Actions app. Associate the publisher run’s check suite with the app ID. Confirm sole owner write access and inspect workflow permissions separately because the app identity is shared.
3. **Fresh** — Add a root publisher-trial.txt file alongside prose. Require new hosted results for both lanes. Compare both iOS 26 action-button screenshots byte for byte with the [baseline](ci-baseline-results.md).
4. **Reuse** — Use a separate PR with a different commit but the same tree to prove reuse. Keep the original PR head unchanged so the proof remains attributable. Require both markers to reference its original run, attempt and jobs. Both simulator jobs must skip.
5. **Policy** — On a separate PR use a .github/publisher-trial.txt file. Challenge stale and duplicate acknowledgments and require a failed status. Require fresh proofs with a single current acknowledgment. Recheck failure after success.
6. **Offline controls** — Cover forged docs markers, stale completions and head changes in deterministic offline tests so timing cannot conceal a false approval.

### Enforcement

After closing the initial PRs, recheck refs and access. Add a dedicated main-only active ruleset with no bypass, strict required status checks and the observed app ID and context. Leave the existing protections intact. Verify the effective rules, including admin coverage.

Use a new disposable owner PR. Never invoke a merge to test a block.

| Observed condition | Required outcome |
| --- | --- |
| Current head with no publisher result | Blocked |
| Green head behind main | Blocked as behind |
| After merging main into the PR branch | Blocked until the new head gets a green publisher result, then mergeable |
| Policy rejection | Blocked |
| Same-context owner success on that disposable failing head | Still blocked by source requirement |
| Restored current green head | Mergeable |

## Alternatives considered

Requiring a context without its app would allow another writer to satisfy the rule. Editing the existing ruleset would couple recovery to the original branch protections. An additive rule isolates the change. A local simulation alone cannot prove GitHub’s enforcement behavior.

## Risks and mitigations

Re-read each PR until mergeability settles. Bound retries and distinguish missing capacity from actual failures. A change in main, ownership or the publisher stops the rollout. Before each PR closes, capture a private audit record in the common Git directory. Bind repository, branch and base/head/merge SHAs and tree to PR, run and attempt IDs, jobs, status and check suite IDs, app ID, target URL and observed merge states. Index these records with the original and effective rules and new ruleset ID before cleanup. Keep a verified bundle of trial commits before removing any disposable ref. If enforcement fails, stop merges and restore the prior state by disabling only the newly created rule after verifying its identity. Retain existing protections and report the failed trial. Never use a bypass.

## Detailed Implementation Plan

### 1. Independent audit and docs trial

The audit worker runs `python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py' -v` on protected main in a disposable checkout. Retain results for forged or single docs markers, stale completions, old success after a newer failure, PR movement during publication and ambiguous identity. Add temporary fixtures outside Git if any challenge is missing. Inspect repository and collaborator IDs, grant and bypass lists, status writers, pinned actions, environments, current tips and open PRs. Save sanitized evidence under the common Git directory in funraid-ci-step6.

In parallel the trial worker opens an owner PR from feature/publisher-trials containing only this design. Read the current PR, refs/pull/N/merge and ordered parents. Capture the latest Internal TestFlight run (456963401), exact attempt, job logs and protected publisher (468547338). Use commits/HEAD/statuses to match the exact head, status ID, creator github-actions[bot], state, context and target URL. Follow that URL to the successful publisher on protected main and read its check suite’s app ID and slug. Confirm the Actions app independently from the check runs. Require both docs markers, skipped simulator jobs with zero steps, a green publisher and CLEAN merge state.

### 2. Disposable coverage checks

Only after phase 1 passes, run two tracks in separate worktrees. Keep branches under the owner account. Push each commit immediately and verify exact tips. Never merge a trial into main.

- Coverage worker — Create publisher-trial.txt on feature/publisher-trials. Require fresh coverage for the mixed change. After success create feature/publisher-reuse from the fresh head with an empty commit. Open a second PR with the identical tree. Check both references to the first PR’s successful jobs before closing both.
- Policy worker — Create .github/publisher-trial.txt from main on feature/publisher-policy. Open with a stale policy line, require failure. Edit the body to duplicate the current line, rerun all jobs and require failure. Use exactly one current line, rerun and require fresh results and success. Restore the duplicate and rerun to require the newest status to be failure on that same SHA. Close unmerged. For every body-only transition re-read the live PR body and head, then explicitly invoke `gh run rerun RUN_ID` on the candidate workflow. Verify the next attempt and its new publisher against that unchanged head, live acknowledgment and expected decision before the next edit.
- For every fresh run verify both exact test inventories and baseline PNGs independently. Retry only complete attempts after confirming a failed acquisition by native annotation, runner ID zero and empty steps with no test failures, rechecking all refs. Allow up to six acquisition retries per expected green phase, with a ten-minute cooldown after two consecutive failures. On exhaustion pause progression and diagnose capacity. Record each run, status and expected failure. Verify both environment jobs skipped on every candidate.

### 3. Require the verified source

The protection worker waits for both tracks to finish and all trial PRs to close. Require unchanged protected tips, owner-only writers and passing offline controls with no other status writers or active deployments. Snapshot all original rules. POST one ruleset to repos/jasontfox/funraid/rulesets named "Require protected simulator on main". Set target branch, enforcement active, bypass_actors empty, conditions.ref_name.include ["refs/heads/main"] and exclude []. Use one required_status_checks rule with strict_required_status_checks_policy true, do_not_enforce_on_create false and exactly one required_status_checks entry with the observed context and integration_id. Verify the rule by ID, effective rules/branches/main and unchanged original protections. On ambiguous writes inspect state before any retry. Roll back only this new rule on confirmed enforcement failure.

### 4. Prove the merge block and clean up

The enforcement tester creates docs/designs/publisher-enforcement.md on feature/publisher-enforcement from the first parent of the bootstrap merge. Open a PR to main. Capture REST mergeable_state and GraphQL mergeStateStatus, head status list and current comparison for each phase. Poll mergeability every five seconds for up to three minutes after each transition. If inconclusive, stop progression and inspect rules and status history before resuming. Require BEHIND with a green publisher. Merge main into that disposable branch and verify BLOCKED before publication, then CLEAN with current green. Push a new prose edit to capture BLOCKED with missing status. Add .github/publisher-trial.txt without an acknowledgment to require a red publisher and BLOCKED. Submit a clearly labeled owner success under the same context only on this unmerged disposable failing head. Require the owner result to remain blocked. Delete the trial policy file in another commit and require CLEAN with a new green publisher. Close the PR without merging.

Preserve a Git bundle outside the checkout with all original trial refs, verify it and confirm the expected tips. Fetch without pruning. Require closed PRs, no other PRs using the refs, unchanged remote and local trial tips and no pending work. Remove only disposable worktrees and trial refs with guarded leases and verify absence. Preserve the local theme document and all unrelated work. Recheck rules, workflow identity and unchanged main and develop. Stop before the theme’s release rehearsal.
