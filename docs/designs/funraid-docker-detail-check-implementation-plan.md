# Check from Docker detail · 0.25.0

## Detailed Implementation Plan

Use [the reviewed behavior](funraid-docker-detail-check.md). Builders work in /workspace/source/funraid-ui on feature/docker-detail-check. Modify only the files named below. No new files in the repository, dependencies, request paths, state variables, or deletions. Commit owned files separately and serialize pushes.

### 1. Add the button and tests in parallel

A modifies Funraid/DockerView.swift. Extract the existing check button and status switch into private SwiftUI views in this file. Both accept FunraidState. The button accepts a Boolean for detail scope and the feedback view takes an openConnection closure. Keep the Update All preview and summary in DockerView. Pass the existing editingConnection setter from inventory and openConnection callback from detail. Keep the list’s empty and busy conditions.

- The shared button reads dockerUpdateCheckStatus == .checking, calls beginDockerUpdateCheck once per tap, and keeps the existing ActionButtonStyle, disabled rule and announceActionProgress modifier. On detail add the accessibility hint “Checks all containers on this server.” and display the same sentence as a wrapping secondary footnote immediately below. Hide the duplicate caption from VoiceOver. No detail hint on inventory.
- Insert the button and feedback immediately after updateActions(for:) in the selected container’s Actions section, before the runtime-state switch. Use the exact existing feedback switch, copy, styled recovery buttons and permission instructions. Leave unavailable detail unchanged. Avoid an extra section inside a list row. Reuse all state in FunraidApp.swift unchanged. Build the view against current main’s app target.

B modifies FunraidTests/DockerClientTests.swift. Use existing actionState(with:), FixtureProtocol and checkAcknowledgment. Test with injected replies only. Run tests on the current state code while A migrates the view.

- Start from selected detail, hold the check response, deselect to inventory, reject a duplicate check and Update All review, reselect before releasing and verify shared completion. Use waitForRequests, releaseNext and deferred resumeReplies as in testDockerUpdateCheckSerializesWritesAndSupersedesOlderReads. Confirm exactly one digest call, one initial inventory request and one reload, changed status on two rows and zero image mutations.
- Start while a paused orphan with unknown update status is selected. Return a successful readback with the same name under a different ID. Assert the original ID remains selected but selectedDockerContainer is nil and the new row appears in inventory. Confirm the check remains available from the list after clearing selection.
- Exercise denied access with detail selected, assert feedback still visible in state after returning to the list and no reload. Retain existing failed reload, profile reset, unsupported check, unknown status, action lock and batch regression tests.

### 2. Verify integrated behavior

B runs the Docker suite then full scheme over SSH macbook with DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer. Clone available iPhone 17 Pro on iOS 26.5 and iPhone 18 Pro Max on 27.2 using xcrun simctl clone. For each returned UDID run xcodebuild test -project Funraid.xcodeproj -scheme Funraid -destination "platform=iOS Simulator,id=$UDID" CODE_SIGNING_ALLOWED=NO with -only-testing:FunraidTests/DockerClientTests then without that filter. Use isolated archives and remove disposable devices after verification.

C uses Xcode simulator signing with a temporary out-of-tree XCUITest harness. Follow Direct HTTPS for Funraid in /workspace/source/funraid/scripts/unraid-api-mock/README.md. Copy scenarios/docker-update-success.json outside the repo. Replace the dashboard match with arrayDashboardQuery from Funraid/UnraidClient.swift stripped of Swift indentation. Replace the update rule with the exact refreshDockerDigests mutation from that file without variables and one delayed true data response. Use the initial inventory row marked current and the same row marked available for subsequent reads. Capture mock-only screens in /tmp/funraid-ui/detailshots.

Verify the scope hint and caption, busy button, navigation both ways during a held check, one digest and one readback, refreshed Update button, no installation and no detail Update All. Repeat at accessibility text size. Remove listeners, certificates, simulator and temporary sources. Check guest identity at the known funraid-dev login before the authorized private HTTP inventory read without redirects or proxy. No live mutations or production access. If the Docker socket remains unavailable, record that separately from the synthetic results.

### 3. Deliver

The delivery worker updates both app configurations in Funraid.xcodeproj/project.pbxproj to 0.25.0 and build 31. Record scope and evidence in docs/feature-iteration-plan.md, docs/designs/funraid-docker-detail-check.md and docs/designs/funraid-ui-improvements.md. Open a PR to develop with version and What to Test for both entry points. Wait for sync of 0.24.0 and passing checks. Verify the merged tree before creating annotated v0.25.0 on the develop integration merge. Check the remote peeled tag and protected develop tip both match the tested SHA and dispatch internal-testflight.yml on develop with release_tag=v0.25.0. Confirm CI’s signed version, build and upload and report Apple processing and tester evidence separately. Use a release/0.25.0 PR into main with a merge commit, verify its tree against the tag, publish the GitHub release and sync main to develop. Stop for changed refs or failed verification.
