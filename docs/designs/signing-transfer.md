# Transfer TestFlight to main

## Goal and scope

Deliver v0.25.2 once from frozen main 17aa9f9 using the existing Internal TestFlight workflow and internal credentials. Preserve inactive develop c6b1369 and all historical evidence. The owner authorized live delivery following a successful transfer. Keep this operational record on a separate branch to preserve the tested tree.

## Step 8

During staffed recovery freeze dispatches and reruns. Save private sanitized before, paused and after snapshots of owner access, merge settings, protections, environment, actions, counters, refs and jobs. Verify sole owner, no alternate signers and automatic internal group. Pause the repository upload switch and drain all jobs. Reconcile 0.25.1 (1079) and outstanding submissions before transfer.

Keep the testflight environment in selected branch mode throughout (deployment_branch_policy.custom_branch_policies true, protected_branches false). Read environments/testflight/deployment-branch-policies and require exactly the listed branch_policies names, type branch, with no other entries. Protect an absent parking name against creation without bypass. Verify effective rules and absence. Require these exact branch sets in order, reading back each change.

1. develop
2. develop and parking
3. parking
4. parking and main
5. main

Remove the temporary restriction only after verification. Keep uploads off. Repeat the exact dry dispatch using PR 129 source_run=51985185019, dry_run=true and empty dry_run_id. Require both original simulator jobs, no Mac execution, no Apple access and freshly verified evidence. Challenge stale reruns, missing switch, tags and lookalikes offline.

## Step 9

Verify release identity, counters, Apple history and evidence again. Enable uploads only after step 8 passes. Dispatch once with dry_run=false and dry_run_id equal to the successful new rehearsal run ID. Match its full commit, version, source_run and both proofs. Verify archive and internal distribution, processing, en-US notes and automatic group by readback. Record tester receipt separately. Freeze through acceptance.

## Recovery

On drift or uncertain submission stop, pause and reconcile before any retry. Repair notes alone for an accepted upload. Reverse through the same protected parking sequence only after draining jobs and checking develop tip, schema, counter and tag guards. Require a fresh rehearsal and separate approval to resume develop. Never move tags.

## Detailed Implementation Plan

1. Create private evidence under the common Git directory in funraid-ci-step8. The inventory worker reads GitHub settings, exact refs, all jobs since build 1079 including previous attempts, outstanding deployments and switch overrides. Compare with the owner's sole signer statement and verified Apple history. Unknowns block progress. In parallel the tester runs all test_evidence*.py suites plus negative fixtures for eligibility, archive, timeout, duplicate submission and metadata-only repair. Neither worker dispatches.
2. The operator alone modifies TESTFLIGHT_UPLOAD_ENABLED, the exact creation ruleset and individual environment policy IDs. Require a staffed window, frozen owner activity and clean inventory. Record before and paused snapshots. Recheck jobs and refs after pausing. Perform the five states above, checking mode, type, IDs, effective restriction and absence each time. On unexpected responses read actual state, keep paused and retain the restriction until safe. Record after snapshot.
3. The operator dispatches one dry run on main with full SHA 17aa9f9f1d41e1300655d497b06bce2b7fa457e5, version 0.25.2, source_run 51985185019 and empty dry_run_id. An independent verifier checks the receipt against delivery.py at that SHA, original attempt 6 jobs 160771592429 and 160771592450, screenshots, expiries, tag, release notes, jobs and deployments. Record step 8 before live work.
4. Reconcile again. Record intended build from 1000 plus the next workflow run number before dispatch. The same operator enables the switch and changes only dry_run to false and dry_run_id to the verified receipt run. Observe one dispatch, never retry on ambiguous acknowledgment. Verify counter and archive checks including internal-only export and cleanup. Reconcile Apple identity and note or group failures separately. No new uploads on uncertainty.
5. Modify docs/designs/signing-transfer.md with sanitized release evidence and docs/themes/ci-and-release-delivery.md with local progress. Verify exact protected tips, environment and completed jobs. Only after confirmed availability may retirement start.

