# Rehearse develop delivery before signing

## Problem and scope

The [develop gate](ci-develop-gate.md) can verify the original simulator jobs across identical Git trees. Manual dispatch still accepts just a release tag and can reach signing on its first request. A rerun checks its own history, while another dispatch can repeat a submission. Neither path confirms the exact TestFlight notes or group access.

## Goals and non-goals

Bind every submission to a verified rehearsal and confirm the resulting build in TestFlight. Keep protected develop as the sole signing ref. Preserve the Internal TestFlight workflow ID 456963401, serialized queue, testflight environment, repository upload switch TESTFLIGHT_UPLOAD_ENABLED, pinned tools and build sequence. Stage the same dispatch interface on protected main before using it. No workflow writes repository contents, refs or statuses, creates tags, publishes releases or changes group membership. This tooling change grants no delivery authority.

## Proposed architecture

### Confirm owner intent

Replace release_tag with full commit, version without v, optional source_run, dry_run defaulting to true and optional dry_run_id. Validate before selecting tests and repeat at the gate. Require jasontfox as actor and triggering actor on the canonical workflow and repository. Require the latest attempt on protected develop, the supplied commit at its exact tip and an annotated vX.Y.Z tag pointing directly to it. Require the workflow and policy approved on main, allowing only verified version setting edits. Match both app versions and nonempty UTF-8 release-notes/X.Y.Z.md in the tagged tree. Use the same text for GitHub and en-US What to Test.

### Rehearse without credentials

A dry request must omit dry_run_id. Reuse the existing bounded simulator search. A missing automatic source runs the affected lane fresh. An explicit source must prove both lanes on the exact tree or fail before any Mac work. Run the same independent gate on skipped and fresh jobs. Record the exact tag object, tree, policy, version, notes digest, requested source and original verified proof identities in a single-file JSON artifact tied to the gate job and attempt. Retain the artifact for seven days. Reject it when GitHub marks it expired, when its expiry time passes or when seven days have elapsed since creation, whichever comes first. Never enter the signing or notes environment. A dry pass requires both environment jobs skipped.

### Authorize one live submission

Only a separate owner dispatch with dry_run explicitly false and a matching successful dry_run_id can reach signing.

- Copy the numeric Actions run ID from the rehearsal summary or its /actions/runs/ID URL. Resolve that ID through the GitHub API and use only the artifact named dry-proof-ATTEMPT from its latest successful attempt. Reject if the latest attempt failed.
- Require the dry commit, version and source_run to equal the live inputs exactly, including an omitted source. Require the recorded tag object, tree, policy and notes digest to equal the freshly resolved live values.
- Require repository 1485204703 and workflow 456963401 at .github/workflows/internal-testflight.yml, workflow_dispatch on protected develop at that SHA, jasontfox as both run actors and dry_run=true in the verified gate record. Verify the latest attempt, skipped environment jobs, artifact and original sources.
- Recheck original proofs, including any jobs executed by the dry run itself. Never sign on changed or unavailable evidence. Require a new rehearsal if it expires.

Preserve serialization. Before signing and again before upload check the active run, exact tag and tip, switch, evidence, dry record and all prior dispatch attempts at that commit. Reject incomplete history and any possible prior upload. Require a full rerun for a retry after a proven pre-upload failure.

Reserve build 1000 plus the live workflow run number. Block before signing and upload unless the computed build exceeds the owner-confirmed baseline 1033. The owner confirmed 1033 as the last accepted build with no uploads outstanding and no alternate signing path. Record this floor in the reviewed guard. Do not reuse numbers consumed by tests or rehearsals. Record the intended build before upload. Keep the [archive checks](../../.github/scripts/internal-testflight.sh) and detached tag checkout, verify the archive identity and digest again before upload, and clean up on failure or success.

### Confirm the exact build

The pilot requires CI evidence of availability. The existing manual runbook cannot produce that readback in CI. Keep Apple verification independent of the upload guard. A separate environment job uses only App Store Connect API credentials after successful upload. Resolve Funraid by bundle ID, exact iOS version and build number. Wait a bounded time for a valid, unexpired internal-only build. Create or update the [build localization](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds-_id_-betabuildlocalizations) and read back the exact en-US text. Require [internal testing](https://developer.apple.com/documentation/appstoreconnectapi/internalbetastate) and prove the exact build belongs to the sole [internal group with access to all builds](https://developer.apple.com/documentation/appstoreconnectapi/betagroup/attributes-data.dictionary). Ambiguous or missing groups block confirmation. Never edit membership. Report processing, notes, group availability and tester receipt separately. Receipt is optional.

## Alternatives

An operator checklist alone cannot bind live inputs to a previous rehearsal. Reusing the original jobs keeps dry and live checks on the same evidence. A summary alone can be overwritten on rerun and provides no downloadable artifact digest. The attempt-specific artifact binds the recorded inputs to a single gate. A queue alone serializes duplicate requests but still allows both to submit. Checking earlier uploads inside the queue prevents the second submission. Polling Apple inside the upload job would blur upload success and metadata failure. A separate job keeps those outcomes distinct.

## Risks and mitigations

If Apple accepted a build but verification failed, reconcile the exact Apple build and repair only metadata in App Store Connect. Never rerun the upload. Retain only non-secret identifiers, timing, digests and outcomes. Keep keys, bearer tokens and raw Apple responses out of logs and artifacts.

## Rollout and acceptance

Exercise offline fixtures without credentials, including wrong-tree explicit evidence, changed notes, stale or missing rehearsal, duplicate uploads, partial history and delayed Apple processing. Verify the tooling through a develop PR, its push, a release/* promotion PR to main and main-to-develop reconciliation. Require fresh coverage on changed policy and verified reuse after reconciliation. Keep the application change separate. Only after promotion, prepare the approved 0.25.1 System Log fix and notes. Require owner authorization before publishing a tag or release and separate authorization before live delivery. Rehearse an invalid explicit source and a valid dry request before any live submission. To back out, pause the switch, drain outstanding attempts and reconcile Apple before restoring the last verified workflow via protected PR.

## Detailed Implementation Plan

All script paths below are relative to .github/scripts/. Use Python 3.9-compatible standard library code. Keep PR and push selection unchanged. Work in parallel on the three boundaries below, then run independent negative tests on the integrated changes.

### Phase checkpoints

1. Build delivery.py and the Apple helper with their tests in parallel. Prepare workflow and history edits independently, keeping them uncommitted until the helpers pass their targeted suites. Commit the helpers and tests first with the current workflow still active. Require the full offline evidence suite to pass on that revision.
2. Integrate the workflow, archive and history changes together after both helpers pass. Require the complete suite, shell and workflow validation below before opening a PR.
3. Require independent hosted verification through reconciliation before preparing the ordinary pilot. Never dispatch against an intermediate revision.

### Dispatch and proof builder

Create delivery.py and test_evidence_delivery.py. Extend evidence.py EVENTS, verify_evidence.py verify_run and shadow_proof.py acquisition to permit lane 26 on develop dispatch alongside 27. Only accept a dispatch proof with explicit commit, no PR parents, develop branch and matching SHA. Keep dispatch out of automatic historical search. Adjust corresponding test_evidence.py, test_evidence_verifier.py and test_evidence_shadow_proof.py negatives for the expanded event set.

Use delivery.py select, gate and guard. Pass inputs as environment strings COMMIT, VERSION, SOURCE_RUN, DRY_RUN, DRY_RUN_ID and UPLOAD_ENABLED from vars.TESTFLIGHT_UPLOAD_ENABLED. Accept only literal true or false, lowercase full SHA, canonical three-part version with no leading zeros, and empty or positive decimal IDs up to 19 digits. Require the actual event payload inputs to agree with these values, normalizing absent optional IDs to empty.

- Reuse ci_gate.active and checkout, ci_shadow.run_identity and branch_tip, and shadow_proof.api and fetch. Check exact protected refs/heads/develop and workflow ref and SHA, event and run head. Fetch current main and compare same_policy. Require an annotated tag from git/ref/tags/vVERSION and git/tags/OBJECT whose direct target is this commit. Match local tag object, type and peeled commit.
- Require both MARKETING_VERSION settings and read the ordinary mode 100644 notes blob from Git. Reject empty, multiline control characters other than LF, invalid UTF-8, more than 4000 characters or more than 16000 bytes. Strip only the final LF for display. Record SHA-256 of raw bytes. Re-read all run and ref identities after proof checks.
- Dry select uses ci_gate.selection with changed false, or verifies the explicit completed original source directly through shadow_proof.proof for both lanes, even outside the latest 20. Require canonical actor and event, prior completion before run creation, exact tree and unexpired proof. Output lane26 and lane27 as fresh or RUN.ATTEMPT.JOB.
- Gate receives LANE26 and LANE27 and validates selector and simulator records through ci_gate.jobs. Reverify each source by ID and skipped job with no runner and no steps. Use ci_gate.fresh with current tuple for executed jobs.
- Write RUNNER_TEMP/dry.json only after dry gate success. Include schema 1, dry_run true, run ID and attempt, commit, version, source_run, tag object, tree, raw policy digest, notes digest and both original RUN.ATTEMPT.JOB strings. A fresh job records this dry run and job. Print the rehearsal ID and source links.
- Capture the dry proof from the gate step named Upload rehearsal evidence using the pinned upload-artifact action. Require exactly one dry-proof-ATTEMPT artifact with dry.json only. Reuse verify_artifact, verify_upload, log_lines, read_archive and strict decode. Limit archive and expanded file to 1 MiB. Use the gate job interval and successful upload step interval. Check authenticated latest attempt jobs, including selector and gate success, and both skipped environment jobs. Reject unknown fields and type mismatches.
- Live select, gate and both guard invocations must reproduce the rehearsal checks. Revalidate the original proofs. For fresh rehearsal jobs allow only that exact dry dispatch with explicit commit. Otherwise require the original prior PR or push jobs predating rehearsal. Require original attempt and job IDs, recheck dry run metadata and compare all live inputs and identities as specified above.
- Output those two references at selection. Require matching skipped simulators at live gate and guard. Guard also requires the successful current gate in this attempt. Reject dry guard calls. Use fixed error codes and sanitized job summaries, never raw exceptions or input text.

### Workflow and history builder

Edit .github/workflows/internal-testflight.yml, internal-testflight.sh and testflight-rerun.py. Update test_evidence_parity.py and create test_evidence_history.py. Update docs/internal-testflight.md with owner procedure and recovery.

1. Add five manual inputs. Commit and version are required strings. Both optional run IDs default to empty strings. Use a required boolean dry_run default true. Map GitHub input commit to COMMIT and similarly uppercase the other inputs. Run the existing select and always-reporting gate for all events. For workflow_dispatch call delivery.py instead of ci_gate.py. Enable tag fetching in these checkouts. Both simulator jobs depend on explicit fresh as for PRs. Remove the dispatch shortcut. Add the dry-only upload step to the gate with seven-day retention and no overwrite.
2. Upload needs gate and requires success, explicit live dispatch, the existing protected develop conditions, both owner actors and enabled switch. Add pull-requests read to existing read permissions to inspect source PRs. Check out the exact SHA with full history and tags. Derive RELEASE_TAG as v plus the version input, retaining detached checkout checks. Run delivery.py guard then testflight-rerun.py before prepare and again before Upload to App Store Connect in steps without environment secrets. Give GH_TOKEN only to verification steps. Pin Xcode build 27B52 and SDK 27.2. Require build above 1033, log it, check a single app in the archive and retain all existing checks. Record a deterministic SHA-256 over sorted archive relative paths, modes and file contents or symlink targets and verify it before upload. Preserve cleanup.
3. In testflight-rerun.py inspect workflow_dispatch runs for the same workflow and head SHA using the runs endpoint. Require complete results including current ID, maximum 100. Check all earlier attempts of this run and all attempts of other dispatches for this commit. Reject concurrent, unknown or incomplete history. Each prior attempt needs exactly the two Linux jobs, both simulator jobs, Upload internal TestFlight build and Confirm internal TestFlight build. Require unique completed job records bound to run, attempt and SHA. Reject evidence of any metadata execution or possible upload. Accept only an unassigned skipped upload with no steps or a failed or cancelled upload job with the single upload step explicitly completed and skipped. Do not automatically retry. Cover simultaneous requests, missing history, partial reruns, malformed records and previous upload.
4. Add Confirm internal TestFlight build on ubuntu-latest after successful live upload only, in testflight with contents read. Check out the exact tagged commit with disabled credentials. Pass only the existing three APP_STORE_CONNECT secrets to python3 -B .github/scripts/testflight_notes.py. Give it VERSION and GITHUB_RUN_NUMBER. Set a 25-minute timeout. Do not print raw inputs.

Hash the archive with SHA-256 over the concatenation of one compact JSON array per entry, each ending in LF. Use Python json.dumps with ensure_ascii=True and separators (",",":"). Sort by relative POSIX path, excluding the root. Include directories without walking symlinks. Each array contains relative path, integer lstat st_mode, type (dir, file or link) and value (empty string, lowercase SHA-256 of bytes or readlink string respectively). Reject other types. Store the digest outside the archive.

### Apple verification builder

Create testflight_notes.py and test_evidence_notes.py. Use [Apple’s token format](https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests) through runner Ruby OpenSSL and standard library JSON, minting short-lived ES256 team tokens with the key via stdin, never command arguments or disk. Only HTTPS api.appstoreconnect.apple.com/v1, no redirects, 20-second request timeouts, 1 MiB response bound. Use synthetic fixtures and mock token generation. Keep material and raw responses out of errors.

- Read tagged release-notes/VERSION.md with the same final LF rule. Resolve one app by bundle ID io.github.jasontfox.funraid. Query builds filtered by app, preReleaseVersion.version, preReleaseVersion.platform IOS and version equal to 1000 plus GITHUB_RUN_NUMBER. Verify the preReleaseVersion relationship and the build attributes version, processingState VALID, expired false and buildAudienceType INTERNAL_ONLY. Pin the first matching build ID. Reject ambiguity or pagination. Poll absent or processing results every 30 seconds within one 20-minute total budget.
- Read build betaBuildLocalizations. POST a missing en-US localization to betaBuildLocalizations with the builds relationship or PATCH its ID when whatsNew differs. Never change another locale. Verify exact readback. Require buildBetaDetail.internalBuildState IN_BETA_TESTING. Resolve a single internal group with hasAccessToAllBuilds true from apps/ID/betaGroups. Confirm membership by listing builds filtered by app, exact build ID and betaGroups. Only poll pending availability, never repeat a write automatically.
- Report the verified version, build number, build ID, upload timestamp, processing, notes and group outcomes and receipt unconfirmed. Test success, create, update, identical notes, wrong build, pagination, malformed responses, timeout, ambiguous group, unavailable membership and redaction. Fail closed on all unknown states.

#### API requests

Use the [Apple API specification](https://developer.apple.com/sample-code/app-store-connect/app-store-connect-openapi-specification.zip). Encode query keys and values with urllib.parse.urlencode. Use Bearer authorization and application/json. Validate resource type and ID in data, reject links.next when nonempty, and accept only one matching resource unless a polling or create case above explicitly allows zero. Treat IDs as opaque URL path components and quote with safe empty.

- GET /v1/apps with filter[bundleId]. Check attributes.bundleId. GET /v1/builds with filter[app], filter[version], filter[preReleaseVersion.version] and filter[preReleaseVersion.platform]. GET /v1/builds/ID/preReleaseVersion and check data.type preReleaseVersions and attributes.version and platform.
- GET /v1/builds/ID/betaBuildLocalizations. Match attributes.locale. POST /v1/betaBuildLocalizations with data.type betaBuildLocalizations, data.attributes containing locale and whatsNew, and data.relationships.build.data containing type builds and id. PATCH /v1/betaBuildLocalizations/LOCALIZATION with data.type betaBuildLocalizations, data.id and data.attributes.whatsNew. Repeat GET to verify.
- GET /v1/builds/ID/buildBetaDetail for data.type buildBetaDetails and attributes.internalBuildState. GET /v1/apps/APP/betaGroups for attributes.isInternalGroup and hasAccessToAllBuilds. GET /v1/builds with filter[app], filter[id] and filter[betaGroups]. Require the exact pinned build in the result.

### Verification and delivery hold

Run python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py' in clean Linux and SSH macbook checkouts. Require bash -n on internal-testflight.sh and actionlint with only existing queue and xcode-27 exclusions. Inspect environment access and dry skip conditions. Keep workflow ID and run number sequence intact. Use the [gate rollout checks](ci-develop-gate.md) with release/ci-pilot-delivery for promotion. Record exact attempt and tree evidence on PRs. No dispatch or release for this tooling change.
