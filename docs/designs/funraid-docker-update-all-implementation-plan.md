# Docker Update All · 0.24.0

## Detailed Implementation Plan

Use the [reviewed design](funraid-docker-update-all.md) and existing Swift files. Modify only the paths named below. No new targets, dependencies, persisted queue, transport changes or file deletions. Workers share feature/docker-update-all in /workspace/source/funraid-ui. Commit owned paths separately and serialize pushes.

### 1. Model and coordinator

Worker A modifies Funraid/DockerReading.swift and Funraid/FunraidApp.swift. Land the state API first. B prepares the view and C prepares tests in parallel against this contract. Build and run DockerClientTests after the state checkpoint, then integrate B and C.

- Add an equatable DockerBatch with immutable generation UUID, DockerReading snapshot, ordered targets [DockerContainer] and exclusions with container and reason string. Use the design’s reason order on available rows, dockerUpdateNeedsCheck and DockerAction.update.isEligible. Leave other statuses out. Identify duplicates by opaque ID throughout. Present duplicate names with ID suffixes across targets and exclusions.
- Represent review, running(index starting at zero), stale review and finished as phases. Keep completed outcomes in target order as [DockerActionActivity.Result]. At finish the untouched suffix is Not attempted. Compute total and blocked counts from the frozen arrays.
- Expose private(set) dockerBatch: DockerBatch?, computed dockerBatchPreview: DockerBatch? (nil when no available rows), canReviewDockerBatch, reviewDockerBatch(), beginDockerBatch() returning a discardable Task<Void, Never>?, and dismissDockerBatch(). Guard review with a usable reading, profile, list context, at least one target and no open update sheet. Clear prior completed non-update activity on review. Dismiss only nonrunning phases.
- Begin only from review. Compare generation and the complete current snapshot and eligibility against the preview frozen at review. On mismatch or loading show stale review with Close and require reopening. Set running synchronously before launching a profile-owned task. Block checks, individual actions and recovery acknowledgment in dockerReadingIsUsable during any batch. Gate beginDockerAction explicitly before it can change activity. Suppress refreshDocker only during execution.
- Reuse runDockerAction for each target. Move dockerActionTask clearing to the two outer task closures with generation guards. Set dockerActivity to checkingContainer for the current target. Invoke the existing preflight, write, readback and diagnostics with a DockerActionConfirmation built from the frozen row. Retain canDispatch and additionally check the recovery gate before updating. A changed target yields changedBeforeDispatch. Never require detail selection for batch execution.
- After each await verify generation and task cancellation before changing state or starting another target. Append the terminal result, clear transient dockerActivity, continue only on confirmed or changedBeforeDispatch. End on all other results. If activity unexpectedly lacks a terminal result, stop as unconfirmed and retain the recovery gate. Reset batch on setProfile with the existing cancellation and generation change. Keep single-container behavior and replacement selection intact.

### 2. List and sheet

Worker B modifies Funraid/DockerView.swift. Use the existing sheet binding with batch content ahead of single activity. Route its dismissal to dismissDockerBatch and disable interactive dismissal while running. Do not show a transient single-update sheet in a batch. Keep Connection Settings flows intact.

1. Above Check for Updates show the design’s available count, blocked reason counts and primary arrow.up.to.line button. Use the preview even when disabled, and the existing partial, stale and permission warnings. Keep the toolbar refresh disabled while running.
2. Use a scrollable review with candidate names and runtime states, exclusions and reasons, service and interruption warnings, a primary confirmation with singular/plural count and Cancel. A stale review says “Docker changed. Close and review again.” The running sheet shows a labeled spinner with current target and one-based position.
3. At finish list every target. Use Updated for confirmed, Skipped with changed or missing explanation for changedBeforeDispatch, Failed with read, key or permission guidance for preflight and access errors, and Unconfirmed with WebGUI instructions for uncertain results. Label the untouched suffix Not attempted. Keep exclusions and Done. Retain long-name wrapping, accessible names, ordered labels and progress announcements.

### 3. Tests and verification

Worker C modifies FunraidTests/DockerClientTests.swift. Use injected readers, writers and held async responses like existing Docker tests. No network in XCTest. Assert exact ordered IDs and read/write counts.

- Cover empty, unknown, current, single, mixed, partial, paused, orphaned, missing identifiers, recovery blocks and duplicate displayed names. Verify count and reason precedence.
- Cancel review and change the snapshot during review. Expect zero writes. Double confirm and attempt competing refresh, Start, Stop, Update and digest check while held. Expect only the batch requests.
- Verify two successes with replacement IDs, one preflight and one readback per write. Skip missing, state/name/image changes and newly ineligible targets. Never include new targets.
- Inject denied access, failed preflight, lost acknowledgment, mismatched image and failed readback mid-run. Check stop position, recovery gate and untouched suffix. Switch profiles during preflight and a held write. No later old writes or old feedback may reach the new profile.

Run xcodebuild test -project Funraid.xcodeproj -scheme Funraid -destination "platform=iOS Simulator,id=$UDID" CODE_SIGNING_ALLOWED=NO first with -only-testing:FunraidTests/DockerClientTests then the full scheme over SSH macbook using /Applications/Xcode.app/Contents/Developer on iOS 26.5 and 27.2. Use temporary copies of /workspace/source/funraid/scripts/unraid-api-mock/scenarios/docker-update-success.json with the shipping dashboard query and synthetic rows to exercise review, cancel, progress and results. Check accessibility sizes and disabled actions. Verify guest identity before repeating the read-only Docker query on the confirmed funraid-dev guest over authorized private HTTP. No live writes or production. Record results separately in the PR.

### 4. Delivery

Delivery worker updates both app configurations in Funraid.xcodeproj/project.pbxproj to 0.24.0 and 30 and adds the roadmap entry in docs/feature-iteration-plan.md. Open a PR to develop with version and What to Test. Require green PR checks and verified sync of 0.23.0. Verify the merge tree, create annotated v0.24.0 on the integration merge and dispatch internal-testflight.yml on protected develop with release_tag=v0.24.0 while it matches the tag. Verify the signed version, CI build and upload. Report processing and tester confirmation separately. Follow the release/0.24.0 PR into main, verify the remote merge tree, publish the GitHub release and sync develop. Stop for failed verification or changed refs.
