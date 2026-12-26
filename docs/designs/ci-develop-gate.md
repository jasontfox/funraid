# Verify simulator coverage before skipping a job

## Goals and non-goals

[PR 113](https://github.com/jasontfox/funraid/pull/113) ran both simulator jobs again on an identical tree. A protected observer found their original results and verified both matches. Repeating that work on every integration consumes hosted Mac capacity and can delay delivery even when no test runs before a queue timeout.

During the develop pilot, a read-only Linux job will choose tests for develop PRs, develop pushes and release/* PRs into main. A second Linux job will check both original proofs before reporting success. Keep the existing Internal TestFlight workflow, queue, environment and switch. Leave dispatch on its existing fresh iOS 27 path until the separate dispatch change introduces dry mode, both lanes and live authorization. No dispatch, signing, upload, status publication, required checks, version edits or docs exemptions in this change.

## Proposed architecture

### Identify the candidate

Run only for jasontfox/funraid, owner jasontfox as author and both run actors, same repository and a current protected base. Verify workflow ID 456963401 and path, run ID, event, latest attempt and latest matching run. For a PR verify the unique open PR, current base and head, live synthetic merge with those ordered parents and exact checkout SHA. For a push require the current protected develop tip. Compare the complete Git tree including modes. Repeat these checks in the gate.

Before any reuse, require the candidate policy to match protected main and the PR base. Compare the [evidence policy](ci-evidence.md) covering workflows, scripts, test inputs, inventory and project. Ignore only mechanically proven edits to the existing two app marketing and build number settings when classifying policy. Retain the raw project file in the tree and proof digest. A new version therefore needs fresh PR tests. Changes to protected policy force both lanes fresh and require the owner’s single current-head acknowledgement on the PR. A push with policy differing from main always runs both jobs. Check the acknowledgement again before merging.

### Select and verify

For each lane use the [shadow search](ci-shadow.md) over the same snapshot of at most 20 successful Internal TestFlight runs available before the current run started. Accept only an original successful simulator job from a canonical develop PR or develop push. Check the exact source attempt, tested checkout and tree, current policy, toolchain, inventory, artifacts, logs and digests using the [existing verifier](../../.github/scripts/verify_evidence.py). Never chain through a skipped job. A missing, expired or unusable source schedules a fresh job for that lane. Never skip on a failed identity check. Record the selected run, attempt and job or the reason for fresh execution in the summary.

Run missing lanes in parallel. The gate runs even after selection or simulator failure. Check the exact current attempt’s jobs and their actual outcomes. For each skipped lane require the selected source again, fully reverified against the current tree. For a fresh lane require a completed successful job from the current attempt and verified proof. Its parent workflow is still running. Permit that state only in the dedicated current-run check. Never relax historical verification. Report each lane and fail the gate if a proof is missing, a selected source changes, a job is carried from an earlier attempt, or the target moves.

### Trust and rollout

Candidate jobs have read-only permissions, no environment, no persisted credentials and no status authority. They may run repository tests but cannot establish trust in a changed verifier. The protected [observer](ci-shadow.md) must independently check completed runs on unchanged policy using protected code. It must accept skipped jobs only after verifying original sources on its own. For policy drift, retain rejection until the owner checks the exact changes and uses the previous protected verifier on fresh proofs. Stage compatible reader changes through develop and main before enabling selection. Keep the manifest schema and job steps stable. Only the later trunk publisher may grant required status.

## Risks and mitigations

- GitHub can delay job logs. Use bounded reads and a short bounded wait for completed fresh jobs. Fail closed on missing evidence. A full new attempt must repeat selection and cannot carry a previous job.
- Version normalization must reject any additional project diff, changed mode, missing setting, inconsistent pair or malformed value. Reuse still requires identical raw trees.
- Scope the new jobs to pushes and PRs. Extend dispatch rerun history checks to recognize only their exact skipped forms. Keep upload reachable only through the existing guarded develop dispatch. Owner delivery remains on hold.

## Alternatives and recovery

A Linux gate that trusts simulator job conclusions alone loses the case and screenshot guarantees. A cache keyed by commit misses equal trees after merges. Rechecking the original job adds API calls but preserves provenance without another service. To back out, pause dispatches and revert the selector and gate through a reviewed PR to restore the [unconditional integrated jobs](https://github.com/jasontfox/funraid/tree/50f95d136c18ff40029a167892b01a990e284a9e). Preserve proofs and historical tags.

## Acceptance

Require offline challenges for wrong and missing sources, mismatched trees, policy drift, partial history, reruns, changed refs and ambiguous acknowledgement. On the activation PR, develop push and promotion, verify fresh coverage when policy changes. On the following main-to-develop sync and push require successful gate and protected observation with no simulator execution on the identical tree. Record all source and destination identities, links and saved Mac jobs. The ordinary app pilot and live release stay separate.
