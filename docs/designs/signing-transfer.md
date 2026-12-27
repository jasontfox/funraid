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


## Cutover evidence

The owner authorized live delivery of 0.25.2 after the second rehearsal. The prior [Apple readback](https://github.com/jasontfox/funraid/actions/runs/51982831251) verified 0.25.1 (1079). Review of 79 attempts and 17 deployments found one actual upload for that build and no unresolved submissions. The retry carried forward the upload job. This reconciliation relies on the confirmed exclusive signing path.

The sole writer was jasontfox. Main, develop and version protections remained active without bypass. Actions defaulted to read with PR approvals disabled. No environment variable overrode the repository switch. After pausing, no outstanding jobs remained. The five policy readbacks matched the planned sequence. The previous develop rule 71301945 and temporary policy 72823209 were removed. Only main policy 72823212 remained with uploads off. The temporary creation restriction was removed. All 178 tests and six additional offline challenges passed.

[PR 129](https://github.com/jasontfox/funraid/pull/129) head 81533c5e1eec180a4227e933e97c3a8a5dd9c4a7 landed on base e9479997179428c84506eec19b1ecda79d3e044f as 17aa9f9f1d41e1300655d497b06bce2b7fa457e5. [Release 499099010](https://github.com/jasontfox/funraid/releases/tag/v0.25.2) uses annotated tag 3dbb75dac419a290679aa8b30ffe07b5f97ecb6b and notes SHA-256 7ff689142f9fd96e39e4734bda304363a57cd1850b5a4a95f3c7ca7751a9e583.

[Original attempt 6](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/6) jobs 160771592429 and 160771592450 tested 410f43c72598718dedc17f89c98612b9937912e4. Its tree eaa441daa36389c476005efd102155f6c7692b4a matches landed main. Both lanes passed 221 full tests. iOS 26 also passed 50 targeted tests with both screenshots verified. Earliest expiry is January 2, 2027 at 2:47:12 PM EST.

[Second rehearsal](https://github.com/jasontfox/funraid/actions/runs/52079307672/attempts/1) succeeded with uploads disabled. Only selection and gate ran. Both simulator and credential job pairs skipped without runners. No deployment occurred. Artifact 17963093578 has SHA-256 48624adb015f790f99f2083230618761c2235ab5bd72807f72907865c981a4a9. The next intended workflow number is 100 for build 1100.

## Live delivery

[Workflow 456963401, run 100, attempt 1](https://github.com/jasontfox/funraid/actions/runs/52079620270/attempts/1) paired with rehearsal 52079307672 and reused both original proofs. No new simulator jobs ran. [Upload job 161033447749](https://github.com/jasontfox/funraid/actions/runs/52079620270/job/161033447749) verified the tag, signed Funraid 0.25.2 (1100), checked package digest c2ae51ad8d527c7972bbcd5539a516650b8a6969bdc8d0c2088bd0691d609533 and used internal-only export for io.github.jasontfox.funraid. One upload acknowledgment was logged December 27, 2026 at 3:17:54 AM EST. Signing and build cleanup succeeded.

[Confirmation job 161035349271](https://github.com/jasontfox/funraid/actions/runs/52079620270/job/161035349271) verified Apple build c89e5027-1185-47f4-8c9b-22f527b439d6 uploaded December 27 at 3:18:42 AM EST. By 3:20:11 AM EST processing was valid, the exact en-US What to Test text matched, and the automatic internal group had access. Tester receipt remains unconfirmed. No retry or second upload occurred. Main is now eligible for protected maintenance PRs.
