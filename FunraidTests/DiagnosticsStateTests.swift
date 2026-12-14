import Foundation
import Synchronization
import XCTest
@testable import Funraid

@MainActor
final class DiagnosticsStateTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://fixture.invalid", apiKey: "fixture-key")
    private let instant = ContinuousClock.now

    func testStartupAndConnectionAcceptStagesAndResetProfile() async throws {
        let fresh = try ArrayManagementFixture.read()
        let fixture = DiagnosticConnectionFixture()
        let state = FunraidState(
            diagnosticNow: { self.instant },
            loadProfile: { throw ProfileStoreError.read },
            saveProfile: { _ in if fixture.failSave { throw ProfileStoreError.write } },
            deleteProfile: { if fixture.failDelete { throw ProfileStoreError.remove } },
            verifyConnection: { _ in
                if let error = fixture.verificationError { throw error }
                return fresh
            }
        )
        await state.start()
        XCTAssertNotNil(state.startupError)
        assertRows(state, ["Connection / Load profile / Local profile storage"])
        let generation = state.generation

        await expectFailure(UnraidError.invalidAddress) {
            try await state.connect(address: "http://invalid", enteredKey: "key")
        }
        await expectFailure(UnraidError.rejectedKey) {
            try await state.connect(address: self.profile.origin.absoluteString, enteredKey: self.profile.apiKey)
        }
        fixture.verificationError = nil
        do {
            try await state.connect(address: profile.origin.absoluteString, enteredKey: profile.apiKey)
            XCTFail("Expected a save failure")
        } catch {
            XCTAssertTrue(error is ProfileStoreError)
        }
        XCTAssertThrowsError(try state.removeProfile())
        XCTAssertEqual(generation, state.generation)
        assertRows(state, [
            "Connection / Load profile / Local profile storage",
            "Connection / Validate connection / Connection input",
            "Connection / Verify connection / Authentication",
            "Connection / Save profile / Local profile storage",
            "Connection / Remove profile / Local profile storage"
        ])

        fixture.failSave = false
        try await state.connect(address: profile.origin.absoluteString, enteredKey: profile.apiKey)
        XCTAssertNotEqual(generation, state.generation)
        XCTAssertNil(state.startupError)
        assertRows(state, [])
        let connectedGeneration = state.generation
        XCTAssertThrowsError(try state.removeProfile())
        XCTAssertEqual(state.generation, connectedGeneration)
        assertRows(state, ["Connection / Remove profile / Local profile storage"])
        fixture.failDelete = false
        try state.removeProfile()
        XCTAssertNotEqual(state.generation, connectedGeneration)
        assertRows(state, [])
        XCTAssertFalse(FunraidState().hasDiagnosticFailures)
    }

    func testLateConnectionAndDashboardFailuresAreFenced() async throws {
        let fresh = try ArrayManagementFixture.read()
        let verification = HeldTestOperation<Result<DashboardReading, UnraidError>>()
        let dashboard = HeldTestOperation<Result<DashboardReading, UnraidError>>()
        let script = DiagnosticReadScript<DashboardReading>([
            { try await dashboard.run().get() }, { throw UnraidError.timedOut }, { fresh }
        ])
        let state = FunraidState(
            arrayDependencies: .init(read: { _, _, _ in try await script.read() },
                                     write: { _, _, _ in .ambiguous }),
            diagnosticNow: { self.instant },
            saveProfile: { _ in XCTFail("Superseded attempt must skip saving") },
            deleteProfile: {},
            verifyConnection: { _ in try await verification.run().get() }
        )
        let connect = Task { try await state.connect(address: profile.origin.absoluteString, enteredKey: profile.apiKey) }
        await verification.waitForStart()
        state.setProfile(profile, reading: fresh)
        await verification.finish(.failure(.rejectedKey))
        do {
            try await connect.value
            XCTFail("Expected superseded attempt to cancel")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        let refresh = Task { await state.refresh() }
        await dashboard.waitForStart()
        try state.removeProfile()
        await dashboard.finish(.failure(.rejectedKey))
        await refresh.value
        assertRows(state, [])
        XCTAssertNil(state.refreshError)
        XCTAssertNil(state.reading)

        state.setProfile(profile, reading: fresh)
        await state.refresh()
        XCTAssertNotNil(state.refreshError)
        XCTAssertEqual(state.reading?.fetchedAt, fresh.fetchedAt)
        assertRows(state, ["Dashboard / Refresh / Timeout"])
        await state.refresh()
        XCTAssertNil(state.refreshError)
        assertRows(state, ["Dashboard / Refresh / Timeout"])
    }

    func testEveryFeatureLoaderRecordsItsOwnCommittedOperation() async {
        let state = FunraidState(
            sharesReader: { _ in throw UnraidError.insufficientPermissions },
            overviewReader: { _ in throw UnraidError.insufficientPermissions },
            pluginsReader: { _ in throw UnraidError.insufficientPermissions },
            virtualMachinesReader: { _ in throw UnraidError.insufficientPermissions },
            dockerReader: { _ in throw UnraidError.insufficientPermissions },
            storageDetailReader: { _ in throw UnraidError.insufficientPermissions },
            parityHistoryReader: { _ in throw UnraidError.insufficientPermissions },
            notificationsReader: { _ in throw UnraidError.insufficientPermissions },
            networkInterfacesReader: { _ in throw UnraidError.insufficientPermissions },
            reportedServicesReader: { _ in throw UnraidError.insufficientPermissions },
            powerReader: { _ in throw UnraidError.insufficientPermissions },
            systemLogReader: { _ in throw UnraidError.insufficientPermissions },
            bootDevicesReader: { _ in throw UnraidError.insufficientPermissions },
            serverSettingsReader: { group, _ in throw ServerSettingsReadError.permissionRequired(group) },
            remoteAccessReader: { _ in throw UnraidError.insufficientPermissions },
            diagnosticNow: { self.instant }
        )
        state.setProfile(profile, reading: nil)
        await state.refreshShares()
        await state.refreshServerOverview()
        await state.refreshPlugins()
        await state.virtualMachines.refresh(for: profile)
        await state.refreshDocker()
        await state.storageDetail.refresh(for: profile)
        await state.parityHistory.refresh(for: profile)
        await state.notifications.refresh(for: profile)
        await state.refreshNetworkAndServices()
        await state.power.refresh(for: profile)
        await state.systemLog.refresh(for: profile)
        await state.bootDevices.refresh(for: profile)
        await state.refreshServerSettings()
        await state.remoteAccess.refresh(for: profile)
        assertRows(state, [
            "Server Overview / Read", "Shares / Read", "Plugins / Read", "Virtual Machines / Read",
            "Docker / Read", "Storage Detail / Read", "Parity History / Read", "Notifications / Read",
            "Power / Read", "System Log / Read", "Boot Devices / Read", "Remote Access / Read",
            "Network and Services / Read interfaces", "Network and Services / Read reported services",
            "Server Settings / Read identity", "Server Settings / Read license", "Server Settings / Read date and time",
            "Server Settings / Read API roles", "Server Settings / Read WebGUI"
        ].map { $0 + " / Permissions" })

        let independent = FunraidState(serverSettingsReader: { group, _ in
            if group == .license { throw ServerSettingsReadError.permissionRequired(group) }
            return .init(content: .webGUI(nil), isPartial: true, fetchedAt: .distantPast)
        }, diagnosticNow: { self.instant })
        independent.setProfile(profile, reading: nil)
        await independent.refreshServerSettings()
        assertRows(independent, ["Server Settings / Read license / Permissions"])
        XCTAssertEqual(independent.serverSettings[.identity]?.reading?.isPartial, true)
    }

    func testLoadSuppressesCanceledSupersededAndSharedWaiterDuplicates() async {
        let held = HeldTestOperation<Result<NotificationsReading, UnraidError>>()
        let superseded = HeldTestOperation<Result<NotificationsReading, UnraidError>>()
        let previousProfile = HeldTestOperation<Result<NotificationsReading, UnraidError>>()
        let usable = NotificationsReading(unread: nil, archive: nil, fetchedAt: .distantPast)
        let script = DiagnosticReadScript<NotificationsReading>([
            { try await held.run().get() }, { try await superseded.run().get() }, { usable },
            { throw CancellationError() }, { throw URLError(.cancelled) }, { throw UnraidError.timedOut },
            { try await previousProfile.run().get() }
        ])
        let state = FunraidState(notificationsReader: { _ in try await script.read() },
                                 diagnosticNow: { self.instant })
        state.setProfile(profile, reading: nil)
        let load = state.notifications
        let first = Task { await load.refresh(for: profile) }
        await held.waitForStart()
        var waiter: Task<NotificationsReading?, Never>?
        await withCheckedContinuation { (joined: CheckedContinuation<Void, Never>) in
            waiter = Task {
                // The nested main-actor job can only run after this task enters refresh and suspends.
                Task { @MainActor in joined.resume() }
                return await load.refresh(for: profile)
            }
        }
        await held.finish(.failure(.rejectedKey))
        _ = await first.value
        _ = await waiter?.value
        assertRows(state, ["Notifications / Read / Authentication"])

        let old = Task { await load.refresh(for: profile) }
        await superseded.waitForStart()
        let replacement = await load.refresh(for: profile, superseding: true)
        XCTAssertEqual(replacement, usable)
        await superseded.finish(.failure(.rejectedKey))
        _ = await old.value
        await load.refresh(for: profile)
        await load.refresh(for: profile, superseding: true)
        var suppressed: DiagnosticCategory?
        await load.refresh(for: profile, superseding: true, recordDiagnosticRead: false) {
            suppressed = .classify($0)
        }
        XCTAssertEqual(suppressed, .timeout)
        XCTAssertEqual(load.reading, usable)
        assertRows(state, ["Notifications / Read / Authentication"])

        let previous = Task { await load.refresh(for: profile) }
        await previousProfile.waitForStart()
        state.setProfile(profile, reading: nil)
        await previousProfile.finish(.failure(.rejectedKey))
        _ = await previous.value
        assertRows(state, [])
        XCTAssertNil(load.reading)
        XCTAssertNil(load.error)
    }

    func testDockerTerminalResultsRecordOnce() async throws {
        let running = dockerInventory(.running)
        let stopped = dockerInventory(.stopped)
        let denied = DockerActionError.writePermissionRequired
        let receipt = DockerAcknowledgment(id: "fixture-id", primaryName: "Fixture", imageID: "old", isComplete: true)
        let cases: [(DockerAction, [DiagnosticReadScript<DockerReading>.Step], DockerActionError?, [String])] = [
            (.start, [{ stopped }, { throw DockerReadError.permissionRequired }], nil,
             ["Docker / Start / Permissions"]),
            (.stop, [{ running }, { running }], denied, ["Docker / Stop / Permissions"]),
            (.update, [{ running }, { running }, { throw UnraidError.timedOut }], nil,
             ["Docker / Update / Action unconfirmed"]),
            (.update, [{ running }, { stopped }], nil, []),
            (.start, [{ stopped }, { stopped }, { running }], nil, [])
        ]
        for (action, steps, writeError, expected) in cases {
            let script = DiagnosticReadScript(steps)
            let state = FunraidState(
                dockerReader: { _ in try await script.read() },
                dockerWriter: { _, _, _ in
                    if let writeError { throw writeError }
                    return receipt
                },
                diagnosticNow: { self.instant }
            )
            state.setProfile(profile, reading: nil)
            await state.refreshDocker()
            state.selectDockerContainer("fixture-id")
            let target = try XCTUnwrap(state.selectedDockerContainer)
            let confirmation = try XCTUnwrap(state.dockerConfirmation(for: action, container: target))
            let task = try XCTUnwrap(state.beginDockerAction(confirmation))
            await task.value
            assertRows(state, expected)
        }
    }

    func testNotificationActionAndIndependentListFailure() async throws {
        let notification = ServerNotification(id: "fixture-id", heading: "Fixture", body: nil,
                                              date: .distantPast, severity: .notice)
        let page = NotificationPage(rows: [notification], total: 1, isPartial: false)
        let reading = NotificationsReading(unread: page, archive: page, fetchedAt: .distantPast)
        let cases: [(NotificationMove, (any Error)?, UnraidError?, [String])] = [
            (.archive, NotificationActionError.unconfirmed, .timedOut,
             ["Notifications / Archive / Action unconfirmed", "Notifications / Read / Timeout"]),
            (.markUnread, NotificationActionError.permissionRequired, nil, ["Notifications / Mark unread / Permissions"]),
            (.archive, nil, nil, []),
            (.archive, NotificationActionError.staleSource, nil, []),
            (.markUnread, CancellationError(), nil, []),
            (.markUnread, URLError(.cancelled), nil, [])
        ]
        for (move, writeError, readError, expected) in cases {
            let script = DiagnosticReadScript<NotificationsReading>([
                { reading },
                { if let readError { throw readError }; return reading },
                { reading }
            ])
            let state = FunraidState(
                notificationsReader: { _ in try await script.read() },
                notificationsWriter: { _, _, _ in if let writeError { throw writeError } },
                diagnosticNow: { self.instant }
            )
            state.setProfile(profile, reading: nil)
            await state.notifications.refresh(for: profile)
            let task = try XCTUnwrap(state.moveNotification(move, id: notification.id))
            await task.value
            assertRows(state, expected)
            await state.notifications.refresh(for: profile)
            XCTAssertNil(state.notifications.error)
            assertRows(state, expected)
        }
    }

    func testThemePreflightFailureReadbackAndRecovery() async throws {
        func reading(_ theme: WebGUITheme) -> ServerSettingsReading {
            .init(content: .webGUI(theme), isPartial: false, fetchedAt: .distantPast)
        }
        let black = reading(.black)
        let white = reading(.white)
        let azure = reading(.azure)
        let cases: [([DiagnosticReadScript<ServerSettingsReading>.Step], (any Error)?, [String])] = [
            ([{ black }, { throw UnraidError.timedOut }], nil, ["Server Settings / Save WebGUI theme / Timeout"]),
            ([{ black }, { black }], WebGUIThemeSaveIssue.permissionRequired,
             ["Server Settings / Save WebGUI theme / Permissions"]),
            ([{ black }, { black }, { throw UnraidError.unexpectedResponse }], nil,
             ["Server Settings / Save WebGUI theme / Action unconfirmed"]),
            ([{ black }, { black }, { white }], UnraidError.timedOut, []),
            ([{ black }, { azure }], nil, [])
        ]
        for (steps, writeError, expected) in cases {
            let script = DiagnosticReadScript(steps + [{ throw UnraidError.timedOut }, { white }])
            let state = FunraidState(
                serverSettingsReader: { _, _ in try await script.read() },
                webGUIThemeWriter: { _, _ in if let writeError { throw writeError } },
                diagnosticNow: { self.instant }
            )
            state.setProfile(profile, reading: nil)
            await state.refreshWebGUITheme()
            state.selectWebGUITheme(.white)
            let task = try XCTUnwrap(state.saveWebGUITheme())
            await task.value
            assertRows(state, expected)
            await state.refreshWebGUITheme()
            let withRead = expected + ["Server Settings / Read WebGUI / Timeout"]
            assertRows(state, withRead)
            await state.refreshWebGUITheme()
            XCTAssertEqual(state.confirmedWebGUITheme, .white)
            assertRows(state, withRead)
        }
    }

    func testArrayTerminalResultsRecordOnce() async throws {
        let normal = try ArrayManagementFixture.read()
        let running = try activeParity(paused: false)
        let paused = try activeParity(paused: true)
        let stopped = try ArrayManagementFixture.read(
            vars: ["mdState": "STOPPED", "fsState": "Stopped", "mdResyncAction": ""], array: ["state": "STOPPED"]
        )
        let operations: [(ArrayManagementAction, DashboardReading, String)] = [
            (.stopArray, normal, "Stop array"),
            (.startParity, normal, "Start parity check"),
            (.pauseParity, running, "Pause parity check"),
            (.resumeParity, paused, "Resume parity check"),
            (.cancelParity, paused, "Cancel parity check")
        ]
        for (action, reading, label) in operations {
            let state = arrayState(reading, steps: [{ reading }, { reading }], submission: .writePermission)
            try await approve(action, in: state)
            XCTAssertEqual(state.arrayActivity?.phase, .writePermission)
            assertRows(state, ["Array Management / \(label) / Permissions"])
        }
        for (error, category) in [
            (UnraidError.rejectedKey, "Authentication"),
            (.insufficientPermissions, "Permissions"),
            (.timedOut, "Timeout")
        ] {
            let state = arrayState(normal, steps: [{ throw error }])
            try await approve(.stopArray, in: state)
            assertRows(state, ["Array Management / Stop array / \(category)"])
        }

        let timeout: DiagnosticReadScript<DashboardReading>.Step = { throw UnraidError.timedOut }
        let observations: [DiagnosticReadScript<DashboardReading>.Step] =
            [{ normal }] + Array(repeating: timeout, count: 10) + [
                { normal }, { normal }, { normal }, { stopped }, { stopped }
            ]
        let uncertain = arrayState(normal, steps: observations)
        try await approve(.stopArray, in: uncertain)
        let unconfirmed = ["Array Management / Stop array / Action unconfirmed"]
        assertRows(uncertain, unconfirmed)
        await uncertain.refresh()
        await uncertain.refresh()
        try await approve(.stopArray, in: uncertain)
        XCTAssertEqual(uncertain.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
        assertRows(uncertain, unconfirmed)

        let changed = arrayState(normal, steps: [{ stopped }])
        let declined = try XCTUnwrap(changed.arrayConfirmation(for: .stopArray))
        changed.dismissArrayConfirmation(declined)
        XCTAssertNil(changed.beginArrayAction(declined))
        try await approve(.stopArray, in: changed)
        assertRows(changed, [])

        let late = HeldTestOperation<Result<DashboardReading, UnraidError>>()
        let replaced = arrayState(normal, steps: [{ try await late.run().get() }])
        let confirmation = try XCTUnwrap(replaced.arrayConfirmation(for: .stopArray))
        let task = try XCTUnwrap(replaced.beginArrayAction(confirmation))
        await late.waitForStart()
        replaced.setProfile(profile, reading: stopped)
        await late.finish(.failure(.rejectedKey))
        await task.value
        XCTAssertNil(replaced.arrayConfirmation(for: .startArray))
        assertRows(replaced, [])
    }

    private func assertRows(
        _ state: FunraidState, _ expected: [String], file: StaticString = #filePath, line: UInt = #line
    ) {
        let rows = state.makeDiagnosticReport().body.split(separator: "\n").filter { $0.hasPrefix("- ") }.map(String.init)
        XCTAssertEqual(rows.sorted(), expected.map { "- \($0) / 0m / 1 occurrence" }.sorted(),
                       file: file, line: line)
        XCTAssertEqual(state.hasDiagnosticFailures, !expected.isEmpty, file: file, line: line)
    }

    private func expectFailure(
        _ expected: UnraidError, _ work: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            try await work()
            XCTFail("Expected a failure", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? UnraidError, expected, file: file, line: line)
        }
    }

    private func dockerInventory(_ state: DockerContainer.State) -> DockerReading {
        .init(containers: [
            .init(id: "fixture-id", name: "Fixture", state: state, update: .available, autostart: .off,
                  iconURL: nil, primaryName: "Fixture", webUIURL: nil, imageID: "old", isOrphaned: false)
        ], isPartial: false, fetchedAt: .distantPast)
    }

    private func activeParity(paused: Bool) throws -> DashboardReading {
        let marker = 1_700_000_000
        let date = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(marker)))
        return try ArrayManagementFixture.read(vars: [
            "mdResync": paused ? 0 : 16_777_184, "mdResyncDt": paused ? "0" : "2", "mdResyncPos": "2",
            "mdResyncSize": 16_777_184, "mdResyncAction": "check P", "mdResyncCorr": "0",
            "sbSynced": marker, "sbSynced2": paused ? marker + 28 : 0, "sbSyncExit": paused ? "-4" : "0"
        ], array: ["parityCheckStatus": ["status": paused ? "PAUSED" : "RUNNING", "date": date]])
    }

    private func arrayState(
        _ reading: DashboardReading,
        steps: [DiagnosticReadScript<DashboardReading>.Step],
        submission: ArraySubmission = .acknowledged
    ) -> FunraidState {
        let script = DiagnosticReadScript(steps)
        let clock = DiagnosticArrayClock()
        var dependencies = ArrayManagementDependencies(
            read: { _, _, _ in try await script.read() }, write: { _, _, _ in submission }
        )
        dependencies.monotonicNow = { clock.elapsed.withLock { $0 } }
        dependencies.wallNow = { Date(timeIntervalSince1970: 1_700_000_030 + clock.elapsed.withLock { $0 }) }
        dependencies.sleep = { duration in clock.elapsed.withLock { $0 += duration } }
        let state = FunraidState(arrayDependencies: dependencies, diagnosticNow: { self.instant })
        state.setProfile(profile, reading: reading)
        return state
    }

    private func approve(_ action: ArrayManagementAction, in state: FunraidState) async throws {
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: action))
        let task = try XCTUnwrap(state.beginArrayAction(confirmation))
        await task.value
    }
}

@MainActor
private final class DiagnosticConnectionFixture {
    var verificationError: UnraidError? = .rejectedKey
    var failSave = true
    var failDelete = true
}

private actor DiagnosticReadScript<Value: Sendable> {
    typealias Step = @Sendable () async throws -> Value

    private var steps: [Step]

    init(_ steps: [Step]) { self.steps = steps }

    func read() async throws -> Value {
        guard !steps.isEmpty else { throw UnraidError.unexpectedResponse }
        return try await steps.removeFirst()()
    }
}

private final class DiagnosticArrayClock: Sendable {
    let elapsed = Mutex(0.0)
}
