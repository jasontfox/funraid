import Foundation
import Synchronization
import XCTest
@testable import Funraid

@MainActor
final class ArrayManagementStateTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://array.example", apiKey: "initial-fixture-key")
    private let epoch = 1_800_000_000

    func testExpiredConfirmationAndDismissalNeverStartAWrite() async throws {
        let normal = try ArrayManagementFixture.read()
        let fixture = StateFixture([])
        let clock = TestClock(epoch: epoch)
        let state = makeState(fixture, clock: clock, reading: normal)
        _ = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        let unsent = await fixture.counts()
        XCTAssertEqual(unsent.writes, [])
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        clock.advance(10)
        XCTAssertNil(state.beginArrayAction(confirmation))
        XCTAssertEqual(state.arrayEligibility(.stopArray), .failure(.stale))
    }

    func testChangedPreflightNameAndDiskWorkSubmitNothing() async throws {
        let normal = try ArrayManagementFixture.read()
        let renamed = try ArrayManagementFixture.read(vars: ["name": "Different Tower"])
        let busy = try ArrayManagementFixture.read(vars: ["mdResyncAction": "clear"])
        for preflight in [renamed, busy] {
            let fixture = StateFixture([.success(preflight)])
            let state = makeState(fixture, reading: normal)
            let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
            let approved = try XCTUnwrap(state.beginArrayAction(confirmation))
            await approved.value
            XCTAssertEqual(state.arrayActivity?.phase, .evidenceChanged)
            let counts = await fixture.counts()
            XCTAssertEqual(counts.writes, [])
            XCTAssertEqual(counts.reads, 1)
        }
    }

    func testApprovalIsSingleUseAcrossRefreshAndDismissal() async throws {
        let normal = try ArrayManagementFixture.read()
        let fixture = StateFixture(Array(repeating: .success(normal), count: 3), submission: .writePermission)
        let state = makeState(fixture, reading: normal)
        let old = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        let sent = try XCTUnwrap(state.beginArrayAction(old))
        await sent.value
        await state.refresh()
        XCTAssertNil(state.beginArrayAction(old))

        let dismissed = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        state.dismissArrayConfirmation(dismissed)
        await state.refresh()
        XCTAssertNil(state.beginArrayAction(dismissed))
        let reopened = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        XCTAssertNotEqual(old.id, reopened.id)
        XCTAssertNotEqual(dismissed.id, reopened.id)
        XCTAssertNil(state.beginArrayAction(dismissed))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.stopArray])
    }

    func testStopRequiresTwoIndependentStableSamplesAndNeverRetries() async throws {
        let normal = try ArrayManagementFixture.read()
        let stopped = try stoppedReading()
        let transition = try ArrayManagementFixture.read(vars: ["fsState": "Stopping"])
        let fixture = StateFixture([normal,stopped,transition,stopped,stopped].map { .success($0) })
        let clock = TestClock(epoch: epoch)
        let state = makeState(fixture, clock: clock, reading: normal)
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        let action = try XCTUnwrap(state.beginArrayAction(confirmation))
        XCTAssertNil(state.beginArrayAction(confirmation))
        await action.value
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
        XCTAssertEqual(state.reading?.array.management?.mode, .stopped)
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.stopArray])
        XCTAssertEqual(counts.reads, 5)
        XCTAssertEqual(clock.delays, [1, 2, 4])
    }

    func testReadbackFromChangedServerNameBreaksStableSequence() async throws {
        let normal = try ArrayManagementFixture.read()
        let stopped = try stoppedReading()
        let renamed = try ArrayManagementFixture.read(vars: [
            "name": "Different Tower", "mdState": "STOPPED", "fsState": "Stopped", "mdResyncAction": ""
        ], array: ["state": "STOPPED"])
        let fixture = StateFixture([normal,stopped,renamed,stopped,stopped].map { .success($0) })
        let state = makeState(fixture, reading: normal)
        try await approve(.stopArray, state)
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.reads, 5)
    }

    func testSameOriginCredentialReplacementFencesOldWriteAndRetainsReservation() async throws {
        let normal = try ArrayManagementFixture.read()
        let replacementReading = try ArrayManagementFixture.read(vars: ["name": "Replacement Tower"])
        let fixture = StateFixture([.success(normal)], holdWrite: true)
        let state = makeState(fixture, reading: normal)
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .stopArray))
        let action = try XCTUnwrap(state.beginArrayAction(confirmation))
        await fixture.waitForWrite()
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-fixture-key")
        state.setProfile(replacement, reading: replacementReading)
        XCTAssertNil(state.arrayActivity)
        XCTAssertEqual(state.arrayEligibility(.stopArray), .failure(.pending))
        XCTAssertNil(state.beginArrayAction(confirmation))
        await fixture.releaseWrite()
        await action.value
        XCTAssertEqual(state.reading?.name, "Replacement Tower")
        XCTAssertNil(state.arrayActivity)
        XCTAssertNotNil(state.arrayConfirmation(for: .stopArray))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.stopArray])
        XCTAssertEqual(counts.reads, 1)
    }

    func testLateOrdinaryReadCannotOverwriteNewProfile() async throws {
        let normal = try ArrayManagementFixture.read()
        let obsolete = try ArrayManagementFixture.read(vars: ["name": "Old response"])
        let fixture = StateFixture([.success(obsolete)], holdRead: true)
        let state = makeState(fixture, reading: normal)
        let read = Task { await state.refresh() }
        await fixture.waitForRead()
        state.setProfile(profile, reading: normal)
        await fixture.releaseRead()
        await read.value
        XCTAssertEqual(state.reading?.name, normal.name)
        XCTAssertNotNil(state.arrayConfirmation(for: .stopArray))
    }

    func testAmbiguousWriteReadsBackWithoutReplayAndPreservesDeliveryDistinction() async throws {
        let normal = try ArrayManagementFixture.read()
        let stopped = try stoppedReading()
        let fixture = StateFixture([normal,stopped,stopped].map { .success($0) }, submission: .ambiguous)
        let state = makeState(fixture, reading: normal)
        try await approve(.stopArray, state)
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: true))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.stopArray])
    }

    func testExplicitWritePermissionEndsWithoutVerification() async throws {
        let normal = try ArrayManagementFixture.read()
        let fixture = StateFixture([.success(normal)], submission: .writePermission)
        let state = makeState(fixture, reading: normal)
        try await approve(.stopArray, state)
        XCTAssertEqual(state.arrayActivity?.phase, .writePermission)
        let counts = await fixture.counts()
        XCTAssertEqual(counts.reads, 1)
        XCTAssertEqual(counts.writes, [.stopArray])
        XCTAssertFalse(state.arrayEvidenceIsFresh)
    }

    func testUnconfirmedWriteRecoveryRequiresStableIndependentReads() async throws {
        let normal = try ArrayManagementFixture.read()
        let fixture = StateFixture(Array(repeating: .success(normal), count: 13))
        let state = makeState(fixture, reading: normal)
        try await approve(.stopArray, state)
        let unresolved = ArrayActionActivity.Phase.unconfirmed(.budgetExhausted, lastObserved: "Normal · Idle")
        XCTAssertEqual(state.arrayActivity?.phase, unresolved)
        XCTAssertEqual(state.arrayEligibility(.stopArray), .failure(.reconciliation))
        let countsBefore = await fixture.counts()
        XCTAssertEqual(countsBefore.reads, 11)
        await state.refresh()
        XCTAssertNil(state.arrayConfirmation(for: .stopArray))
        await state.refresh()
        XCTAssertNotNil(state.arrayConfirmation(for: .stopArray))
        XCTAssertEqual(state.arrayActivity?.phase, unresolved)
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.stopArray])
    }

    func testPauseAndResumeUseSameMarkerAndIgnorePositionAdvance() async throws {
        let running = try parityReading(status: "RUNNING", marker: epoch - 30, position: "1")
        let advanced = try parityReading(status: "RUNNING", marker: epoch - 30, position: "2")
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, position: "2")
        let resumed = try parityReading(status: "RUNNING", marker: epoch - 30, position: "3")

        for (action, initial, preflight, verified): (ArrayManagementAction, DashboardReading, DashboardReading, DashboardReading)
            in [(.pauseParity, running, advanced, paused), (.resumeParity, paused, paused, resumed)] {
            let clock = TestClock(epoch: epoch)
            let fixture = StateFixture([preflight,preflight,verified].map { .success($0) })
            let state = makeState(fixture, clock: clock, reading: initial)
            try await approve(action, state)
            XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
            XCTAssertEqual(clock.delays, [1.01])
            let counts = await fixture.counts()
            XCTAssertEqual(counts.reads, 3)
            XCTAssertEqual(counts.writes, [action])
        }
    }

    func testSlowPreflightResponseCannotSupplyIndependentActiveRunSample() async throws {
        let running = try parityReading(status: "RUNNING", marker: epoch - 30)
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30)
        let fixture = StateFixture([running,running,paused].map { .success($0) }, holdRead: true)
        let clock = TestClock(epoch: epoch)
        let state = makeState(fixture, clock: clock, reading: running)
        let approval = try XCTUnwrap(state.arrayConfirmation(for: .pauseParity))
        let task = try XCTUnwrap(state.beginArrayAction(approval))
        await fixture.waitForRead()
        clock.advance(2)
        await fixture.releaseRead()
        await task.value
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.reads, 3)
        XCTAssertEqual(counts.writes, [.pauseParity])
    }

    func testReplacementRunNeverSatisfiesPauseReadback() async throws {
        let running = try parityReading(status: "RUNNING", marker: epoch - 30)
        let different = try parityReading(status: "PAUSED", marker: epoch - 20)
        let fixture = StateFixture([.success(running), .success(running)] + Array(repeating: .success(different), count: 8))
        let state = makeState(fixture, reading: running)
        try await approve(.pauseParity, state)
        XCTAssertEqual(state.arrayActivity?.phase,
                       .unconfirmed(.budgetExhausted, lastObserved: "Normal · Parity check · Paused"))
    }

    func testParityStartAndExactRunCancellationOrCompletion() async throws {
        let idle = try ArrayManagementFixture.read()
        let active = try parityReading(status: "RUNNING", marker: epoch)
        let startFixture = StateFixture([.success(idle), .success(active)])
        let startState = makeState(startFixture, reading: idle)
        try await approve(.startParity, startState)
        XCTAssertEqual(startState.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))

        let running = try parityReading(status: "RUNNING", marker: epoch - 30)
        for (status, exit, expected): (String, String, ArrayVerifiedResult) in [
            ("CANCELLED", "-4", .parityCancelled), ("COMPLETED", "0", .parityFinished)
        ] {
            let terminal = try parityReading(status: status, marker: epoch - 30, exit: exit, ended: epoch + 1)
            let fixture = StateFixture([running,running,terminal].map { .success($0) })
            let state = makeState(fixture, reading: running)
            try await approve(.cancelParity, state)
            XCTAssertEqual(state.arrayActivity?.phase, .verified(expected, ambiguousDelivery: false))
        }
    }

    private func makeState(_ fixture: StateFixture, clock: TestClock? = nil, reading: DashboardReading) -> FunraidState {
        let clock = clock ?? TestClock(epoch: epoch)
        var dependencies = ArrayManagementDependencies(
            read: { _, _, _ in try await fixture.read() },
            write: { action, _ in await fixture.write(action) }
        )
        dependencies.capabilities = ArrayManagementFixture.capabilities
        dependencies.monotonicNow = { clock.now }
        dependencies.wallNow = { clock.wallNow }
        dependencies.sleep = { clock.advance($0) }
        let state = FunraidState(arrayDependencies: dependencies)
        state.setProfile(profile, reading: reading)
        return state
    }

    private func approve(_ action: ArrayManagementAction, _ state: FunraidState) async throws {
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: action))
        let task = try XCTUnwrap(state.beginArrayAction(confirmation))
        await task.value
    }

    private func stoppedReading() throws -> DashboardReading {
        try ArrayManagementFixture.read(vars: ["mdState": "STOPPED", "fsState": "Stopped", "mdResyncAction": ""],
                                        array: ["state": "STOPPED"])
    }

    private func parityReading(
        status: String, marker: Int, position: String = "1", exit: String = "0", ended: Int = 0
    ) throws -> DashboardReading {
        let date = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(marker)))
        let active = status == "RUNNING" || status == "PAUSED"
        return try ArrayManagementFixture.read(vars: [
            "mdResync": status == "RUNNING" ? 1 : 0, "mdResyncDt": status == "RUNNING" ? "1" : "0",
            "mdResyncPos": active ? position : "0", "sbSynced": marker, "sbSynced2": ended, "sbSyncExit": exit
        ], array: ["parityCheckStatus": ["status": status, "date": date]])
    }
}

private actor StateFixture {
    private var snapshots: [Result<DashboardReading, UnraidError>]
    private var reads = 0
    private var writes: [ArrayManagementAction] = []
    private let submission: ArraySubmission
    private let holdRead: Bool
    private let holdWrite: Bool
    private var heldRead: CheckedContinuation<Void, Never>?
    private var heldWrite: CheckedContinuation<Void, Never>?

    init(_ snapshots: [Result<DashboardReading, UnraidError>], submission: ArraySubmission = .acknowledged,
         holdRead: Bool = false, holdWrite: Bool = false) {
        self.snapshots = snapshots
        self.submission = submission
        self.holdRead = holdRead
        self.holdWrite = holdWrite
    }

    func read() async throws -> DashboardReading {
        reads += 1
        guard !snapshots.isEmpty else { throw UnraidError.unreachable }
        let snapshot = snapshots.removeFirst()
        if holdRead, reads == 1 {
            await withCheckedContinuation { heldRead = $0 }
        }
        return try snapshot.get()
    }

    func write(_ action: ArrayManagementAction) async -> ArraySubmission {
        writes.append(action)
        if holdWrite {
            await withCheckedContinuation { heldWrite = $0 }
        }
        return submission
    }

    func counts() -> (reads: Int, writes: [ArrayManagementAction]) { (reads, writes) }
    func releaseWrite() { heldWrite?.resume(); heldWrite = nil }
    func releaseRead() { heldRead?.resume(); heldRead = nil }

    func waitForWrite() async {
        while heldWrite == nil { await Task.yield() }
    }

    func waitForRead() async {
        while heldRead == nil { await Task.yield() }
    }
}

private final class TestClock: Sendable {
    private let values = Mutex((now: 0.0, delays: [TimeInterval]()))
    let epoch: Int

    init(epoch: Int) { self.epoch = epoch }
    var now: TimeInterval { values.withLock { $0.now } }
    var delays: [TimeInterval] { values.withLock { $0.delays } }
    var wallNow: Date { Date(timeIntervalSince1970: Double(epoch) + now) }

    func advance(_ seconds: TimeInterval) {
        values.withLock {
            $0.now += seconds
            $0.delays.append(seconds)
        }
    }
}
