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
        let vars = ArrayManagementFixture.singleParityCounters.merging([
            "sbSynced": 1_797_223_033, "sbSynced2": 1_797_223_036, "sbSyncExit": "-4"
        ]) { _, value in value }
        let parityStatus = ["status": "CANCELLED", "date": "2026-12-14T04:37:13.000Z"]
        let normal = try ArrayManagementFixture.read(vars: vars, array: ["parityCheckStatus": parityStatus])
        let stopped = try ArrayManagementFixture.read(
            vars: vars.merging(["mdState": "STOPPED", "fsState": "Stopped"]) { _, value in value },
            array: ["state": "STOPPED", "parityCheckStatus": parityStatus]
        )
        let transition = try ArrayManagementFixture.read(
            vars: vars.merging(["fsState": "Stopping"]) { _, value in value },
            array: ["parityCheckStatus": parityStatus]
        )
        let fixture = StateFixture([normal,stopped,transition,stopped,stopped].map { .success($0) })
        let clock = TestClock(epoch: epoch)
        let state = makeState(fixture, clock: clock, reading: normal, capabilities: .release)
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

    func testCancelledTransportKeepsArrayRecoveryWithoutRecordingAFailure() async throws {
        let normal = try ArrayManagementFixture.read()
        let stopped = try stoppedReading()
        let observations = Array(repeating: normal, count: 11) + [stopped, stopped]
        let fixture = StateFixture(observations.map { .success($0) }, submission: .transportCancelled)
        let state = makeState(fixture, reading: normal)
        try await approve(.stopArray, state)

        XCTAssertEqual(state.arrayActivity?.phase, .unconfirmed(.budgetExhausted, lastObserved: "Normal · Idle"))
        XCTAssertEqual(state.arrayEligibility(.stopArray), .failure(.reconciliation))
        XCTAssertFalse(state.hasDiagnosticFailures)

        await state.refresh()
        await state.refresh()
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: true))
        XCTAssertFalse(state.hasDiagnosticFailures)
        let counts = await fixture.counts()
        XCTAssertEqual(counts.reads, 13)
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

    func testUnconfirmedWriteRecoveryRequiresOriginalServerNameAndVersion() async throws {
        let normal = try ArrayManagementFixture.read()
        let renamed = try ArrayManagementFixture.read(vars: ["name": "Replacement Tower"])
        let upgraded = try ArrayManagementFixture.read(vars: ["version": "7.4.2"])
        let fixture = StateFixture(
            (Array(repeating: normal, count: 11) + [renamed, renamed, upgraded, upgraded, normal, normal]).map { .success($0) }
        )
        let capabilities = ArrayManagementCapabilities(actionsByVersion: ["7.4.1": [.stopArray], "7.4.2": [.stopArray]])
        let state = makeState(fixture, reading: normal, capabilities: capabilities)
        try await approve(.stopArray, state)
        for _ in 0..<5 {
            await state.refresh()
            XCTAssertEqual(state.arrayEligibility(.stopArray), .failure(.reconciliation))
        }
        await state.refresh()
        XCTAssertNotNil(state.arrayConfirmation(for: .stopArray))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.stopArray])
    }

    func testPauseUsesRetainedPositionAndNewPausedMarkerWithoutRetrying() async throws {
        let running = try parityReading(status: "RUNNING", marker: epoch - 3, position: "102652")
        let advanced = try parityReading(status: "RUNNING", marker: epoch - 3, position: "169364")
        let paused = try parityReading(status: "PAUSED", marker: epoch - 3, position: "182036", exit: "-4", ended: epoch + 1)
        let clock = TestClock(epoch: epoch)
        let fixture = StateFixture([advanced, advanced, paused].map { .success($0) })
        let state = makeState(fixture, clock: clock, reading: running)
        try await approve(.pauseParity, state)
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
        XCTAssertEqual(clock.delays, [1.01])
        let counts = await fixture.counts()
        XCTAssertEqual(counts.reads, 3)
        XCTAssertEqual(counts.writes, [.pauseParity])
    }

    func testResumeAcceptsSameStartAndEndMarkersWithRetainedProgress() async throws {
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, position: "2")
        let resumed = try parityReading(status: "RUNNING", marker: epoch - 30, position: "3")
        let conflicting = try parityReading(status: "RUNNING", marker: epoch - 30, position: "3", exit: "-4")
        let fixture = StateFixture([paused, paused, conflicting, resumed].map { .success($0) })
        let state = makeState(fixture, reading: paused)
        try await approve(.resumeParity, state)
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.reads, 4)
        XCTAssertEqual(counts.writes, [.resumeParity])
    }

    func testResumeAcceptsNewDispatchMarkerOnAuthoritativeRefreshAfterAmbiguousDelivery() async throws {
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, position: "200", exit: "-4", ended: epoch - 2)
        let reset = try parityReading(status: "RUNNING", marker: epoch + 1, position: "1")
        let resumed = try parityReading(status: "RUNNING", marker: epoch + 1, position: "203")
        let fixture = StateFixture(
            ([paused, paused] + Array(repeating: reset, count: 8) + [resumed]).map { .success($0) },
            submission: .ambiguous
        )
        let state = makeState(fixture, reading: paused)
        try await approve(.resumeParity, state)
        XCTAssertEqual(state.arrayActivity?.phase,
                       .unconfirmed(.budgetExhausted, lastObserved: "Normal · Parity check · Running"))
        XCTAssertEqual(state.reading?.array.management?.work, .active(.parity([.p]), .running))

        await state.refresh()
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: true))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.resumeParity])
    }

    func testResumeRequiresExactPausedEvidenceInPreflight() async throws {
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, position: "200", exit: "-4", ended: epoch - 2)
        let changed = try parityReading(status: "PAUSED", marker: epoch - 30, position: "201", exit: "-4", ended: epoch - 2)
        let fixture = StateFixture([.success(changed)])
        let state = makeState(fixture, reading: paused)
        try await approve(.resumeParity, state)
        XCTAssertEqual(state.arrayActivity?.phase, .evidenceChanged)
        let counts = await fixture.counts()
        XCTAssertTrue(counts.writes.isEmpty)
    }

    func testResumeRejectsResetReplacementMissingCorrectionAndLateEvidence() throws {
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, position: "200", exit: "-4", ended: epoch - 2)
        let state = makeState(StateFixture([]), reading: paused)
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .resumeParity))
        let dispatch = Date(timeIntervalSince1970: Double(epoch))
        let deadline = dispatch.addingTimeInterval(25)
        let observed = dispatch.addingTimeInterval(5)
        var readback = ArrayReadback(confirmation: confirmation, dispatchedAt: dispatch, correct: false,
                                     lastVerificationTime: deadline)
        let rejected = [
            try parityReading(status: "RUNNING", marker: epoch, position: "199"),
            try parityReading(status: "RUNNING", marker: epoch - 1, position: "200"),
            try parityReading(status: "RUNNING", marker: epoch + 6, position: "200"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", ended: epoch - 2),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", exit: "-4"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", exit: "1"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", exit: ""),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", statusDate: epoch - 30),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", operation: "check Q"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", correction: "1"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", correction: ""),
            try parityReading(status: "RUNNING", marker: epoch, position: "unknown"),
            try parityReading(status: "RUNNING", marker: epoch, position: "16777185"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", size: 500),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", memberID: "replacement"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", name: "Other server"),
            try parityReading(status: "RUNNING", marker: epoch, position: "200", version: "7.4.2"),
        ]
        for (index, reading) in rejected.enumerated() {
            XCTAssertNil(readback.observe(reading, at: observed), "Expected rejection of sample \(index)")
        }
        let resumed = try parityReading(status: "RUNNING", marker: epoch, position: "200")
        XCTAssertNil(readback.observe(resumed, at: deadline.addingTimeInterval(1)))
        XCTAssertEqual(readback.observe(resumed, at: observed), .transitioned)
    }

    func testParityStartRejectsChangedSingleParityPreflight() async throws {
        let vars = ArrayManagementFixture.singleParityCounters
        let idle = try ArrayManagementFixture.read(vars: vars)
        let changed = try [
            ArrayManagementFixture.read(vars: vars.merging(["mdColor": "yellow-on"]) { _, value in value }),
            ArrayManagementFixture.read()
        ]
        for preflight in changed {
            let fixture = StateFixture([.success(preflight)])
            let state = makeState(fixture, reading: idle, capabilities: .release)
            try await approve(.startParity, state)
            XCTAssertEqual(state.arrayActivity?.phase, .evidenceChanged)
            let counts = await fixture.counts()
            XCTAssertEqual(counts.writes, [])
            XCTAssertEqual(counts.reads, 1)
        }
    }

    func testParityStartUsesOneExplicitCorrectionChoiceAndDefaultsOffOnReopen() async throws {
        let idle = try ArrayManagementFixture.read(vars: ArrayManagementFixture.singleParityCounters)
        for (selected, reported, delivery, expected) in [
            (nil as Bool?, "0", ArraySubmission.acknowledged, ArrayActionActivity.Phase.verified(.transitioned, ambiguousDelivery: false)),
            (true, "1", .ambiguous, .verified(.transitioned, ambiguousDelivery: true)),
            (true, "0", .acknowledged, .unconfirmed(.budgetExhausted, lastObserved: "Normal · Parity check · Running")),
            (true, "", .acknowledged, .unconfirmed(.budgetExhausted, lastObserved: "Normal · Parity check · Running")),
            (true, "1", .writePermission, .writePermission)
        ] {
            let running = try parityReading(status: "RUNNING", marker: epoch, correction: reported)
            let fixture = StateFixture([.success(idle), .success(running)], submission: delivery)
            let state = makeState(fixture, reading: idle, capabilities: .release)
            let dismissed = try XCTUnwrap(state.arrayConfirmation(for: .startParity))
            state.dismissArrayConfirmation(dismissed)
            XCTAssertNil(state.beginArrayAction(dismissed, correct: true))
            let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .startParity))
            let task = try XCTUnwrap(selected.map { state.beginArrayAction(confirmation, correct: $0) }
                                       ?? state.beginArrayAction(confirmation))
            XCTAssertNil(state.beginArrayAction(confirmation, correct: selected != true))
            await task.value
            XCTAssertEqual(state.arrayActivity?.phase, expected)
            let counts = await fixture.counts()
            XCTAssertEqual(counts.writes, [.startParity])
            let choices = await fixture.choices()
            XCTAssertEqual(choices, [selected ?? false])
            if delivery == .writePermission { XCTAssertEqual(counts.reads, 1) }
        }
    }

    func testSlowPreflightResponseCannotSupplyIndependentActiveRunSample() async throws {
        let running = try parityReading(status: "RUNNING", marker: epoch - 30)
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 2)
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

    func testConflictingPauseReadbackNeverVerifiesOrRetries() async throws {
        let running = try parityReading(status: "RUNNING", marker: epoch - 30)
        let conflicts = try [
            parityReading(status: "PAUSED", marker: epoch - 20, exit: "-4", ended: epoch + 1),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 1, statusDate: epoch - 20),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 1, operation: "check Q"),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 1, correction: "1"),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 1, correction: "?"),
            parityReading(status: "PAUSED", marker: epoch - 30, position: "0", exit: "-4", ended: epoch + 1),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "0", ended: epoch + 1),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch - 1),
            parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 90),
            parityReading(status: "CANCELLED", marker: epoch - 30, exit: "-4", ended: epoch + 1)
        ]
        for conflict in conflicts {
            let fixture = StateFixture([.success(running), .success(running)] + Array(repeating: .success(conflict), count: 8))
            let state = makeState(fixture, reading: running)
            try await approve(.pauseParity, state)
            guard case .unconfirmed(.budgetExhausted, _) = state.arrayActivity?.phase else {
                XCTFail("Conflicting readback was accepted")
                continue
            }
            let counts = await fixture.counts()
            XCTAssertEqual(counts.writes, [.pauseParity])
        }
    }

    func testParityStartAndExactRunCancellationOrCompletion() async throws {
        let idle = try ArrayManagementFixture.read()
        let active = try parityReading(status: "RUNNING", marker: epoch)
        let startFixture = StateFixture([.success(idle), .success(active)])
        let startState = makeState(startFixture, reading: idle)
        try await approve(.startParity, startState)
        XCTAssertEqual(startState.arrayActivity?.phase, .verified(.transitioned, ambiguousDelivery: false))

        let running = try parityReading(status: "RUNNING", marker: epoch - 30)
        let paused = try parityReading(status: "PAUSED", marker: epoch - 30, exit: "-4", ended: epoch + 1)
        for (status, exit, expected): (String, String, ArrayVerifiedResult) in [
            ("CANCELLED", "-4", .parityCancelled), ("COMPLETED", "0", .parityFinished)
        ] {
            let terminal = try parityReading(status: status, marker: epoch - 30, exit: exit, ended: epoch + 1)
            let fixture = StateFixture([running, running, paused, terminal].map { .success($0) })
            let state = makeState(fixture, reading: running)
            try await approve(.cancelParity, state)
            XCTAssertEqual(state.arrayActivity?.phase, .verified(expected, ambiguousDelivery: false))
            let counts = await fixture.counts()
            XCTAssertEqual(counts.reads, 4)
            XCTAssertEqual(counts.writes, [.cancelParity])
        }
    }

    func testCancelPausedRunKeepsPreDispatchPauseMarkerAndNeverRetries() async throws {
        let start = epoch - 30
        let end = epoch - 2
        let paused = try parityReading(status: "PAUSED", marker: start, exit: "-4", ended: end)
        let unchangedCancel = try parityReading(status: "CANCELLED", marker: start, exit: "-4", ended: end)
        let fixture = StateFixture([paused, paused, unchangedCancel].map { .success($0) })
        let state = makeState(fixture, reading: paused)
        try await approve(.cancelParity, state)
        XCTAssertEqual(state.arrayActivity?.phase, .verified(.parityCancelled, ambiguousDelivery: false))
        let counts = await fixture.counts()
        XCTAssertEqual(counts.writes, [.cancelParity])
        XCTAssertEqual(counts.reads, 3)

        let running = try parityReading(status: "RUNNING", marker: start)
        let conflicts = try [
            (running, unchangedCancel),
            (paused, paused),
            (paused, parityReading(status: "CANCELLED", marker: start - 10, exit: "-4", ended: end)),
            (paused, parityReading(status: "CANCELLED", marker: start, exit: "-4", ended: end - 1)),
            (paused, parityReading(status: "CANCELLED", marker: start, exit: "-4", ended: epoch + 1)),
            (paused, parityReading(status: "CANCELLED", marker: start, exit: "-4", ended: end, correction: "1"))
        ]
        for (baseline, conflict) in conflicts {
            let fixture = StateFixture([.success(baseline), .success(baseline)] + Array(repeating: .success(conflict), count: 8))
            let state = makeState(fixture, reading: baseline)
            try await approve(.cancelParity, state)
            guard case .unconfirmed(.budgetExhausted, _) = state.arrayActivity?.phase else {
                XCTFail("Conflicting readback was accepted")
                continue
            }
            let counts = await fixture.counts()
            XCTAssertEqual(counts.writes, [.cancelParity])
        }
    }

    func testPauseAndPausedCancelRequireReadbackEvidenceBeforeSending() throws {
        let start = epoch - 30
        let missingCorrection = try parityReading(status: "RUNNING", marker: start, correction: "?")
        let unstampedPause = try parityReading(status: "PAUSED", marker: start)
        let unknownPauseCorrection = try parityReading(
            status: "PAUSED", marker: start, exit: "-4", ended: epoch - 2, correction: "?"
        )
        let missingPosition = try parityReading(status: "PAUSED", marker: start, position: "0", exit: "-4", ended: epoch - 2)
        for (action, reading): (ArrayManagementAction, DashboardReading) in [
            (.pauseParity, missingCorrection), (.cancelParity, unstampedPause),
            (.cancelParity, unknownPauseCorrection), (.cancelParity, missingPosition)
        ] {
            let state = makeState(StateFixture([]), reading: reading)
            XCTAssertEqual(state.arrayEligibility(action), .failure(.parityEvidence))
            XCTAssertNil(state.arrayConfirmation(for: action))
        }
    }

    func testPausedCancellationCannotBeConfirmedByLateManualReadback() throws {
        let start = epoch - 30
        let end = epoch - 2
        let paused = try parityReading(status: "PAUSED", marker: start, exit: "-4", ended: end)
        let cancelled = try parityReading(status: "CANCELLED", marker: start, exit: "-4", ended: end)
        let state = makeState(StateFixture([]), reading: paused)
        let confirmation = try XCTUnwrap(state.arrayConfirmation(for: .cancelParity))
        let dispatch = Date(timeIntervalSince1970: Double(epoch))
        let deadline = dispatch.addingTimeInterval(20)
        var readback = ArrayReadback(confirmation: confirmation, dispatchedAt: dispatch, correct: false,
                                     lastVerificationTime: deadline)
        XCTAssertNil(readback.observe(cancelled, at: deadline.addingTimeInterval(1)))
        XCTAssertEqual(readback.observe(cancelled, at: deadline), .parityCancelled)
    }

    private func makeState(
        _ fixture: StateFixture, clock: TestClock? = nil, reading: DashboardReading,
        capabilities: ArrayManagementCapabilities = ArrayManagementFixture.capabilities
    ) -> FunraidState {
        let clock = clock ?? TestClock(epoch: epoch)
        var dependencies = ArrayManagementDependencies(
            read: { _, _, _ in try await fixture.read() },
            write: { action, _, correct in await fixture.write(action, correct: correct) }
        )
        dependencies.capabilities = capabilities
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
        status: String, marker: Int, position: String = "1", exit: String = "0", ended: Int = 0,
        statusDate: Int? = nil, operation: String = "check P", correction: String = "0",
        size: Int = 16_777_184, memberID: String = "fixture-parity", name: String = "Fixture Tower", version: String = "7.4.1"
    ) throws -> DashboardReading {
        let date = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(statusDate ?? marker)))
        let active = status == "RUNNING" || status == "PAUSED"
        return try ArrayManagementFixture.read(vars: [
            "mdResync": status == "RUNNING" ? 16_777_184 : 0, "mdResyncDt": status == "RUNNING" ? "2" : "0",
            "mdResyncPos": active ? position : "0", "mdResyncSize": size, "mdResyncAction": operation,
            "mdResyncCorr": correction, "sbSynced": marker, "sbSynced2": ended, "sbSyncExit": exit,
            "name": name, "version": version
        ], array: [
            "parityCheckStatus": ["status": status, "date": date],
            "parities": [["idx": 0, "status": "DISK_OK", "memberID": memberID]]
        ])
    }
}

private actor StateFixture {
    private var snapshots: [Result<DashboardReading, UnraidError>]
    private var reads = 0
    private var writes: [ArrayManagementAction] = []
    private var writeChoices: [Bool] = []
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

    func write(_ action: ArrayManagementAction, correct: Bool) async -> ArraySubmission {
        writes.append(action)
        writeChoices.append(correct)
        if holdWrite {
            await withCheckedContinuation { heldWrite = $0 }
        }
        return submission
    }

    func counts() -> (reads: Int, writes: [ArrayManagementAction]) { (reads, writes) }
    func choices() -> [Bool] { writeChoices }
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
