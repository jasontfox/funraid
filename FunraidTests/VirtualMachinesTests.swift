import Foundation
import XCTest
@testable import Funraid

@MainActor
final class VirtualMachinesTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "limited-test-key")

    func testPowerStates() {
        let cases: [(String?, VirtualMachine.PowerState)] = [
            ("RUNNING", .running), ("IDLE", .waiting), ("PAUSED", .paused),
            ("SHUTDOWN", .shuttingDown), ("SHUTOFF", .stopped), ("CRASHED", .crashed),
            ("PMSUSPENDED", .suspended), ("NOSTATE", .unknown), ("FUTURE", .unknown), (nil, .unknown)
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(VirtualMachine.PowerState(apiValue: raw), expected)
        }
    }

    func testDecodesPartialRowsAndUsesTheSavedConnection() async throws {
        let client = client(with: [.init(200, """
            {"data":{"vms":{"domains":[
                {"id":"z","name":"Zulu","state":"RUNNING"},
                {"id":"b","name":"Alpha","state":"PAUSED"},
                {"id":"a","name":"Alpha","state":"SHUTOFF"},
                {"id":"a","name":"Exclude duplicate","state":"RUNNING"},
                {"id":"d","name":15,"state":["invalid"]},
                {"id":"e","name":"Denied name","state":"CRASHED"},
                {"id":"excluded","name":"Exclude row","state":"RUNNING"},
                {"id":"blocked","name":"Exclude ID","state":"SHUTOFF"},
                {"id":"","name":"Invalid ID","state":"PAUSED"}, {"id":1}, {}, null
            ]}},"errors":[
                {"path":["vms","domains",0,"state"]},
                {"path":["vms","domains",5,"name"]},
                {"path":["vms","domains",6]},
                {"path":["vms","domains",7,"id"]}
            ]}
            """)])
        let reading = try await client.virtualMachines(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.rows.map(\.id), ["a", "b", "d", "e", "z"])
        XCTAssertEqual(reading.rows.map(\.name), ["Alpha", "Alpha", "Unnamed VM", "Unnamed VM", "Zulu"])
        XCTAssertEqual(reading.rows.map(\.state), [.stopped, .paused, .unknown, .crashed, .unknown])
        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        struct Operation: Decodable { let query: String }
        let operation = try JSONDecoder().decode(Operation.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(operation.query, "query FunraidVirtualMachines { vms { domains { id name state } } }")
    }

    func testUnavailableServiceAndCleanEmptyListDiffer() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"vms":{"domains":[]}}}"#),
            .init(200, #"{"data":{}}"#),
            .init(200, #"{"data":{"vms":null}}"#),
            .init(200, #"{"data":{"vms":{}}}"#),
            .init(200, #"{"data":{"vms":{"domains":null}},"errors":[{"path":["vms","domains"]}]}"#),
            .init(200, #"{"data":{"vms":{"domains":[]}},"errors":[{"path":["vms"]}]}"#),
            .init(200, #"{"data":{"vms":{"domains":[]}},"errors":[{}]}"#),
            .init(200, #"{"data":{"vms":{"domains":[{"name":"No usable ID"}]}}}"#)
        ])
        let empty = try await client.virtualMachines(for: profile)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertFalse(empty.isPartial)
        for _ in 0..<7 { await expectError(VirtualMachinesReadError.unavailable, from: client) }
    }

    func testAuthorizationDoesNotPreventAnAuthorizedDashboardRead() async throws {
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"data":{"vms":null},"errors":[{"path":["vms"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"data":{"vars":{"name":"Tower","version":"7.4.1"}}}"#),
            .init(200, #"{"errors":[{"path":["vms","domains"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        await expectError(VirtualMachinesReadError.permissionRequired, from: client)
        await expectError(VirtualMachinesReadError.permissionRequired, from: client)
        let dashboard = try await client.dashboard(for: profile)
        XCTAssertEqual(dashboard.name, "Tower")
        XCTAssertTrue(FixtureProtocol.requests.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey })
        await expectError(VirtualMachinesReadError.permissionRequired, from: client)
        await expectError(VirtualMachinesReadError.permissionRequired, from: client)
        await expectError(UnraidError.rejectedKey, from: client)
        await expectError(UnraidError.rejectedKey, from: client)
    }

    func testLateResultCannotReplaceNewProfile() async throws {
        let old = VirtualMachinesReading(rows: [], isPartial: false, fetchedAt: .distantPast)
        let fresh = VirtualMachinesReading(rows: [], isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: fresh, replacementKey: replacement.apiKey)
        let state = FunraidState(virtualMachinesReader: { try await held.read($0) })
        state.setProfile(profile, reading: nil)
        await state.virtualMachines.refresh(for: state.profile)
        await state.virtualMachines.refresh(for: state.profile)
        XCTAssertEqual(state.virtualMachines.reading, old)
        XCTAssertEqual(state.virtualMachines.error as? UnraidError, .timedOut)

        let oldLoad = Task { await state.virtualMachines.refresh(for: state.profile) }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.virtualMachines.reading)
        XCTAssertNil(state.virtualMachines.error)
        await state.virtualMachines.refresh(for: state.profile)
        await held.release()
        await oldLoad.value
        XCTAssertEqual(state.virtualMachines.reading, fresh)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.virtualMachines(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
