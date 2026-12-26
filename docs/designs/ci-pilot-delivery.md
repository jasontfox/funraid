# Rehearse develop delivery before signing

## Problem and scope

The [develop gate](ci-develop-gate.md) can verify the original simulator jobs across identical Git trees. Manual dispatch still accepts just a release tag and can reach signing on its first request. A rerun checks its own history, while another dispatch can repeat a submission. Neither path confirms the exact TestFlight notes or group access.

Keep protected develop as the sole signing ref. Preserve the Internal TestFlight workflow ID 456963401, serialized queue, testflight environment, switch, pinned tools and build sequence. Stage the same dispatch interface on protected main before using it. No workflow writes to GitHub, creates tags, publishes releases or changes group membership. This tooling change grants no delivery authority.

## Proposed architecture

### Confirm owner intent

Replace release_tag with full commit, version without v, optional source_run, dry_run defaulting to true and optional dry_run_id. Validate before selecting tests and repeat at the gate. Require jasontfox as actor and triggering actor on the canonical workflow and repository. Require the latest attempt on protected develop, the supplied commit at its exact tip and an annotated vX.Y.Z tag pointing directly to it. Require the workflow and policy approved on main, allowing only verified version setting edits. Match both app versions and nonempty, tester-safe UTF-8 release-notes/X.Y.Z.md in the tagged tree. Use the same text for GitHub and en-US What to Test.

### Rehearse without credentials

A dry request must omit dry_run_id. Reuse the existing bounded simulator search. A missing automatic source runs the affected lane fresh. An explicit source must prove both lanes on the exact tree or fail before any Mac work. Run the same independent gate on skipped and fresh jobs. Record the exact tag object, tree, policy, version, notes digest, requested source and original verified proof identities in a short-lived, single-file JSON artifact tied to the gate job and attempt. Never enter the signing or notes environment. A dry pass requires both environment jobs skipped.

### Authorize one live submission

Only a separate owner dispatch with dry_run explicitly false and a matching successful dry_run_id can reach signing. Require the exact dry workflow, latest attempt, inputs, skipped environment jobs, verified artifact and original sources. Recheck original proofs, including any jobs executed by the dry run itself. Never sign on changed or unavailable evidence. Require a new rehearsal if it expires.

Preserve serialization. Before signing and again before upload check the active run, exact tag and tip, switch, evidence, dry record and all prior dispatch attempts at that commit. Reject incomplete history and any possible prior upload. Require a full rerun for a retry after a proven pre-upload failure. Reserve build 1000 plus the live workflow run number, above the owner-confirmed baseline 1033. A gap is harmless. Record the intended build before upload. Keep the [archive checks](../../.github/scripts/internal-testflight.sh) and detached tag checkout, verify the archive identity and digest again before upload, and clean up on failure or success.

### Confirm the exact build

A separate environment job uses only App Store Connect API credentials after successful upload. Resolve Funraid by bundle ID, exact iOS version and build number. Wait a bounded time for a valid, unexpired internal-only build. Create or update the [build localization](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds-_id_-betabuildlocalizations) and read back the exact en-US text. Require [internal testing](https://developer.apple.com/documentation/appstoreconnectapi/internalbetastate) and prove the exact build belongs to the sole [internal group with access to all builds](https://developer.apple.com/documentation/appstoreconnectapi/betagroup/attributes-data.dictionary). Ambiguous or missing groups block confirmation. Never edit membership. Report processing, notes, group availability and tester receipt separately. Receipt is optional.

## Alternatives and risks

An operator checklist alone cannot bind live inputs to a previous rehearsal. Reusing the original jobs keeps dry and live checks on the same evidence. A separate metadata job allows recovery without rebuilding. If Apple accepted a build but verification failed, reconcile the exact Apple build and repair only metadata in App Store Connect. Never rerun the upload. Retain only sanitized identifiers, timing, digests and outcomes. Keep keys, bearer tokens and raw Apple responses out of logs and artifacts.

## Rollout and acceptance

Exercise offline fixtures without credentials, including wrong-tree explicit evidence, changed notes, stale or missing rehearsal, duplicate uploads, partial history and delayed Apple processing. Verify the tooling through a develop PR, its push, a release/* promotion PR to main and main-to-develop reconciliation. Require fresh coverage on changed policy and verified reuse after reconciliation. Keep the application change separate. Only after promotion, prepare the approved 0.25.1 System Log fix and notes. Require owner authorization before publishing a tag or release and separate authorization before live delivery. Rehearse an invalid explicit source and a valid dry request before any live submission. To back out, pause the switch, drain outstanding attempts and reconcile Apple before restoring the last verified workflow via protected PR.
