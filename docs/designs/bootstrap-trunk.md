# Bootstrap protected main

## Problem statement

The [promotion](https://github.com/jasontfox/funraid/pull/124) and [reconciliation](https://github.com/jasontfox/funraid/pull/125) reused existing tests. Promotion to main and reconciliation back to develop still required two extra merges. A PR currently evaluates its own policy, and the protected observer cannot issue a required result.

## Goals and non-goals

Integration moves to main. Protected code verifies each PR before publishing a status on its exact head. The delivery workflow retains its identity and manual inputs. The bootstrap PR proposes marketing version 0.25.2 and notes for owner review without changing app behavior. Required checks, environment transfer, tagging and live release are later decisions.

## Proposed architecture

### Freeze and bootstrap

Freeze ordinary merges and develop deployments. Main e947999 and rollback develop c6b1369 have the same tree. Keep develop protected, inactive and eligible for the existing testflight environment. Enable merge commits only and leave automatic branch deletion off. Preserve independent worktrees. Remove the pilot readback workflow from main. Keep the [production parser](testflight-group-readback.md) used after upload to verify Apple processing, notes and group membership. Only the one-time build 1079 check retires.

Use one owner-authored feature PR directly to main. The previous observer expects a release branch and cannot authorize this bootstrap. Require independent manual review, one exact current-head policy acknowledgment, fresh hosted iOS 26 and 27 results from the same attempt, verified artifacts and screenshots, and skipped upload and confirmation. Recheck the PR, exact ordered parents and tested tree before a merge commit. Check the fetched landed tree before lifting the freeze. Any movement requires regeneration.

### Evidence definitions

- The owner includes exactly one PR body line `CI policy reviewed: <sha>` with the full lowercase 40-character head ID on policy changes.
- GitHub prepares the candidate at `refs/pull/N/merge`. Fetch that ref without executing it. The candidate checkout, event SHA and verified two-parent merge must match. Compare complete Git trees including file modes for reuse.
- The [simulator gate](ci-develop-gate.md) checks two lanes. iOS 26 runs targeted and full tests and exports two screenshots. iOS 27 runs the full suite. Each [proof](ci-evidence.md) joins the original hosted job and log with its verified manifest, case inventory, toolchain, policy and artifact digests.
- The gate emits one `FUNRAID_PROOF` marker per lane in its log. The protected reader runs the verifier from main against the original records. Only an original job with valid unexpired proof on the exact tree can substitute for a new job. A skipped job is never a source.

### Candidates

Use Internal TestFlight for PRs to main and manual dispatch. Drop automatic push runs. For every PR resolve one open owner-authored same-repository PR, its live branch and synthetic merge with current main first and head second. Require checkout equality. Policy changes require one exact owner acknowledgment and both lanes fresh. Search at most 20 prior successful runs for original proofs on identical trees. A nonempty diff confined to mode 100644 README.md, CONTRIBUTING.md or prose Markdown under docs/designs may skip both lanes with a distinct docs marker. Never exempt dispatch, release inputs, instructions or mixed changes.

### Protected publisher

Replace the [observer](../../.github/workflows/ci-shadow.yml) entry point with a completion workflow on protected default main. Only this job has statuses write. Pin checkout to the protected workflow SHA and never execute candidate code. Use read-only API calls and Git objects for PR identity and evidence, including the workflow blob. Treat a changed workflow as policy. Verify the exact active workflow ID and path, actors, current PR, latest run and attempt, gate, markers and both proofs with the protected reader. Require a compatible proof format for policy changes. Independently recompute docs eligibility and require both jobs actually skipped. Reject credential job execution.

Serialize by head. Post the commit status `Funraid / protected simulator` to the PR head with a link to the publisher run. Recheck protected main, PR, acknowledgment, attempt, source proofs and ordered merge immediately before success. Publish failure on a current attributable invalid run. Ignore stale or unrelated events. Ambiguous identity, write failure or missing evidence blocks manual integration. Require the latest publisher to pass even if an older green status remains. Test source attribution before making any status required in step 6.

### Delivery

Require exact protected main and current tag target in main’s dispatch, proof reader, signing, confirmation and retry checks. Preserve input names, defaults, counter and queue. Keep the existing guards against duplicate uploads. Leave the environment on develop. Do not dispatch the retired develop copy. Add interim operating instructions and set both marketing versions to 0.25.2. Proposed What to Test follows.

> With VoiceOver on, open System Log and confirm that blank rows are announced as “Blank line”. Check that indented messages still read in full. This build also tests the updated TestFlight delivery checks.

## Alternatives considered

The bootstrap itself always runs fresh. Keep the existing reuse verifier and add the narrow prose check now so the next step can test both on disposable PRs before enforcement. Deferring these paths would require a second unverified policy transition. A candidate-only check could approve changes to its own verifier. Publishing from protected main keeps that decision separate. Immediately requiring the new status could block recovery before its GitHub app identity is known. Require the status only after a disposable PR demonstrates the correct context, URL and GitHub app. Keeping develop costs one inactive branch but preserves a known workflow revision. Rollback requires a reviewed main revert to restore matching policy, a release-state audit and a new rehearsal before owner authorization.

## Risks and mitigations

Use offline fixtures for each failure below. Do not send a live challenge to the old deployable branch.

| Risk | Check and response |
| --- | --- |
| Stale or unrelated event | Match canonical owner, workflow, repository, same-repository source, latest attempt and unique open main PR before writing. Ignore superseded events. |
| Concurrent movement | Serialize per head and re-read the tip, ordered merge parents and attempt immediately before posting. These reads and the status write are not atomic. Recheck identity and latest publisher before merging. Regenerate on drift. |
| Forged marker or outdated acknowledgment | Recompute the diff and proof requirements from protected code. Require the owner’s exact line for this head. Reject invalid coverage. |
| Missing identity or failed status write | Block merging. Inspect publisher logs and regenerate a current run after repair. Never trust a previous success alone. |
| Capacity or API limits | Keep the 20-run bound. Fall back to fresh jobs on a search miss. Fail closed if required data is incomplete. |
| Wrong dispatch ref | Reject in the workflow conditions and again during dispatch validation before credentials. |

If bootstrap verification fails, freeze main, revert through a protected PR and check release state before any separately authorized develop deployment.
