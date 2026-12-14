import Foundation
import SwiftUI
import XCTest
@testable import Funraid

final class DashboardReadingTests: XCTestCase {
    func testDiskStatusPresentationUsesReportedConditionAndMochaColor() {
        let cases: [(String?, String, Color)] = [
            ("DISK_OK", "Normal", .mochaGreen),
            ("DISK_NP", "Not present", .mochaText),
            ("DISK_NP_MISSING", "Missing", .mochaRed),
            ("DISK_DSBL", "Disabled", .mochaRed),
            ("DISK_NP_DSBL", "Missing and disabled", .mochaRed),
            ("DISK_DSBL_NEW", "Disabled replacement", .mochaRed),
            ("DISK_WRONG", "Wrong drive", .mochaRed),
            ("DISK_INVALID", "Invalid", .mochaWarning),
            ("DISK_NEW", "New drive", .mochaWarning),
            ("FUTURE_CODE", "FUTURE_CODE", .mochaText),
            (nil, "Unavailable", .mochaText),
        ]

        for (status, title, color) in cases {
            let presentation = DiskStatusPresentation(status)
            XCTAssertEqual(presentation.title, title, status ?? "nil")
            XCTAssertEqual(presentation.color, color, status ?? "nil")
        }
        XCTAssertEqual(DiskStatusPresentation(nil, unavailable: "Unknown").title, "Unknown")
    }

    func testHealthySingleParityArrayIgnoresUnassignedSecondParityCount() throws {
        let response = """
            {"data":{
                "vars":{"name":"Test Tower","version":"7.4.1","mdColor":"green-on","mdNumMissing":0,
                        "mdNumDisabled":1,"mdResyncAction":"check P"},
                "array":{"state":"STARTED",
                    "disks":[{"idx":1,"status":"DISK_OK"},{"idx":2,"status":"DISK_OK"},{"idx":3,"status":"DISK_OK"},
                             {"idx":4,"status":"DISK_OK"},{"idx":5,"status":"DISK_OK"}],
                    "parities":[{"idx":0,"status":"DISK_OK"}],
                    "parityCheckStatus":{"status":"COMPLETED","running":null,"paused":null}}
            }}
            """
        let reading = try read(response)

        XCTAssertNil(reading.array.management)
        XCTAssertEqual(reading.array.status, .started)
        XCTAssertEqual(reading.array.disabledCount, 0)
        XCTAssertTrue(reading.array.namedDiskIssues.isEmpty)
        XCTAssertFalse(reading.array.hasUnavailableSlotDetails)
        XCTAssertTrue(reading.array.hasCompleteDriveList)
        XCTAssertEqual(reading.array.attachedDrives.map(\.slot), [
            .data(1), .data(2), .data(3), .data(4), .data(5), .parity(0)
        ])
        XCTAssertEqual(reading.array.attachedDrives.map(\.status), Array(repeating: "DISK_OK", count: 6))
        XCTAssertEqual(reading.parityCheck, .idle)
    }

    func testDisabledCountRemainsWhenSingleParityHealthIsUnconfirmed() throws {
        for healthFields in [
            #""mdNumMissing":0,"mdNumDisabled":1"#,
            #""mdColor":"yellow-on","mdNumMissing":0,"mdNumDisabled":1"#,
            #""mdColor":"green-on","mdNumMissing":0,"mdNumDisabled":2"#
        ] {
            let response = """
                {"data":{"vars":{"version":"7.4.1",\(healthFields)},
                         "array":{"state":"STARTED","disks":[{"idx":1,"status":"DISK_OK"}],
                                  "parities":[{"idx":0,"status":"DISK_OK"}]}}}
                """
            let reading = try read(response)

            XCTAssertEqual(reading.array.status, .startedHealthUnconfirmed, healthFields)
            XCTAssertTrue(reading.array.hasUnavailableSlotDetails, healthFields)
        }
    }

    func testReportsAssignedSecondParityAsDisabled() throws {
        let response = """
            {"data":{"vars":{"version":"7.4.1","mdColor":"green-on","mdNumMissing":0,"mdNumDisabled":1},
                     "array":{"state":"STARTED","disks":[{"idx":1,"status":"DISK_OK"}],
                              "parities":[{"idx":0,"status":"DISK_OK"},{"idx":29,"status":"DISK_DSBL"}]}}}
            """
        let reading = try read(response)

        XCTAssertEqual(reading.array.status, .degraded)
        XCTAssertEqual(reading.array.disabledCount, 1)
        XCTAssertEqual(reading.array.namedDiskIssues, [DiskIssue(slot: .parity(29), condition: .disabled)])
    }

    func testReportedMissingDiskConfirmsDegradationWithoutSlotDetails() throws {
        let response = """
            {"data":{"vars":{"version":"7.4.1","mdNumMissing":1,"mdNumDisabled":1},
                     "array":{"state":"STARTED","disks":[{"idx":1,"status":"DISK_OK"}]}}}
            """
        let reading = try read(response)

        XCTAssertEqual(reading.array.status, .degraded)
        XCTAssertEqual(reading.array.missingCount, 1)
        XCTAssertTrue(reading.array.hasUnavailableSlotDetails)
    }

    func testShowsReportedDataAndParitySlotDetails() throws {
        let response = """
            {"data":{
                "vars":{"name":"Test Tower","version":"7.4.0","mdNumMissing":1,"mdNumDisabled":1},
                "array":{"state":"STARTED","disks":[{"idx":3,"status":"DISK_DSBL"}],
                    "parities":[{"idx":29,"status":"DISK_NP_MISSING"}],
                    "parityCheckStatus":{"status":"NEVER_RUN"}}
            }}
            """
        let reading = try read(response)

        XCTAssertEqual(reading.array.status, .degraded)
        XCTAssertEqual(reading.array.namedDiskIssues, [
            DiskIssue(slot: .data(3), condition: .disabled),
            DiskIssue(slot: .parity(29), condition: .missing)
        ])
        XCTAssertFalse(reading.array.hasUnavailableSlotDetails)
        XCTAssertEqual(reading.array.namedDiskIssues.last?.slot?.title, "Parity 2")
    }

    func testPartialSlotAndActionErrorsKeepIndependentValues() throws {
        let response = """
            {"data":{
                "vars":{"name":"Test Tower","version":"7.4.0","mdNumDisabled":2,"mdResyncAction":"check P"},
                "array":{"state":"STARTED","disks":[{"idx":2,"status":"DISK_DSBL"},{"idx":3,"status":"DISK_DSBL"}],
                    "parityCheckStatus":{"status":"RUNNING"}}
             },
             "errors":[{"path":["array","disks",0,"idx"]},{"path":["vars","mdResyncAction"]}]}
            """
        let reading = try read(response)

        XCTAssertEqual(reading.version, "7.4.0")
        XCTAssertEqual(reading.array.status, .degraded)
        XCTAssertEqual(reading.array.namedDiskIssues.map(\.slot), [.data(3)])
        XCTAssertEqual(reading.array.disabledCount, 2)
        XCTAssertTrue(reading.array.hasUnavailableSlotDetails)
        XCTAssertEqual(reading.array.attachedDrives.first, AttachedDrive(slot: nil, status: "DISK_DSBL"))
        XCTAssertEqual(reading.parityCheck, .unavailable)
    }

    func testDriveTablePreservesOtherStatusesWhenOneFieldOrListIsUnavailable() throws {
        let response = """
            {"data":{"vars":{"version":"7.4.1"},"array":{"state":"STARTED",
                     "disks":[{"idx":1,"status":"DISK_INVALID"},{"idx":2,"status":"DISK_OK"}],
                     "parities":[{"idx":0,"status":"DISK_OK"}]}},
             "errors":[{"path":["array","disks",1,"status"]},{"path":["array","parities"]}]}
            """
        let reading = try read(response)

        XCTAssertFalse(reading.array.hasCompleteDriveList)
        XCTAssertEqual(reading.array.attachedDrives, [
            AttachedDrive(slot: .data(1), status: "DISK_INVALID"),
            AttachedDrive(slot: .data(2), status: nil)
        ])
    }

    func testStoppedAndUnrecognizedArrayStates() throws {
        let stopped = try read("""
            {"data":{"vars":{"version":"7.4.0","mdNumDisabled":1},"array":{"state":"STOPPED"}}}
            """)
        let unknown = try read("""
            {"data":{"vars":{"version":"7.4.0"},"array":{"state":"UNKNOWN","parityCheckStatus":{"status":"MISSING"}}}}
            """)

        XCTAssertEqual(stopped.array.status, .stopped)
        XCTAssertEqual(unknown.array.status, .unavailable)
        XCTAssertEqual(unknown.parityCheck, .unavailable)
    }

    func testOnlyParityCheckActionsReportRunningOrPaused() throws {
        let response = """
            {"data":{"vars":{"name":"Test Tower","version":"7.4.1","mdResyncAction":"check P"},
                     "array":{"state":"STARTED","parityCheckStatus":{"status":"RUNNING","running":null,"paused":null}}}}
            """

        XCTAssertEqual(try read(response).parityCheck, .running)
        XCTAssertEqual(ParityCheckStatus(apiStatus: "PAUSED", resyncAction: "check P Q"), .paused)
        XCTAssertEqual(ParityCheckStatus(apiStatus: "RUNNING", resyncAction: "check"), .idle)
        XCTAssertEqual(ParityCheckStatus(apiStatus: "RUNNING", resyncAction: "recon 3"), .idle)
        XCTAssertEqual(ParityCheckStatus(apiStatus: "RUNNING", resyncAction: "recon P"), .idle)
        XCTAssertEqual(ParityCheckStatus(apiStatus: "RUNNING", resyncAction: nil), .unavailable)
        XCTAssertEqual(ParityCheckStatus(apiStatus: "RUNNING", resyncAction: "check X"), .unavailable)
    }

    func testCurrentResyncPositionAndDeltaTimeIdentifyParityActivity() throws {
        let response = """
            {"data":{
                "vars":{"version":"7.4.1","mdResyncAction":"check P","mdResyncPos":"1654403384","mdResyncDt":"30"},
                "array":{"state":"STARTED","parityCheckStatus":{"status":"COMPLETED"}}
            }}
            """

        XCTAssertEqual(try read(response).parityCheck, .running)
        XCTAssertEqual(ParityCheckStatus(
            apiStatus: "RUNNING", resyncAction: "check P", resyncPosition: "2454403384", resyncDeltaTime: "0"
        ), .paused)
        XCTAssertEqual(ParityCheckStatus(
            apiStatus: "COMPLETED", resyncAction: "check P", resyncPosition: "0", resyncDeltaTime: "0"
        ), .idle)
    }

    private func read(_ response: String) throws -> DashboardReading {
        try UnraidClient.reading(from: Data(response.utf8), statusCode: 200)
    }
}
