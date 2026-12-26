# Verify simulator coverage before skipping a job

## Goals and non-goals

[PR 113](https://github.com/jasontfox/funraid/pull/113) ran both simulator jobs again on an identical tree. The [CI shadow observation workflow](../../.github/workflows/ci-shadow.yml) runs on completion using only a verified checkout of protected main, with read access to Actions, contents and PRs. The observer verified that both jobs matched the earlier case results and that the iOS 26 screenshot digests agreed. Repeating that work on every integration consumes hosted Mac capacity and can delay delivery even when no test runs before a queue timeout.

During the develop pilot, a read-only Linux job will choose tests for develop PRs, develop pushes and release/* PRs into main. A second Linux job will check both original proofs before reporting success. Keep the existing Internal TestFlight workflow, queue, environment and switch. Leave dispatch on its existing fresh iOS 27 path until the separate dispatch change introduces dry mode, both lanes and live authorization. No dispatch, signing, upload, status publication, required checks, version edits or docs exemptions in this change.

## Proposed architecture

### Identify the candidate

Add main to the pull_request branches of Internal TestFlight. On main accept only release/* heads. Reject other main candidates during the pilot before scheduling any Mac job. On both PR targets and develop pushes select iOS 26 and 27 independently. Each lane whose evidence is missing runs its existing full job.

- Require the canonical repository jasontfox/funraid and a current protected base.
- Check run.actor.login and run.triggering_actor.login independently for jasontfox. Separately require PR user.login jasontfox and head.repo.full_name jasontfox/funraid.
- Verify workflow ID 456963401 and path, run ID, event, latest attempt and latest matching run.
- For a PR verify the unique open PR, current base and head, live synthetic merge with those ordered parents and exact checkout SHA.
- For a push require the current protected develop tip.
- Compare the complete Git tree including modes. Repeat these checks in the gate.

Before any reuse, require the candidate policy to match protected main and the PR base. Compare the [evidence policy](ci-evidence.md) covering workflows, scripts, test inputs, inventory and project.

Ignore only mechanically proven edits to the existing two app marketing and build number settings when classifying policy. Retain the raw project file in the tree and proof digest. A new version therefore needs fresh PR tests.

Changes to protected policy force both lanes fresh and require the owner’s single current-head acknowledgement on the PR. A push with policy differing from main always runs both jobs. Repository owner jasontfox must include precisely one line `CI policy reviewed: <sha>` in the PR body, substituting the full lowercase 40-character head SHA. Check again before merging.

### Select and verify

For each lane use the [shadow search](ci-shadow.md) over the same snapshot of at most 20 successful Internal TestFlight runs available before the current run started. Accept only an original successful simulator job from an owner-authored same-repository PR targeting develop or an owner push to protected develop. Check the exact source attempt, tested checkout and tree, current policy, toolchain, inventory, artifacts, logs and digests using the [existing verifier](../../.github/scripts/verify_evidence.py). Never chain through a skipped job. A missing, expired or unusable source schedules a fresh job for that lane. Never skip on a failed identity check. Record the selected run, attempt and job or the reason for fresh execution in the summary.

Both Mac jobs depend on the Linux job Select simulator coverage. On a PR or push they may start only after successful selection and an explicit fresh decision for their lane. Rejecting a main head therefore skips both Mac jobs. Preserve the separate iOS 27 dispatch condition when selection is skipped. Run missing lanes in parallel. The Linux job Verify simulator coverage depends on selection and both Mac jobs. It runs even after selection or simulator failure. Check the exact current attempt’s jobs and their actual outcomes. For each skipped lane require the selected source again, fully reverified against the current tree. For a fresh lane require a completed successful job from the current attempt and verified proof. Its parent workflow is still running. Permit that state only in the dedicated current-run check. Never relax historical verification. Report each lane and fail the gate if a proof is missing, a selected source changes, a job is carried from an earlier attempt, or the target moves.

### Trust and rollout

Candidate jobs have read-only permissions, no environment, no persisted credentials and no status authority. They may run repository tests but cannot establish trust in a changed verifier. The protected [observer](ci-shadow.md) must independently check completed runs on unchanged policy using protected code. For skipped lanes, read the original run, attempt and job IDs from a fixed-format gate log entry. Treat those as untrusted references. Independently fetch and verify each original proof, its time relative to the current run, and the skipped job record. Reject missing or ambiguous entries. For policy drift, retain rejection until the owner checks the exact changes and uses the previous protected verifier on fresh proofs. First stage backward-compatible readers and offline tests through develop and main while simulator jobs remain unconditional. Then activate selection on a separate PR. Keep the same verified reader code at activation. Keep the manifest schema and job steps stable. A future protected workflow will publish the required status on the PR head. This observer remains advisory.

## Risks and mitigations

- GitHub can delay job logs. Use bounded reads and a short bounded wait for completed fresh jobs. Fail closed on missing evidence. A full new attempt must repeat selection and cannot carry a previous job.
- Version normalization must reject any additional project diff, changed mode, missing setting, inconsistent pair or malformed value. Reuse still requires identical raw trees.
- The two new jobs will be skipped on dispatch. GitHub can still include them in the attempt history that the current rerun guard checks against an exact list of names. Accept only these two additional names when completed and skipped with no assigned runner and no steps. Executed or malformed histories must still block. Keep upload reachable only through the existing guarded develop dispatch. Only a separate owner authorization can start live delivery.

## Alternatives and recovery

A Linux gate that trusts simulator job conclusions alone cannot detect a missing test ID or a mismatched screenshot digest. A cache keyed by commit misses equal trees after merges. Rechecking the original job adds API calls but preserves provenance without another service. To back out, pause dispatches and revert the selector and gate through a reviewed PR to restore the [unconditional integrated jobs](https://github.com/jasontfox/funraid/tree/50f95d136c18ff40029a167892b01a990e284a9e). Preserve proofs and historical tags.

## Acceptance

Require offline challenges for wrong and missing sources, mismatched trees, policy drift, partial history, reruns, changed refs and ambiguous acknowledgement. On the activation PR, develop push and promotion, verify fresh coverage when policy changes. On the following main-to-develop sync and push require successful gate and protected observation with no simulator execution on the identical tree. Record all source and destination identities, links and saved Mac jobs. The ordinary app pilot and live release stay separate.

## Detailed Implementation Plan

### 1. Stage readers without changing execution

Use feature/ci-develop-gate for the first PR. All script paths below are relative to .github/scripts/. Run these tasks in parallel. Keep existing workflow files, test step names and manifest schema unchanged in this PR.

- The identity builder edits evidence.py and adds test_evidence_policy.py. Export same_policy(left, right). Fast path equal raw policy digests. Otherwise compare the complete ls-tree -r -z records for POLICY_PATHS excluding only Funraid.xcodeproj/project.pbxproj. Require that file on both sides as mode 100644 blob of at most 1 MiB. Replace only the numeric values in exactly two identical MARKETING_VERSION assignments and two identical CURRENT_PROJECT_VERSION assignments per file with fixed placeholders, preserving every other byte. Require canonical three-part decimal versions and positive integer builds. Reject leading zeros, mismatched pairs, duplicates and additional changes. Compare normalized bytes. In identity use same_policy for trusted comparison while returning the raw tested digest. Test with temporary Git objects including content, mode, count, additional path, noncanonical and version-only edits.
- The acquisition builder edits verify_evidence.py and shadow_proof.py and adds test_evidence_current.py. Add an optional keyword current to proof, _proof, verify and verify_run, default None. Only a supplied tuple of positive integer run ID and attempt matching the retrieved run, with explicit checkout SHA and current status in_progress and null conclusion, can replace the completed-success parent requirement. Always verify completed successful jobs, exact job attempt and artifacts. Keep CLI and ordinary historical calls strict. Permit lane 26 develop pushes in verify_run, _proof and evidence.EVENTS (identity builder owns EVENTS). Leave dispatch verification unchanged. Test active versus historical runs, wrong tuple, missing checkout, carried job and failed step. Retain all bounds and final metadata checks.
- The selection builder creates ci_gate.py and test_evidence_gate.py. Reuse ci_shadow functions and shadow_proof.proof. Use explicit imports or module-qualified calls. Keep this module dormant until activation. Implement the interface and cases below. Test with mock API responses and proof records, using the existing observer fixtures as examples.

### 2. Selection and completion contract

Expose select(env), gate(env), and observe(run) in ci_gate.py. The CLI accepts select or gate. Catch invalid input and acquisition errors at the boundary, emit only fixed failure codes, return nonzero on failure. Emit summaries to stdout and GITHUB_STEP_SUMMARY. Successful observe returns a list of safe summary lines, raising ValueError on rejection. A local import of ci_gate in the observer during activation avoids a module cycle at startup.

#### Resolve identities

- Use GITHUB_RUN_ID and GITHUB_RUN_ATTEMPT to fetch actions/runs/ID for selection and gate. Validate through ci_shadow.run_identity, latest and the active run conditions above.
- Match repository, GITHUB_EVENT_NAME, GITHUB_SHA and local HEAD.
- For protected observation, ci_shadow.observe(envelope, env, started) calls trusted_main(env), passes the refreshed API dictionary returned by completion(envelope) to ci_gate.observe(run), and checks trusted_main(env) again before returning (0, lines). The gate module requires completed success. It uses run creation time as its cutoff and needs no event, environment or start argument. Leave the manual path unchanged.
- Resolve branch_tip and fetch for protected main and develop. For a PR query the unique open same-repository head across bases, then use pull_target with the branch for develop and without for release/* to main. Require the base tip protected. For push require develop head and commit.
- Compare base and protected main to the candidate via same_policy. Re-read run, latest attempt, target and main before returning. The protected observer requires same_policy against main regardless of acknowledgement.

#### Stage and verify policy changes

During staging change ci_shadow.py pull_target to use same_policy for acknowledgement and branch_tip to require protection on develop too. Update test_evidence_shadow.py mocks and include a missing protection case. Assign these files to the selection builder. Preserve manual and historical behavior.

Before activation reaches main, expect the old advisory observer to reject reuse on the activation PR and push. A difference from the trusted checkout fails evidence.identity with invalid_current_policy before source matching. A change relative only to the PR base forces Fresh when policy already matches trusted main. It may reject a main PR as an unsupported target. Do not accept reuse at this stage. Require the owner acknowledgement, two independently verified fresh proofs, the successful candidate gate and the exact tested tree at merge. Require a successful gate and protected verification of both skipped lanes on the sync PR before merging it. Then require the same outcome independently on the resulting develop push before continuing.

For policy drift before promotion, the owner verifies the fresh records offline with the protected verifier files at the reviewed candidate checkout. Confirm the running verifier scripts match protected main before activation proof collection. Never import candidate code into protected observation.

#### Select jobs

- For fresh decisions emit fresh. For reused decisions emit RUN.ATTEMPT.JOB using canonical positive decimal IDs. Write lane26 and lane27 to GITHUB_OUTPUT.
- Use a single workflow_runs("status=success") snapshot. Pass it into ci_shadow.source_match through an optional runs argument.
- Allow 26 develop pushes as historical sources only when a real successful job verifies. Reject malformed identities. On history lookup failure use fresh. Never search when policy changed. Limit sources to the eligible events, cutoff and raw tree defined above.

#### Verify jobs

Use the API job name field in both the gate and rerun guard. The workflow IDs test and test26 have display names “iOS simulator tests” and “Integrated iOS 26 simulator tests” respectively. Only the manifest job field uses the workflow job ID.

- Gate receives decisions through LANE26 and LANE27. Read actions/runs/ID/attempts/N/jobs?per_page=100 and check complete list and exact run, attempt, head, name, status and conclusion of selector and both simulator jobs. Require selector success.
- Fresh requires proof with current tuple, explicit commit and PR parents when applicable. Retry proof reads at most three times with ten-second intervals for log availability. Never retry the job.
- Reuse requires a skipped job with no assigned runner or steps and a successful source in the bounded snapshot. Re-fetch and verify the specified original job, run, attempt, cutoff, event and exact tree. Forbid self-reference, policy changes and partial reruns.
- Emit one machine-readable stdout line per verified lane, exactly FUNRAID_PROOF followed by a space, lane, space and decision. Include job links in human summaries.

#### Check completed runs from protected main

- Require both Linux jobs and the two expected simulator records at the exact attempt.
- Read at most 8 MiB of the successful gate job log via shadow_proof._download. Strip timestamps using verify_evidence.log_lines. Require exactly one valid marker per lane and no malformed markers.
- Independently repeat the gate checks using completed proofs without the current exception. Verify selection and gate identity again before reporting.

Test mixed, all-fresh and all-reused outcomes, source expiration, wrong tree, incomplete history, duplicate marker, stale head, foreign PR, unauthorized main head, policy drift, missing acknowledgement and failed jobs.

### 3. Activation after protected reader promotion

After the first PR reaches main and sync completes, branch feature/ci-activate-gate from refreshed main. The workflow builder edits .github/workflows/internal-testflight.yml. Add main to pull_request branches. Add jobs select and gate on ubuntu-latest with 15-minute limits. Name select “Select simulator coverage” and gate “Verify simulator coverage”. Grant only contents, actions and pull-requests read. Use the existing pinned checkout at github.sha without persisted credentials and fetch-depth 0. Run the offline suite before selection without a token. Pass GH_TOKEN only to the respective Python command. Expose selection outputs as job outputs. Gate uses always() on PRs and pushes, depends on select, test and test26, and reads the two decisions through environment variables. Both Mac jobs need select and require !cancelled() and successful selection with fresh for their lane. Allow test also for dispatch when select is skipped. Keep gate and select skipped on dispatch. Preserve upload guards and test steps.

In parallel the observer builder edits ci_shadow.py and test_evidence_shadow.py. Route completed PR and push runs through ci_gate.observe after completion checks. Preserve the manual route and test coverage of legacy comparison functions still in use. The history tester updates testflight-rerun.py and test_evidence_parity.py to apply the existing skipped compatibility job checks to both new Linux names and reject malformed, duplicate and possibly executed histories.

### 4. Verification and integration for both PRs

Require python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py' on Linux and macbook via SSH at the exact pushed revision. Lint changed workflows with actionlint, excluding only existing queue and xcode-27 diagnostics. For each PR verify current acknowledgement, live merge parents, actual latest attempt, proof records, and landed tree. Promote through release/ci-develop-gate then release/ci-activate-gate respectively from each verified develop merge to main. Reconcile main into develop by PR after each promotion. During staging require the [same integrated evidence](ci-simulator-parity.md) as before. During activation verify both fresh jobs on each changed-policy run, including promotion to main. Wait for the develop push before promotion. Keep original PR proofs accessible through reconciliation. Record gate logs, observer outcome and proof links in the PR. Require two skipped simulator jobs on the activation sync and subsequent develop push with verified original sources before proceeding. No dispatch.
