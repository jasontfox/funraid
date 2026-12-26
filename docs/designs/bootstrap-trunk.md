# Bootstrap protected main

## Problem statement

The [promotion](https://github.com/jasontfox/funraid/pull/124) and [reconciliation](https://github.com/jasontfox/funraid/pull/125) reused existing tests. Promotion to main and reconciliation back to develop still required two extra merges. A PR currently evaluates its own policy, and the protected observer cannot issue a required result.

## Goals and non-goals

Integration moves to main. Protected code verifies each PR before publishing a status on its exact head. The delivery workflow retains its identity and manual inputs. The bootstrap PR proposes marketing version 0.25.2 and notes for owner review without changing app behavior. Required checks, environment transfer, tagging and live release are later decisions.

## Proposed architecture

### Freeze and bootstrap

Freeze ordinary merges and develop deployments. Main e947999 and rollback develop c6b1369 have the same tree. Keep develop protected, inactive and eligible for the existing testflight environment. Enable merge commits only and leave automatic branch deletion off. Preserve independent worktrees. Remove the pilot readback workflow from main. Keep the [production parser](testflight-group-readback.md) used after upload to verify Apple processing, notes and group membership. Only the one-time build 1079 check retires.

Use one owner-authored feature PR directly to main. The previous observer expects a release branch and cannot authorize this bootstrap. Require independent manual review, one exact current-head policy acknowledgment, fresh hosted iOS 26 and 27 results from the same attempt, verified artifacts and screenshots, and skipped upload and confirmation. Recheck the PR, exact ordered parents and tested tree before a merge commit. Check the fetched landed tree before lifting the freeze. Regenerate evidence if the head, base or merge ref changes.

### Evidence definitions

- The owner includes exactly one PR body line `CI policy reviewed: <sha>` with the full lowercase 40-character head ID on policy changes.
- GitHub prepares the candidate at `refs/pull/N/merge`. Fetch that ref without executing it. The candidate checkout, event SHA and verified two-parent merge must match. Compare complete Git trees including file modes for reuse.
- The [simulator gate](ci-develop-gate.md) checks two lanes. iOS 26 runs targeted and full tests and exports two screenshots. iOS 27 runs the full suite. Each [proof](ci-evidence.md) joins the original hosted job and log with its verified manifest, case inventory, toolchain, policy and artifact digests.
- The gate emits one `FUNRAID_PROOF` marker per lane in its log. The protected reader runs the verifier from main against the original records. Only an original job with valid unexpired proof on the exact tree can substitute for a new job. A skipped job is never a source.

### Candidates

Use Internal TestFlight for PRs to main and manual dispatch. Drop automatic push runs. For every PR resolve one open owner-authored same-repository PR, its live branch and synthetic merge with current main first and head second. Require checkout equality. Policy changes require one exact owner acknowledgment and both lanes fresh. Search at most 20 prior successful runs for original proofs on identical trees. A nonempty diff confined to mode 100644 README.md, CONTRIBUTING.md or prose Markdown under docs/designs may skip both lanes with a distinct docs marker. Never exempt dispatch, release inputs, instructions or mixed changes.

### Protected publisher

Replace the [observer](../../.github/workflows/ci-shadow.yml) entry point with a completion workflow on protected default main. Only this job has statuses write. Pin checkout to the protected workflow SHA and never execute candidate code. Use read-only API calls and Git objects for PR identity and evidence, including the workflow blob. Treat a changed workflow as policy. Verify the exact active workflow ID and path, actors, current PR, latest run and attempt, gate, markers and both proofs with the protected reader. Require a compatible proof format for policy changes. Independently recompute docs eligibility and require both jobs actually skipped. Reject credential job execution.

Serialize by head. Post the commit status `Funraid / protected simulator` to the PR head with a link to the publisher run. Recheck protected main, PR, acknowledgment, attempt, ordered merge and reused source run metadata immediately before success. Reused artifacts can expire between proof verification and the status write. Publish failure on a current attributable invalid run. Ignore stale or unrelated events. Ambiguous identity, write failure or missing evidence blocks manual integration. Require the latest publisher to pass even if an older green status remains. Test source attribution before making any status required in step 6.

### Delivery

Require exact protected main and current tag target in main’s dispatch, proof reader, signing, confirmation and retry checks. Preserve input names, defaults, counter and queue. Keep the existing guards against duplicate uploads. Leave the environment on develop. Do not dispatch the retired develop copy. Add interim operating instructions and set both marketing versions to 0.25.2. Proposed What to Test follows.

> With VoiceOver on, open System Log and confirm that blank rows are announced as “Blank line”. Check that indented messages still read in full. This build also tests the updated TestFlight delivery checks.

## Alternatives considered

The bootstrap itself always runs fresh. Keep the existing reuse verifier and add the narrow prose check now so the next step can test both on disposable PRs before enforcement. Deferring reuse and docs verification would require a second unverified policy transition.

A candidate-only check could approve changes to its own verifier. Publishing from protected main keeps that decision separate. Immediately requiring the new status could block recovery before its GitHub app identity is known. Require the status only after a disposable PR demonstrates the correct context, URL and GitHub app.

Keeping develop costs one inactive branch but preserves a known workflow revision. Rollback requires a reviewed main revert to restore matching policy, a release-state audit and a new rehearsal before owner authorization.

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

## Detailed Implementation Plan

Prepare the three workstreams in parallel on feature/bootstrap-trunk. Paths below are relative to .github/scripts unless otherwise specified. Commit each phase only after its focused tests pass. Run tests from the repository root with `python3 -B -m unittest discover -s .github/scripts -p 'test_evidence_NAME.py'` for each named test module. Keep old develop in its own ref. Preserve existing artifact schemas, job names, simulator steps and dispatch inputs.

### 1. Candidate and proof reader

Gate builder and fixture tester — Modify evidence.py, test_evidence.py, ci_gate.py, shadow_proof.py, verify_evidence.py, test_evidence_gate.py, test_evidence_shadow_proof.py and test_evidence_verifier.py.

- Accept only main PRs in target. Use shadow.pull_target(records, "main", head, branch) with the actual head branch. Preserve the nine-element target tuple with main in both tip positions. Require exactly one open PR and validate any supplied run PR association. Use evidence.same_policy(base, merge) on the existing POLICY_PATHS (.github, FunraidTests, Funraid.xcodeproj, scripts and the case inventory), permitting only normalized numeric version edits. Retain policy_review and recheck the ordered merge, head and base after verification. Resolve historical PR proof sources against main. Dispatch proof metadata requires main. Legacy develop push fixtures can remain readable offline but no longer qualify for selection.
- Compare base and merge via complete Git raw diff with -z, no renames, no external diff, no text conversion. Require nonempty paths and both existing sides mode 100644. Permit only root README.md, CONTRIBUTING.md or case-sensitive full matches of `docs/designs/[a-z0-9][a-z0-9-]*[.]md`. Exclude nested paths and instruction files. Reject unfamiliar records and mixed paths. Prohibit release/* branches and policy changes from exemption.
- On eligible docs select both outputs docs. Extend gate markers for docs only in PR parsing. Keep DECISION strict for delivery. Recompute eligibility in verify and require two docs markers with both jobs skipped, zero steps and no runner. Reject a single docs marker. On policy change always require acknowledgment and both fresh. Remove observe’s blanket policy mismatch rejection only after these checks. Require the same exact completed job set including skipped upload and confirmation when observing. Preserve observation via ci_gate.observe(run) returning sanitized summary lines.
- For fresh policy verification by protected main only, pass an explicit reviewed_commit equal to the resolved merge through fresh, proof, _proof, verify, validate and identity. Require a completed PR with explicit ordered parents and exact acknowledgment before this opt-in. Compute actual policy and fixture hashes from that merge, retaining the protected inventory and toolchain. Leave historical reuse, CLI, dispatch and default verification strict. Test default rejection, exact reviewed acceptance and mismatched ID rejection.
- Test valid additions, deletions, mixed or empty diffs, executable bits, symlinks, stale head/base, reversed parents, carried jobs, wrong source base, forged markers and missing or duplicate acknowledgments. Run gate, shadow_proof and verifier modules.

### 2. Main delivery and version

Delivery builder and fixture tester — Modify internal-testflight.sh (raise the floor and message to 1079), delivery.py, testflight-rerun.py, test_evidence_delivery.py, test_evidence_history.py and repository paths .github/workflows/internal-testflight.yml, Funraid.xcodeproj/project.pbxproj and docs/internal-testflight.md. Create release-notes/0.25.2.md and test_evidence_trunk.py. Delete pilot_readback.py, test_evidence_pilot.py and .github/workflows/pilot-readback.yml.

- Replace PR targets with [main], remove push, preserve workflow_dispatch names, types and defaults. Use refs/heads/main in concurrency, upload, shell validation and confirmation. Replace develop in the current dispatch and retry identity checks with main. Require the protected main tip equals the exact commit and keep tag, evidence and prior-attempt checks. Require build number above 1079. Do not change the counter, environment rules, switch or retained develop.
- Use the proposed paragraph above verbatim with one final LF. Change only the two MARKETING_VERSION entries. Add an interim notice to docs/internal-testflight.md explaining the freeze, exact PR acknowledgment, publisher check, retained rollback SHA and deferred release procedure. Correct active dispatch examples without implying live authorization.
- Test wrong ref, wrong workflow revision, stale tip, historical dispatch mismatch and old build floor. Verify the trigger and guards including skipped credential jobs, exact input compatibility and no push. Run delivery, history and trunk tests, bash syntax and actionlint with only the known queue and xcode-27 exceptions.

### 3. Protected publisher

Publisher builder and fixture tester — Modify ci_shadow.py, test_evidence_shadow.py and repository path .github/workflows/ci-shadow.yml. Create publisher.py and test_evidence_publisher.py.

- Retain existing helpers used by phase 1. Limit eligible_event to PRs. Replace the workflow entry point with workflow_run completed for Internal TestFlight. Restrict to PR runs in the canonical repository on protected main. Serialize with a publisher-specific concurrency key containing workflow_run.head_sha, cancel-in-progress false and queue max. Set job permissions to `statuses: write`, `contents: read`, `actions: read` and `pull-requests: read`. Grant no other job status writes. Use actions/checkout@df4cb1c069e1874edd31b4311f1884172cec0e10 with ref set to github.sha and persist-credentials false. Run only protected code.
- Validate trusted_main, event repository and run via completion, exact actor IDs and logins, workflow ID 456963401 and path. Resolve one open same-repo owner PR by head, protected base and branch with matching SHA before attributing status. Require the PR to have existed when the run was created. If neither run record names the PR, use bounded PR history to rule out another PR on the same branch and head that overlapped the run creation time. Require the selector checkout log from the exact attempt to identify the current synthetic merge, and recheck that merge before posting either result. Independently verify the workflow file from the synthetic merge as a regular blob against main. Permit changes only under exact acknowledgment and fresh coverage. Never check out the PR or evaluate its scripts. Use ci_gate.observe for success. Re-read identity immediately before writing. Ignore unrelated or superseded completions. Current failures and invalid evidence with attributable head get failure and a nonzero exit. Missing identity or failed publication fails closed.
- POST via gh api to repos/jasontfox/funraid/statuses/{validated head}, context `Funraid / protected simulator`, description `Simulator coverage verified` for success or `Simulator coverage rejected` for failure, target_url https://github.com/jasontfox/funraid/actions/runs/{publisher run ID}. Require a positive returned id and matching state, description, context and target_url. Bind the SHA through the validated request endpoint. Keep writes separate from proof acquisition. Print fixed errors, never raw responses or candidate content.
- Test success and failure payloads, stale completion, actor mismatch, fork, duplicate acknowledgment, base/head movement during verification, wrong parents, invalid blob, failed API writes and supersession. Run shadow and publisher tests. Integrate only after phase 1.

### 4. Bootstrap verification

An independent tester runs all test_evidence*.py modules on Linux and over SSH on macbook in a disposable checkout. Check the diff, both YAML files and script syntax. An independent reviewer checks the final SHA before the owner acknowledgment. Open one PR to main with the exact acknowledgment, proposed version and What to Test. Verify the live merge ref and both simulator proofs with the previous protected proof reader and the new protected reader, including 50 targeted and 221 full iOS 26 cases, 221 full iOS 27 cases and both baseline screenshots. Run the unchanged previous verifier scripts from a separate trusted source directory against a private Git checkout whose HEAD is pinned to the exact manually reviewed merge. This gives the previous verifier the reviewed policy bytes it expects without running candidate scripts. Record the protected verifier revision and its result for each lane. The previous observer entry point is expected to reject the bootstrap PR. Run the new reader from the separately reviewed checkout and use its explicit reviewed-merge proof path. Confirm skipped credential jobs. Record runs, attempts, manual review and refs. Recheck the acknowledgment, current head, base, merge and proof before merging with --match-head-commit. Fetch and verify the landed parents and tree. No reconciliation to develop or live release. Stop before step 6.
