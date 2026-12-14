import Foundation
import XCTest
@testable import Funraid

final class ArrayManagementReadingTests: XCTestCase {
    func testStableModesAndBlockedConflicts() throws {
        for (array, md, fs, start, expected): (String, String, String, String, ArrayOperatingMode) in [
            ("STARTED", "STARTED", "Started", "Normal", .normal),
            ("STARTED", "STARTED", "Started", "Maintenance", .maintenance),
            ("STOPPED", "STOPPED", "Stopped", "Maintenance", .stopped),
            ("STOPPED", "STARTED", "Stopping", "Normal", .transition),
            ("NEW_ARRAY", "NEW_ARRAY", "Stopped", "Normal", .transition),
            ("STOPPED", "STARTED", "Started", "Normal", .unknown),
            ("STARTED", "STARTED", "Started", "Other", .unknown)
        ] {
            let reading = try ArrayManagementFixture.read(vars: ["mdState": md, "fsState": fs, "startMode": start],
                                                          array: ["state": array])
            XCTAssertEqual(reading.array.management?.mode, expected)
        }
    }

    func testReleaseCapabilitiesAreLimitedToVerifiedParityActionsOn741() throws {
        for action in ArrayManagementAction.allCases {
            XCTAssertEqual(ArrayManagementCapabilities.release.supports(action, version: "7.4.1"), !action.isArrayTransition)
            XCTAssertFalse(ArrayManagementCapabilities.release.supports(action, version: "7.4.0"))
            XCTAssertFalse(ArrayManagementCapabilities.release.supports(action, version: "7.4.2"))
        }
        let evidence = try XCTUnwrap(ArrayManagementFixture.read().array.management)
        XCTAssertEqual(evidence.eligibility(.stopArray, version: "7.4.1", at: .now, capabilities: .release), .failure(.unsupported))
        XCTAssertEqual(evidence.eligibility(.stopArray, version: "7.4.2", at: .now, capabilities: ArrayManagementFixture.capabilities),
                       .failure(.unsupported))
        XCTAssertNoThrow(try evidence.eligibility(.stopArray, version: "7.4.1", at: .now,
                                                   capabilities: ArrayManagementFixture.capabilities).get())
    }

    func testWorkClassificationAndProgress() throws {
        for (action, position, interval, flag, status, expected): (String, Any, String, Int, String, ArrayDiskWork) in [
            ("check P", "0", "0", 0, "NEVER_RUN", .idle(.parity([.p]))),
            ("check P", "5", "1", 1, "RUNNING", .active(.parity([.p]), .running)),
            ("check P", "5", "0", 0, "PAUSED", .active(.parity([.p]), .paused)),
            ("check", "5", "1", 1, "RUNNING", .active(.readCheck, .running)),
            ("recon P", "5", "0", 0, "PAUSED", .active(.rebuild, .paused)),
            ("clear", "0", "0", 0, "NEVER_RUN", .pending(.clear)),
            ("recon Q", "0", "0", 0, "NEVER_RUN", .pending(.rebuild)),
            ("check", "0", "1", 1, "NEVER_RUN", .unknown),
            ("check P P", "0", "0", 0, "NEVER_RUN", .unknown),
            ("check X", "0", "0", 0, "NEVER_RUN", .unknown),
            ("check P", -1, "0", 0, "NEVER_RUN", .unknown),
        ] {
            let evidence = try XCTUnwrap(ArrayManagementFixture.read(
                vars: ["mdResyncAction": action, "mdResyncPos": position, "mdResyncDt": interval, "mdResync": flag],
                array: ["parityCheckStatus": ["status": status]]
            ).array.management)
            XCTAssertEqual(evidence.work, expected)
            if case .active(.parity, _) = expected {
                XCTAssertEqual(evidence.parityProgress, 0.5)
            } else {
                XCTAssertNil(evidence.parityProgress)
            }
        }
    }

    func testParityStartRejectsIncompleteUnhealthyAndDisplayAdjustedMembership() throws {
        let identity = ArrayManagementFixture.capabilities
        for (overrides, array): ([String: Any], [String: Any]) in [
            (["mdNumDisabled": 1], [:]),
            (["mdNumDisks": 1], [:]),
            (["mdNumDisks": 3], [:]),
            (["configError": "INVALID"], [:]),
            (["mdResyncAction": "check Q"], [:]),
            ([:], ["parities": [["idx": 0, "status": "DISK_OK"]]]),
            ([:], ["parities": [
                ["idx": 0, "status": "DISK_OK", "memberID": "fixture-parity"],
                ["idx": 0, "status": "DISK_OK", "memberID": "fixture-duplicate"]
            ]])
        ] {
            let evidence = try XCTUnwrap(ArrayManagementFixture.read(vars: overrides, array: array).array.management)
            XCTAssertThrowsError(try evidence.eligibility(.startParity, version: "7.4.1", at: .now, capabilities: identity).get())
        }
        let healthy = try XCTUnwrap(ArrayManagementFixture.read().array.management)
        XCTAssertNoThrow(try healthy.eligibility(.startParity, version: "7.4.1", at: .now, capabilities: identity).get())
    }

    func testSingleParityCountersPermitOnlyParityStartWithCompleteEvidence() throws {
        let evidence = try XCTUnwrap(ArrayManagementFixture.read(
            vars: ArrayManagementFixture.singleParityCounters.merging([
                "sbSynced": 1_797_223_033, "sbSynced2": 1_797_223_036, "sbSyncExit": "-4", "mdResyncSize": 16_777_184
            ]) { _, value in value },
            array: ["parityCheckStatus": ["status": "CANCELLED", "date": "2026-12-14T04:37:13.000Z"]]
        ).array.management)
        let fingerprint = try evidence.eligibility(
            .startParity, version: "7.4.1", at: Date(timeIntervalSince1970: 1_797_223_037), capabilities: .release
        ).get()
        XCTAssertFalse(evidence.configuration.healthy)
        XCTAssertEqual(fingerprint.configuration?.disabled, 1)
        XCTAssertEqual(fingerprint.configuration?.invalid, 1)
        XCTAssertEqual(fingerprint.singleParityColor, "green-on")

        let stopped = try XCTUnwrap(ArrayManagementFixture.read(
            vars: ArrayManagementFixture.singleParityCounters.merging(["mdState": "STOPPED", "fsState": "Stopped"]) { _, value in value },
            array: ["state": "STOPPED"]
        ).array.management)
        var ordinaryStart = stopped
        ordinaryStart.normalStartPath = .init(expectedPoolsPresent: true, unlockNotRequired: true, ordinaryStartSelected: true)
        XCTAssertEqual(ordinaryStart.eligibility(.startArray, version: "7.4.1", at: .now,
                                                 capabilities: ArrayManagementFixture.capabilities), .failure(.configuration))
    }

    func testSingleParityCountersRejectUnconfirmedConfiguration() throws {
        let parity = ["idx": 0, "status": "DISK_OK", "memberID": "fixture-parity"] as [String: Any]
        let parity2 = ["idx": 29, "status": "DISK_OK", "memberID": "fixture-parity-2"] as [String: Any]
        let data = ["idx": 1, "status": "DISK_OK", "memberID": "fixture-data"] as [String: Any]
        for (vars, array): ([String: Any], [String: Any]) in [
            (["mdColor": NSNull()], [:]),
            (["mdColor": false], [:]),
            (["mdColor": "yellow-on"], [:]),
            (["mdColor": "GREEN-ON"], [:]),
            (["mdNumMissing": 1], [:]),
            (["mdNumNew": 1], [:]),
            (["mdNumErased": 1], [:]),
            (["mdNumDisabled": 0], [:]),
            (["mdNumInvalid": 0], [:]),
            (["mdNumInvalid": 2], [:]),
            (["mdNumInvalid": NSNull()], [:]),
            (["configValid": false], [:]),
            (["configError": "INVALID"], [:]),
            (["startMode": "Maintenance"], [:]),
            (["mdResyncAction": "check"], [:]),
            (["mdResyncAction": "check Q"], [:]),
            (["mdResyncAction": "check PQ"], [:]),
            (["mdNumDisks": 1], [:]),
            (["mdNumDisks": 3], [:]),
            (["mdNumDisks": 1], ["disks": []]),
            (["mdNumDisks": 3], ["parities": [parity, parity2]]),
            ([:], ["parities": [parity2]]),
            ([:], ["parities": NSNull()]),
            ([:], ["parities": [["idx": 0, "status": "DISK_OK"]]]),
            ([:], ["disks": [["idx": 1, "memberID": "fixture-data"]]]),
            ([:], ["disks": [["idx": 1, "status": "DISK_OK", "memberID": "fixture-parity"]]]),
            (["mdNumDisks": 3], ["disks": [data, ["idx": 1, "status": "DISK_OK", "memberID": "other-data"]]]),
            (["sbSyncExit": "1"], [:])
        ] {
            let evidence = try XCTUnwrap(ArrayManagementFixture.read(
                vars: ArrayManagementFixture.singleParityCounters.merging(vars) { _, value in value },
                array: array
            ).array.management)
            XCTAssertThrowsError(try evidence.eligibility(.startParity, version: "7.4.1", at: .now,
                                                           capabilities: ArrayManagementFixture.capabilities).get(),
                                 "\(vars) \(array)")
        }
        for status in ["DISK_DSBL", "DISK_INVALID", "DISK_NP_MISSING", "DISK_WRONG", "DISK_NP_DSBL"] {
            for field in ["disks", "parities"] {
                let member = (field == "disks" ? data : parity).merging(["status": status]) { _, value in value }
                let evidence = try XCTUnwrap(ArrayManagementFixture.read(
                    vars: ArrayManagementFixture.singleParityCounters, array: [field: [member]]
                ).array.management)
                XCTAssertEqual(evidence.eligibility(.startParity, version: "7.4.1", at: .now,
                                                     capabilities: ArrayManagementFixture.capabilities), .failure(.configuration))
            }
        }

        let error = ["path": ["vars", "mdColor"], "extensions": ["code": "FORBIDDEN"]] as [String: Any]
        let evidence = try XCTUnwrap(ArrayManagementFixture.read(
            vars: ArrayManagementFixture.singleParityCounters, errors: [error]
        ).array.management)
        XCTAssertEqual(evidence.eligibility(.startParity, version: "7.4.1", at: .now,
                                             capabilities: ArrayManagementFixture.capabilities), .failure(.readGrant([.variables])))
    }

    func testActiveParityRequiresCompleteUniqueDataAndParityLists() throws {
        let start = 1_797_219_516
        let observedAt = Date(timeIntervalSince1970: Double(start + 5))
        let running: [String: Any] = [
            "mdResync": 16_777_184, "mdResyncDt": "2", "mdResyncPos": "169364", "sbSynced": start
        ]
        let parityStatus = ["status": "RUNNING", "date": "2026-12-14T03:38:36.000Z"]
        for (overrides, array, expected): ([String: Any], [String: Any], ParityRunIdentity?) in [
            ([:], [:], .init(started: start, slots: [.p])),
            (["mdNumDisks": 1], [:], nil),
            (["mdNumDisks": 3], [:], nil),
            (["mdNumDisks": 1], ["disks": []], nil),
            ([:], ["parities": NSNull()], nil),
            ([:], ["parities": [["idx": 0, "status": "DISK_OK", "memberID": "fixture-data"]]], nil),
            (["mdNumDisks": 3], ["parities": [
                ["idx": 0, "status": "DISK_OK", "memberID": "fixture-parity"],
                ["idx": 0, "status": "DISK_OK", "memberID": "fixture-duplicate"]
            ]], nil)
        ] {
            let evidence = try XCTUnwrap(ArrayManagementFixture.read(
                vars: running.merging(overrides) { _, override in override },
                array: array.merging(["parityCheckStatus": parityStatus]) { _, status in status }
            ).array.management)
            XCTAssertEqual(evidence.activeRun(observedAt: observedAt), expected)
        }
    }

    func testAbsentOrdinaryStartPredicatesGateStart() throws {
        let reading = try ArrayManagementFixture.read(vars: ["mdState": "STOPPED", "fsState": "Stopped"],
                                                      array: ["state": "STOPPED"])
        var evidence = try XCTUnwrap(reading.array.management)
        XCTAssertEqual(evidence.eligibility(.startArray, version: "7.4.1", at: .now,
                                            capabilities: ArrayManagementFixture.capabilities), .failure(.ordinaryStart))
        evidence.normalStartPath = .init(expectedPoolsPresent: true, unlockNotRequired: true, ordinaryStartSelected: true)
        XCTAssertNoThrow(try evidence.eligibility(.startArray, version: "7.4.1", at: .now,
                                                  capabilities: ArrayManagementFixture.capabilities).get())
    }

    func testReadErrorsAreScopedAndPathlessEvidenceIsUnusable() throws {
        let rowError: [String: Any] = ["path": ["array", "disks", 0, "memberID"] as [Any], "extensions": ["code": "FORBIDDEN"]]
        let snapshot = try ArrayManagementFixture.read(errors: [rowError])
        let evidence = try XCTUnwrap(snapshot.array.management)
        XCTAssertEqual(evidence.grants, [.array])
        XCTAssertNil(evidence.members)
        XCTAssertEqual(snapshot.array.attachedDrives.first?.status, "DISK_OK")
        XCTAssertEqual(evidence.mode, .normal)
        XCTAssertEqual(evidence.eligibility(.startParity, version: "7.4.1", at: .now,
                                            capabilities: ArrayManagementFixture.capabilities), .failure(.readGrant([.array])))

        XCTAssertThrowsError(try ArrayManagementFixture.read(errors: [["message": "Service error"]]))
    }
}

enum ArrayManagementFixture {
    static var singleParityCounters: [String: Any] {
        ["mdColor": "green-on", "mdNumDisabled": 1, "mdNumInvalid": 1]
    }

    static let capabilities = ArrayManagementCapabilities(actionsByVersion: ["7.4.1": Set(ArrayManagementAction.allCases)])

    static func read(
        vars: [String: Any] = [:], array: [String: Any] = [:], errors: [[String: Any]] = []
    ) throws -> DashboardReading {
        return try UnraidClient.reading(from: packet(vars: vars, array: array, errors: errors), statusCode: 200)
    }

    static func packet(vars: [String: Any] = [:], array: [String: Any] = [:], errors: [[String: Any]] = []) throws -> Data {
        let variables: [String: Any] = [
            "name": "Fixture Tower", "version": "7.4.1", "mdState": "STARTED", "fsState": "Started", "startMode": "Normal",
            "mdNumDisks": 2, "mdNumMissing": 0, "mdNumDisabled": 0, "mdNumNew": 0, "mdNumInvalid": 0, "mdNumErased": 0,
            "mdResync": 0, "mdResyncPos": "0", "mdResyncDt": "0", "mdResyncSize": 10, "mdResyncAction": "check P",
            "mdResyncCorr": "0", "sbSynced": 0, "sbSynced2": 0, "sbSyncExit": "0", "sbClean": true, "configValid": true,
            "configError": NSNull()
        ]
        let storage: [String: Any] = [
            "state": "STARTED",
            "disks": [["idx": 1, "status": "DISK_OK", "memberID": "fixture-data"]],
            "parities": [["idx": 0, "status": "DISK_OK", "memberID": "fixture-parity"]],
            "parityCheckStatus": ["status": "NEVER_RUN", "date": NSNull()]
        ]
        return try JSONSerialization.data(withJSONObject: [
            "data": ["vars": variables.merging(vars) { _, value in value }, "array": storage.merging(array) { _, value in value }],
            "errors": errors
        ])
    }
}
