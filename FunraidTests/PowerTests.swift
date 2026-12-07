import Foundation
import XCTest
@testable import Funraid

@MainActor
final class PowerTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testMapsDocumentedFlagsInOrderAndDoesNotPromoteFallbackStatus() {
        XCTAssertEqual(PowerStatus.parse(" ONLINE  onbatt LOWBATT REPLACEBATT OVERLOAD OFFLINE COMMLOST NOBATT SLAVEDOWN CAL TRIM BOOST SLAVE "), [
            .online, .onBattery, .lowBattery, .replaceBattery, .overload, .offline, .communicationLost,
            .noBattery, .sourceUnavailable, .calibrating, .trimming, .boosting, .networkClient,
        ])
        XCTAssertEqual(PowerStatus.parse("unknown ONBATT ONBATT LOWBATT"), [.onBattery, .lowBattery])
        XCTAssertEqual(PowerStatus.parse("Shutting   Down"), [.shuttingDown])
        XCTAssertEqual(PowerStatus.parse(" Online "), [])
        XCTAssertEqual(PowerStatus.parse("unknown"), [])
    }

    func testUsesSavedKeyAndPreservesValidMeasurementsAndIdentity() async throws {
        let client = client(with: [.init(200, """
            {"data":{"upsDevices":[
                {"id":"ups1","name":"My UPS","status":"Online","battery":{"chargeLevel":100,"estimatedRuntime":3600}},
                {"id":"b","name":"Device 10","status":"ONBATT LOWBATT","battery":{"chargeLevel":100,"estimatedRuntime":3600}},
                {"id":"a","name":"Device 2","status":"ONLINE","battery":{"chargeLevel":0,"estimatedRuntime":0}},
                {"id":"a","name":"Duplicate","status":"ONLINE","battery":{"chargeLevel":30,"estimatedRuntime":80}},
                {"id":"ups1","name":"Device 11","status":"Online","battery":{"chargeLevel":80,"estimatedRuntime":20}},
                {"id":"c","name":"Device 12","status":"ONLINE","battery":{"chargeLevel":101,"estimatedRuntime":-1}}
            ]}}
            """)])
        let reading = try await client.fetchPower(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.devices.map(\.name), ["Device 2", "Device 10", "Device 11", "Device 12"])
        XCTAssertEqual(reading.devices.map(\.chargePercent), [0, 100, 80, nil])
        XCTAssertEqual(reading.devices.map(\.runtimeSeconds), [0, 3600, 20, nil])
        XCTAssertEqual(reading.devices.map(\.chargeMayBeDefault), [false, true, false, false])
        XCTAssertEqual(reading.devices.map(\.runtimeMayBeDefault), [false, true, false, false])
        XCTAssertTrue(reading.devices[2].status.isEmpty)

        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        let body = try XCTUnwrap(request.httpBody)
        let operation = try JSONDecoder().decode([String: String].self, from: body)
        XCTAssertEqual(operation["query"], "query FunraidPower { upsDevices { id name status battery { chargeLevel estimatedRuntime } } }")
    }

    func testPreservesSiblingsOfMalformedAndErrorAffectedFields() async throws {
        let client = client(with: [.init(200, """
            {"data":{"upsDevices":[
                {"id":"z","name":"Zulu","status":"ONLINE","battery":{"chargeLevel":71,"estimatedRuntime":601}},
                {"id":"a","name":"Alpha","status":"ONBATT","battery":{"chargeLevel":"71","estimatedRuntime":602}},
                {"id":"x","name":"Affected identity","status":"ONLINE"},false
            ]},"errors":[{"path":["upsDevices",0,"battery","estimatedRuntime"]},{"path":["upsDevices",2,"id"]},
            {"path":["unrelated"],"extensions":{"code":"FORBIDDEN"}}]}
            """)])
        let reading = try await client.fetchPower(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.devices.map(\.name), ["Alpha", "Zulu"])
        XCTAssertEqual(reading.devices.map(\.chargePercent), [nil, 71])
        XCTAssertEqual(reading.devices.map(\.runtimeSeconds), [602, nil])
    }

    func testSuppressesBatteryWhenDeviceDataCannotBeRead() async throws {
        let client = client(with: [.init(200, """
            {"data":{"upsDevices":[
                {"id":"1","name":"Case 1","status":"ONLINE COMMLOST","battery":{"chargeLevel":33,"estimatedRuntime":602}},
                {"id":"2","name":"Case 2","status":"NOBATT","battery":{"chargeLevel":33,"estimatedRuntime":602}},
                {"id":"3","name":"Case 3","status":"OFFLINE","battery":{"chargeLevel":33,"estimatedRuntime":602}},
                {"id":"4","name":"Case 4","status":"SLAVEDOWN","battery":{"chargeLevel":33,"estimatedRuntime":602}}
            ]}}
            """)])
        let reading = try await client.fetchPower(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.devices.count, 4)
        XCTAssertTrue(reading.devices.allSatisfy { $0.chargePercent == nil && $0.runtimeSeconds == nil })
    }

    func testDistinguishesEmptyFromMissingPlaceholderAndFailedLists() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"upsDevices":[]}}"#),
            .init(200, #"{"data":{"upsDevices":null}}"#),
            .init(200, #"{"data":{"upsDevices":[{"id":"ups1","name":"My UPS"}]}}"#),
            .init(200, #"{"data":{"upsDevices":[]},"errors":[{"path":["upsDevices",0]}]}"#),
            .init(200, #"{"data":{"upsDevices":[]},"errors":[{"message":"No data"}]}"#)
        ])
        let reading = try await client.fetchPower(for: profile)
        XCTAssertTrue(reading.devices.isEmpty)
        XCTAssertFalse(reading.isPartial)
        for _ in 0..<4 { await expectError(PowerReadError.unavailable, client: client) }
    }

    func testDistinguishesKeyRejectionPermissionAndUnavailable() async {
        let client = client(with: [
            .init(403, ""),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"errors":[{"path":["upsDevices",0],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}},{"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
            .init(500, "")
        ])
        for _ in 0..<3 { await expectError(PowerReadError.permissionRequired, client: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, client: client) }
        await expectError(PowerReadError.unavailable, client: client)
    }

    func testFailedRefreshRetainsSnapshotAndProfileResetClearsIt() async {
        let timestamp = Date(timeIntervalSince1970: 100)
        let client = client(with: [
            .init(200, #"{"data":{"upsDevices":[]}}"#), .init(403, "")
        ])
        let state = FunraidState(powerReader: { profile in
            let reading = try await client.fetchPower(for: profile)
            return PowerReading(devices: reading.devices, isPartial: reading.isPartial, fetchedAt: timestamp)
        })
        state.setProfile(profile, reading: nil)
        await state.power.refresh(for: state.profile)
        await state.power.refresh(for: state.profile)
        XCTAssertEqual(state.power.reading?.fetchedAt, timestamp)
        XCTAssertEqual(state.power.error as? PowerReadError, .permissionRequired)
        state.setProfile(nil, reading: nil)
        XCTAssertNil(state.power.reading)
        XCTAssertNil(state.power.error)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.fetchPower(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
