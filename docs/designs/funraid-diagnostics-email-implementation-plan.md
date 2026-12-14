# Funraid diagnostics email implementation plan

[Accepted design](funraid-diagnostics-email.md) · [Apple platform validation](funraid-diagnostics-email/platform-validation.md) · [Feature iteration workflow](../feature-iteration-plan.md)

Implement from `feature/diagnostics-email` at `e04db25` after the coordinator resolves material findings from the independent Goldfish plan reviews. Start three workers concurrently on separate worktrees at that baseline. Use the contracts below in each worktree. Share compile errors and contract mismatches with the integrator. Merge the three lane commits into the feature branch before testing the complete app. Each worker supplies their commit, tests and any verification gaps. The integrator owns Xcode registration, conflict resolution, final builds, simulator evidence and docs. Branch and worktree names can follow the repository conventions.

## Detailed Implementation Plan

### File ownership and checkpoints

| Owner | Exact files | Checkpoint |
| --- | --- | --- |
| A | Create `Funraid/DiagnosticsReport.swift` and `FunraidTests/DiagnosticsReportTests.swift` | Frozen data contract, allowlisted classification, history and formatter tests ready to register |
| B | Modify `Funraid/FeatureLoad.swift`, `Funraid/FunraidApp.swift`, `Funraid/ConnectionView.swift`; create `FunraidTests/DiagnosticsStateTests.swift` | Accepted failure hooks wired to the actual view and state entry points, lifecycle tests ready to register |
| C | Create `Funraid/DiagnosticsReview.swift` and `FunraidTests/DiagnosticsReviewTests.swift` | Root shell, review and native handoff ready to register with injected handoff tests |
| Integrator | Modify `Funraid.xcodeproj/project.pbxproj` and this plan | Register the two new app sources and three new test sources in their respective targets. Run and record integration checks. |

The app continues to build at the approved-plan baseline. The first integrated Swift checkpoint is the merged lanes plus project registration, since the state and root shell are compiled together. The integrator runs the three targeted test suites at this checkpoint, then the full verification matrix. Keep generated build products, logs and screenshots outside tracked code. Ship no dependency, deployment, CI, entitlement, signing or client schema changes.

### Shared Swift contracts

A defines these internal, value-type contracts. `DiagnosticOperation` and `DiagnosticCategory` are `Hashable, Sendable`. `DiagnosticReport` and `DiagnosticEnvironment` are `Equatable, Sendable`. `DiagnosticHistory` is a `Sendable` value with private mutable storage and no references to live app state. B synchronously mutates it on `FunraidState`'s main actor. C uses immutable snapshots and performs every handoff on the main actor. Use Swift 6 isolation with no unchecked sendability or concurrency overrides.

```swift
DiagnosticHistory.init()
DiagnosticHistory.isEmpty: Bool
DiagnosticHistory.record(_ operation: DiagnosticOperation, category: DiagnosticCategory, at instant: ContinuousClock.Instant)
DiagnosticHistory.makeReport(environment: DiagnosticEnvironment, at instant: ContinuousClock.Instant) -> DiagnosticReport
DiagnosticEnvironment.init(appVersion: String?, appBuild: String?, iOSVersion: OperatingSystemVersion)
DiagnosticEnvironment.current() -> DiagnosticEnvironment
DiagnosticCategory.classify(_ error: any Error) -> DiagnosticCategory?
DiagnosticReport.recipient: String
DiagnosticReport.subject: String
DiagnosticReport.body: String
```

B provides `FunraidState.hasDiagnosticFailures: Bool`, computed from observed history, and `FunraidState.makeDiagnosticReport() -> DiagnosticReport`. C captures the existing `state.generation: UUID` synchronously with the report. B alone edits the app declaration, delegating the entire old window content to `DiagnosticsRoot(state: state)`, supplied by C. This moves the existing navigation root to the presentation lane so it can own the global inset and review sheet. Keep one navigation root and carry its startup task, theme, navigation title and profile branching into the move. Production passes default dependencies in all cases.

### Lane A · operations, classification, and formatting

Use a flat `DiagnosticOperation` enum with the following cases and fixed display labels. Match the operation at the call site. Never derive it from an error or a server field.

| Cases | Feature label | Operation labels in case order |
| --- | --- | --- |
| `loadConnection`, `validateConnection`, `verifyConnection`, `saveConnection`, `removeConnection` | Connection | Load profile, Validate connection, Verify connection, Save profile, Remove profile |
| `readDashboard` | Dashboard | Refresh |
| `readOverview`, `readShares`, `readPlugins`, `readVirtualMachines`, `readDocker`, `readStorage`, `readParityHistory`, `readNotifications`, `readPower`, `readSystemLog`, `readBootDevices`, `readRemoteAccess` | Server Overview, Shares, Plugins, Virtual Machines, Docker, Storage Detail, Parity History, Notifications, Power, System Log, Boot Devices, Remote Access respectively | Read |
| `readNetworkInterfaces`, `readReportedServices` | Network and Services | Read interfaces, Read reported services |
| `readSettingsIdentity`, `readSettingsLicense`, `readSettingsTime`, `readSettingsRoles`, `readSettingsWebGUI` | Server Settings | Read identity, Read license, Read date and time, Read API roles, Read WebGUI |
| `dockerStart`, `dockerStop`, `dockerUpdate` | Docker | Start, Stop, Update |
| `archiveNotification`, `markNotificationUnread` | Notifications | Archive, Mark unread |
| `saveWebGUITheme` | Server Settings | Save WebGUI theme |
| `stopArray`, `startParity`, `pauseParity`, `resumeParity`, `cancelParity` | Array Management | Stop array, Start parity check, Pause parity check, Resume parity check, Cancel parity check |

Skip ordinary Array Start because that action is deferred. Use the same parity Start operation for either correction option.

| `DiagnosticCategory` case and report label | Typed inputs |
| --- | --- |
| `connectionInput` · Connection input | `UnraidError.invalidAddress`, `.invalidKey` |
| `profileStorage` · Local profile storage | Every `ProfileStoreError` |
| `unreachable` · Unreachable | `UnraidError.unreachable` |
| `timeout` · Timeout | `UnraidError.timedOut` and `URLError.timedOut` |
| `tlsTrust` · TLS trust | `UnraidError.untrustedCertificate`; for `URLError` use `.secureConnectionFailed`, `.serverCertificateHasBadDate`, `.serverCertificateUntrusted`, `.serverCertificateHasUnknownRoot`, `.serverCertificateNotYetValid` |
| `redirect` · Redirect | `UnraidError.redirected` |
| `authentication` · Authentication | `UnraidError.rejectedKey`, `NotificationActionError.rejectedKey`, `WebGUIThemeSaveIssue.rejectedKey` |
| `permissions` · Permissions | `UnraidError.insufficientPermissions`; typed `.permissionRequired` from Server Overview, Shares, Plugins, Virtual Machines, Docker, Storage Detail, Parity History, Notifications, Network and Services, Power, System Log, Boot Devices, Server Settings and Remote Access read errors; `DockerActionError.writePermissionRequired`, `NotificationActionError.permissionRequired`, `WebGUIThemeSaveIssue.permissionRequired` |
| `compatibility` · Compatibility | `UnraidError.unknownVersion`, `.unsupportedVersion(_)` |
| `unexpectedResponse` · Unexpected response | `UnraidError.unexpectedResponse`, `DecodingError`, `SystemLogReadError.oversized` |
| `actionUnconfirmed` · Action unconfirmed | `DockerActionError.unconfirmed`, `NotificationActionError.unconfirmed`, `WebGUIThemeSaveIssue.unconfirmed`; B maps terminal activity phases below |
| `other` · Other | Generic typed `.unavailable` committed as a read error and every remaining unapproved cause, including unlisted `URLError` cases |

Return nil for `CancellationError` and `URLError.cancelled`. No associated text, response field, HTTP status or new transport plumbing enters this implementation. Never access descriptions, localized text, userInfo or error reflection in A.

Use a private array ordered by most recent acceptance, with at most 20 entries. Identity is `(operation, category)`. For a duplicate anywhere in the array update its instant and move it to the front. Store the counter saturated at 1000 and render counts 1 through 999 as digits and 1000 as `999+`. Remove the last entry when inserting a distinct twenty-first record. Equal instants follow commit order.

Use `ContinuousClock.now` in production and injected instants in tests. Compute whole elapsed minutes from the most recent occurrence, clamp negative durations to zero, and use `24h+` from 1,440 minutes. No absolute timestamp, time zone or locale-specific number formatting enters the report. Read app metadata from the bundle's `CFBundleShortVersionString` and `CFBundleVersion` and the iOS tuple from `ProcessInfo.processInfo.operatingSystemVersion`. Allow app values containing one through three dot-separated groups of one through nine ASCII digits; otherwise use `Unavailable`. Use three numeric iOS components with range `0...999999999` each, or `Unavailable` for an invalid tuple.

Fixed recipient is `funraid.dev@gmail.com` and subject is `Funraid diagnostics`. Use this body layout with LF separators and one trailing LF.

```text
Funraid diagnostics format 1
Funraid version: 1.2.3
Funraid build: 42
iOS version: 26.5.0

Recent failures
- Dashboard / Refresh / Timeout / 3m / 2 occurrences
```

Use `1 occurrence` for singular and `No reportable errors recorded.` below the heading for empty history. Budget the whole UTF-8 body at 4096 bytes. Include newest complete rows first, reserving room for `Older failures omitted.` plus LF whenever a row will be dropped, and drop the oldest complete rows until the body fits. Factor the complete-line budgeter into an internal pure helper taking header, rows and byte limit so tests can exercise truncation with synthetic long rows and a smaller budget. Only the fixed formatter can construct a report.

### Lane B · accepted failure capture

Add observed private `diagnosticHistory = DiagnosticHistory()` and a private `recordDiagnostic(_ operation: DiagnosticOperation, category: DiagnosticCategory?, generation requestedGeneration: UUID)` guarded by current generation, a nonnil category and `!Task.isCancelled`. Add `diagnosticNow: @MainActor () -> ContinuousClock.Instant = { .now }` to the existing state initializer. Bind diagnostics to the existing `generation`. In `setProfile(_:reading:)`, replace the history synchronously in the same actor turn that changes the token. A failed save or removal preserves history. A new process starts with empty history.

- **Startup and submitted connection.** Add defaulted `@MainActor` initializer seams `loadProfile: () throws -> ServerProfile?`, `saveProfile: (ServerProfile) throws -> Void`, `deleteProfile: () throws -> Void`, and `verifyConnection: (ServerProfile) async throws -> DashboardReading` as optional overrides. Default to the current Keychain store and client calls. At accepted startup failure record `.loadConnection`. In `connect(address:enteredKey:)` track the current stage across synchronous profile validation, dashboard candidate verification including the missing-version guard, and save. Snapshot the generation before work. Recheck it and cancellation immediately before save and before any reportable throw. A superseded attempt throws `CancellationError`. Record the stage and classified cause immediately before rethrowing the original current error. In `ConnectionView`, snapshot generation before submission, keep the existing cancellation handling, and ignore stale catch completions before writing `errorMessage`. Do not record disabled or unsubmitted form input. Record `.removeConnection` before rethrowing a failed current delete, at the same synchronous boundary. Neither success nor retry pre-clears history.
- **FeatureLoad.** Add `var onCommittedFailure: (@MainActor (any Error) -> Void)?`. Add `recordDiagnosticRead: Bool = true` and `onSuppressedFailure: (@MainActor (any Error) -> Void)? = nil` as trailing refresh parameters. Invoke exactly one closure after committing `self.error` inside the existing task/revision guard. When `recordDiagnosticRead` is true invoke the configured closure. Otherwise invoke the per-request suppressed callback if present. In both modes filter typed cancellation before callbacks, preserving existing load and cancellation display semantics. A shared waiter returns the existing task value and gets no second callback. Every write-owned preflight or verification load with recording suppressed uses `superseding: true` so it starts its own revision and owns its failure callback. Ordinary readers can join that task without changing the initiating request’s attribution. Keep the reader `@Sendable`; the callbacks execute on the main actor. Install weak state callbacks once at the end of the state initializer for all 19 loaders. Match operation to each loader or section using the operation table, including `overview`, `shares`, `plugins`, `virtualMachines`, `docker`, `storageDetail`, `parityHistory`, `notifications`, `networkInterfaces`, `reportedServices`, `power`, `systemLog`, `bootDevices`, `remoteAccess`, and the five `ServerSettingsGroup` cases. The state callback uses the current token synchronously after the load revision guard. Every loader is reset synchronously by `setProfile`, so an old revision cannot use the new token. B uses suppressed callbacks only to extract a typed cause local to a single attempt. No raw errors are retained in diagnostics history.
- **Dashboard.** Add `recordsDiagnosticRead: Bool = true` to `readDashboard`. Add `.readDashboard` after assigning `refreshError` in the current failure branch. The ordinary `refresh()` path keeps the default, including a user refresh during reconciliation whose dashboard error is actionable independently. Pass false to both `runArrayAction` preflight calls and to the `verifyArray` loop. The direct parity corroboration fetch has no diagnostic callback. Existing revision, fallback and stale-reading behavior stays in place.
- **Docker.** Suppress diagnostic reads on both superseding loads in `runDockerAction`. After publishing a terminal phase, record exactly once against the selected Docker operation. `.rejectedKey` and `.unconfirmed(.refreshRejectedKey)` map to authentication. `.readPermissionRequired`, `.writePermissionRequired` and `.unconfirmed(.refreshDenied)` map to permissions. For `.preflightFailed`, use the classified cause from that preflight's committed failure via `onSuppressedFailure`. No new event if no failure committed for that attempt. Other `.unconfirmed` results map to action unconfirmed. Skip `.confirmed`, `.changedBeforeDispatch`, already ineligible targets and cancellations. Keep existing write and verified-result handling.
- **Notifications.** After setting `notificationActionError`, record against Archive or Mark unread, using the classified accepted failure. Skip `.staleSource`, since the item becoming unavailable is an expected conflict. Skip canceled underlying work even if the existing UI converts it to an unconfirmed action. The trailing refresh loads the independently displayed notifications list after the write result is decided. Keep its diagnostic read enabled, including when both the action error and the independently retryable list error are committed. The refresh never verifies the outcome of the move.
- **WebGUI theme.** Suppress the write's preflight and readback diagnostics. A committed typed preflight failure that stops the write is the terminal save failure. Record its category via the suppressed callback captured for that attempt, after the generation and cancellation guard, while preserving the existing visible WebGUI read error. Skip a successful preflight with no usable theme, a changed baseline, and a successful readback including recovery from a thrown write. Record typed permission or key rejection after publishing the corresponding save issue. Record the published unconfirmed result exactly once after unsuccessful readback. A separate manual `refreshWebGUITheme` keeps read recording enabled.
- **Array management.** After `runArrayAction` and its existing fallback phase assignment in the task in `beginArrayAction`, inspect the final activity once under the writer, generation and cancellation guards. Map `.rejectedKey` to authentication, `.readPermission` and `.writePermission` to permissions, and `.unconfirmed` to action unconfirmed. For `.evidenceChanged`, record only if preflight committed a typed dashboard failure for the terminal attempt. Return this optional classified cause from `runArrayAction` to the wrapper; evidence-only changes and preflight delays that ended without a committed read are ordinary availability. Skip verified results, canceled/declined confirmation, ineligibility and mismatched writers. Recovery can later resolve a recorded unconfirmed outcome; it does not create a second write record, erase a previously accepted event or replay the mutation.

Retain subscriptions, retries, read results and write recovery in their existing owners. Use typed categories in the record helper, and leave active error formatting in the existing UI.

### Lane C · presentation and handoff

In `DiagnosticsReview.swift` implement `@MainActor struct DiagnosticsRoot: View` with `init(state: FunraidState)`. Move the current WindowGroup contents into this root. Put the proactive **Diagnostics** button on the root setup and dashboard Group's navigation toolbar in the leading position, with an explicit VoiceOver name. Omit it while loading the profile. Add one **Report error** button in the bottom `safeAreaInset` on the outside of the main `NavigationStack`. Show it when `state.hasDiagnosticFailures`; use a full-width strip using the existing Catppuccin Mocha `Color.mochaSurface` and leading text, and an explicit VoiceOver name. The inset remains in the layout across pushes, never obscures a page's controls, and stays behind any presented modal. Follow the [shared app styling](../architecture.md).

Both buttons create the same `DiagnosticReviewSession(report: DiagnosticReport, generation: UUID)` value and present the same sheet with an independent `NavigationStack`. The session is `Identifiable, Equatable, Sendable`, with a unique stored `id: UUID`, immutable report and generation. Never recreate a session on body recomputation. Dismiss on generation change or Cancel. Synchronously check current generation immediately before every pasteboard or mail handoff as well as before presenting a requested composer. If a native composer is already open, let it finish independently under the user's control and clear the invalidated review after dismissal. Always clear native composer presentation on its delegate completion, even for a stale generation. For a stale completion suppress status feedback and close the invalidated review when the composer is gone. No completion can restore an invalidated session.

Use `@MainActor struct DiagnosticHandoff` with injected `canSendMail: () -> Bool`, `copy: (String) -> Void`, `openURL: (URL, @escaping @MainActor (Bool) -> Void) -> Void`. A main-actor `@Observable final class DiagnosticReviewModel` owns a `session`, fixed visible status `String?` and `composerReport: DiagnosticReport?`. Its initializer is `init(session: DiagnosticReviewSession, currentGeneration: @escaping @MainActor () -> UUID, handoff: DiagnosticHandoff)`. Expose `copyReport()`, `copyAddress()`, `compose()`, `openEmailApp()` and `finishComposer(_ outcome: DiagnosticComposerOutcome)`. `DiagnosticComposerOutcome: Sendable` has `.cancelled`, `.saved`, `.sent`, `.failed`. View code reads model state, presents its composer payload and invokes these methods. The model gates all actions and the external open completion on generation, and checks current composer availability when composing. Native and fake mail consume the identical report without rebuilding it.

Use a scrollable selectable plain-text `Text` with a scalable monospaced body font, the recipient and full snapshot. Use a text status with VoiceOver announcement on copy, handoff failure and native outcomes. Production copy uses `UIPasteboard.general.string` on explicit action. Copy confirmations are “Report copied.” and “Address copied.” Use a vertical layout for actions that fits accessibility text sizes. The buttons are **Copy report**, **Copy address** and either **Compose email** or **Open email app**, based on current MessageUI availability. If availability disappears on compose tap, switch to the external option with the user's next explicit tap.

Build the fallback URL using `URLComponents` with scheme `mailto`, recipient path and one `subject` query item. Use the review's SwiftUI `openURL` environment action and completion. If rejected, show “Couldn’t open an email app. Copy the report and address to send it from your email app.” Keep the review visible. If accepted, keep the copy actions visible and provide no delivery claim. The fallback has no body parameter.

Wrap `MFMailComposeViewController` in `UIViewControllerRepresentable` with a retained coordinator using `@MainActor MFMailComposeViewControllerDelegate` conformance. Set recipients from the report, subject from the report and message body with `isHTML: false`. Clear composer presentation for every delegate result, then show “Draft saved.” for saved, “Message queued for sending.” for sent, or “Couldn’t prepare the email. You can copy the report and address.” for failed. Cancel silently. Ignore raw delegate error text. [Platform compilation evidence](funraid-diagnostics-email/platform-validation.md#verification)

### Focused tests by owner

Use XCTest and `@testable import Funraid`. Put actor-isolated tests under `@MainActor`. Copy existing state test fixture patterns and use deterministically resumed continuations for pending reads. Do not use sleeps to force ordering.

| Suite and test | Assertions |
| --- | --- |
| `DiagnosticsReportTests.testEmptyReportAndMetadataAllowlist` | Exact empty report fixture, fixed recipient and subject, projected iOS tuple and LF layout. Reject missing, long, signed, four-component, whitespace, Unicode digit and contaminated bundle values. |
| `DiagnosticsReportTests.testClassificationUsesOnlyTypedCases` | Table-test every classification row and every feature's permission type, generic unavailable, unknown error, both cancellation types, and string-bearing version or decoding errors. Inject synthetic endpoint, IP, credentials, header/name, identifier/path and response values in those errors. Their strings are absent from the report. |
| `DiagnosticsReportTests.testHistoryOrderingCoalescingAndEviction` | Repeat a nonadjacent key, assert updated age and moved-to-front ordering, preserve distinct operations and categories, test tie order, evict the least recently seen of 21 distinct records. |
| `DiagnosticsReportTests.testCountAndRelativeAgeSaturation` | Test 0m, 1m, 1439m and 24h+ from fixed clock instants, negative clamping and count 999, 1000 and beyond. |
| `DiagnosticsReportTests.testByteBudgetDropsOnlyWholeRows` | Check UTF-8 count, exact cap boundary, multiline header, overflowing multibyte synthetic rows, ordered retention and one omission line within the budget. |
| `DiagnosticsStateTests.testStartupAndConnectionAcceptStagesAndResetProfile` | Inject startup load, validation, verification, save and delete failures; assert their operation/category. Verify save/delete failures preserve previous records, successful replacement/removal clears and creates a new generation, and a newly initialized state starts empty. |
| `DiagnosticsStateTests.testLateConnectionAndDashboardFailuresAreFenced` | Complete a delayed old verification after replacement, and an old dashboard failure after removal. Neither updates current history. Assert a current failing dashboard leaves the last good reading visible, its next successful refresh clears display error, and diagnostic history survives ordinary retry. |
| `DiagnosticsStateTests.testEveryFeatureLoaderRecordsItsOwnCommittedOperation` | Inject one typed failing reader for every supported detail loader. Invoke the same state or load refresh API used by its view, including independent Network and Services and all Server Settings sections. One failing section records once even when other sections succeed. |
| `DiagnosticsStateTests.testLoadSuppressesCanceledSupersededAndSharedWaiterDuplicates` | A single failed shared task records once, superseded and old-generation failures record zero, typed cancellations record zero, an internal load's callback cannot publish a read event, and success and partial usable readings preserve usual state. |
| `DiagnosticsStateTests.testDockerTerminalResultsRecordOnce` | Exercise Start, Stop and Update mappings; preflight permission failure; write denial; failed verification; and a changed or canceled confirmation. For each write attempt assert the exact operation and category plus absence of duplicate read events. |
| `DiagnosticsStateTests.testNotificationActionAndIndependentListFailure` | Verify Archive and Mark unread labels, failed action plus independent failed refresh, recovered success, stale-source conflict and typed cancellation behavior. |
| `DiagnosticsStateTests.testThemePreflightFailureReadbackAndRecovery` | Cover terminal preflight failure, denied save, failed readback, successful readback after thrown mutation, changed baseline and independent manual recovery read. Assert accepted write error count stays one through recovery. |
| `DiagnosticsStateTests.testArrayTerminalResultsRecordOnce` | Table-test operation mapping for Array Stop and all parity controls. Ordinary Array Start has no diagnostic operation. Through existing state entry points cover typed read/key/permission rejection, terminal unconfirmed polling, a verified retry, evidence-only preflight or declined confirmation, and late completion after profile replacement. Verify no synthetic dashboard or Parity History entries during internal reads. |
| `DiagnosticsReviewTests.testSnapshotPreviewCopyAndComposeUseIdenticalText` | Set up a session, add a failure to history, and verify the display's session body, explicit copy captured string and native composer report body match exactly. Copy address is independent and confirms the fixed address. No handoff occurs on model creation. |
| `DiagnosticsReviewTests.testGenerationInvalidatesEveryHandoff` | Change generation following review creation. Check no copy, URL open, compose or stale completion feedback. A current generation can open a new review with a fresh body. |
| `DiagnosticsReviewTests.testExternalFallbackAndComposerResults` | Fake available and unavailable mail, change availability just before tap, and fake accepted and rejected external opening. Decode the URL to assert fixed scheme, recipient, only the short subject, and zero report text. Verify cancel, saved, sent and failed dismiss composer state and set only the specified feedback. Assert injected synthetic secrets never reach either captured payload. |

### Integration and verification

1. Register both new app files and all three new test files in the existing PBX groups and source build phases. Build and run the three new suites in the shared `Funraid` scheme. Confirm the diagnostics app sources are compiled into the app target and XCTest discovers the three test classes.
2. Over direct SSH on the verified Mac alias `macbook`, run `xcrun simctl list devices available` and select the existing iOS 26.5 and iOS 27.2 iPhone simulators by UDID. Run `xcodebuild -project Funraid.xcodeproj -scheme Funraid -destination "platform=iOS Simulator,id=<UDID>" -parallel-testing-enabled NO -resultBundlePath <unique-path>.xcresult test` on each, against the same integrated commit. Run `xcodebuild -project Funraid.xcodeproj -scheme Funraid -configuration Release -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build`. Record Xcode and runtime versions, selected simulators, commit, exit codes, test counts, result bundles and unsigned Release result.
3. Use the existing Unraid API mock from the local `feature/unraid-api-mock` branch with a trusted HTTPS loopback setup. Stage its `scripts/unraid-api-mock` package and launcher in the job directory; its README describes the server and TLS options. Keep fixture configuration and evidence outside this checkout. A task-local HTTPS fixture can provide the same response shapes if the mock branch is unavailable. Use a clean app install or clean sandbox on the current-runtime test simulator. Walk through setup with an empty report, a scripted rejected verification and persistent **Report error**, then successful connection clearing history. Load a dashboard reading, induce a dashboard refresh failure, navigate to a freshly failed detail and another screen, retry successfully, and reopen review. Exercise an independently failing detail section. Confirm the report text stays frozen and compare the visible copy actions with the test assertions. Open Connection Settings, replace the mock profile and confirm the global action is gone. Exercise fallback copy and unavailable composer without handing off a real message. Verify Compact width and the largest accessibility text size. Capture fresh screenshots and an accessibility-tree transcript showing exact labels and multiline report legibility, plus the mock's operation counts around review to confirm it triggers no requests or writes. Use a simulator AX inspection tool available on the Mac and record the tool in the evidence.
4. Record actual verification status and any remaining device-only behavior here. Capture exit status and artifact locations from SSH. Remove any temporary Rex surfaces created for interaction and confirm unrelated panes remain intact. The authorized scope stops at a verified feature branch and unsigned generic build. No production access, sent email, signed release or physical install is part of this task.

### Xcode verification evidence

Direct SSH to `macbook` used Xcode 27.2 (27B52) at `/Applications/Xcode.app/Contents/Developer`. Both full suites and the generic Release build used the archived source at `1d1b54d3070bb5b6764afa2a656ea06e632144e3`. The extracted source, original archive (`source.tar`), logs, isolated build products and result bundles are retained in the private Mac directory `/tmp/funraid-diagnostics.5yxjs5/1d1b54d`.

| Check | Destination | Outcome | Artifacts in the verification directory |
| --- | --- | --- | --- |
| Full XCTest suite | iPhone 17 Pro, iOS 26.5 (23F77), `A7BBE3B8-8A12-4D4D-8E29-D19D6238F4D2` | Exit 0, 200 tests, zero failures | `ios-26.5.xcresult`, `ios-26.5.log` |
| Full XCTest suite | iPhone 17, iOS 27.2 (24B8117), `B317DBC0-3E44-431D-A1CA-B2667D628019` | Exit 0, 200 tests, zero failures | `ios-27.2.xcresult`, `ios-27.2.log` |
| Unsigned Release build | Generic iOS device, `CODE_SIGNING_ALLOWED=NO` | Exit 0, build succeeded | `unsigned-release.log`, `derived-unsigned-release/Build/Products/Release-iphoneos/Funraid.app` |

The focused run at `c37a84d` exited 0 on iOS 27.2 with five report, three review and eight state tests passing. Its result bundle is `/tmp/funraid-diagnostics.5yxjs5/state-check.xcresult`. Both full runs also passed all three diagnostics suites. The final runs emitted no warnings from the diagnostics state tests. The Xcode runs used direct SSH throughout and created no temporary Rex surfaces.

[Prior simulator and SSH evidence](funraid-array-management-implementation-plan.md) · [App verification conventions](../architecture.md#verification)

### Simulator walkthrough evidence

The Release-config build of `07e46c0f3dbf18bdb849ffc86c3d9d0124219684` ran against a disposable trusted HTTPS fixture on an iOS 27.2 iPhone 17 Pro Max simulator, using Xcode 27.2 and leaf 0.20.5. Later changes covered cancellation attribution and test fixtures. The review and mail presentation code matches the walkthrough source.

- Initial setup opened an empty report. A rejected synthetic connection offered reporting and produced an Authentication row without the fixture address, key, or HTTP status. A successful save cleared the history.
- Dashboard refresh and an independent reported-services failure produced two distinct rows. The interfaces section kept its successful reading. A successful dashboard retry cleared the stale display and preserved recent history.
- A pending refresh committed a second occurrence while review was visible. The open report stayed at one occurrence and reopening showed two. Copy Report matched the reviewed text, and Copy Address matched the recipient. A subsequent saved connection reset the report.
- At the largest accessibility text size, the report remained scrollable and all three fallback actions remained reachable after scrolling. The accessibility inspection confirmed labels in setup, the report offer, and report review. The dashboard toolbar button was confirmed visually and by interaction.
- The HTTPS fixture recorded five requests before and after report review and copy, eight reads total and zero mutations. The simulated mail handoff was covered by injected tests. The walkthrough did not open a mail app, send email, or verify a configured native composer on a physical device.

Sanitized build logs, accessibility snapshots, screenshots, copied reports, and mock counts are available in the coordinating environment at `/tmp/funraid-diagnostics-ui-evidence-07e46c0.ILtHuRy6`. The disposable simulator, fixture listener, CA, and build scratch were removed.
