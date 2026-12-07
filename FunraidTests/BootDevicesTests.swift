import Foundation
import XCTest
@testable import Funraid

@MainActor
final class BootDevicesTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testUsesSavedEndpointAndReadsFlashCapacityInDecimalUnits() async throws {
        let client = client(with: [.init(200, """
            {"data":{"array":{"bootDevices":[
                {"idx":30,"type":"FLASH","status":"DISK_OK","fsType":"vfat","fsSize":4000,"fsFree":2600}
            ]}}}
            """)])
        let reading = try await client.fetchBootDevices(for: profile)
        XCTAssertFalse(reading.isPartial)
        let row = try XCTUnwrap(reading.rows.first)
        XCTAssertEqual(row.id, 30)
        XCTAssertEqual(row.kind, .flash)
        XCTAssertEqual(row.status, "DISK_OK")
        XCTAssertEqual(row.filesystem, "vfat")
        XCTAssertEqual(row.capacity?.totalBytes, 4_000_000)
        XCTAssertEqual(row.capacity?.freeBytes, 2_600_000)
        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        let query = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))["query"]
        XCTAssertEqual(query, "query FunraidBootDevices { array { bootDevices { idx type status fsType fsSize fsFree } } }")
    }

    func testKeepsInternalMembersSeparateAndPreservesPartialFields() async throws {
        let client = client(with: [.init(200, """
            {"data":{"array":{"bootDevices":[
                {"idx":42,"type":"BOOT","status":"DISK_OK","fsType":"zfs","fsSize":1000,"fsFree":1001},
                {"idx":41,"type":"BOOT","status":"DISK_DSBL","fsType":"zfs","fsSize":1000,"fsFree":0},
                {"idx":42,"type":"other"},{"idx":-1},{"idx":"bad"},
                {"idx":43,"type":false,"status":true,"fsType":" ","fsSize":9223372036854776,"fsFree":1},
                {"idx":44,"type":"BOOT","status":"DISK_OK","fsType":"zfs","fsSize":1000,"fsFree":"20"}
            ]}},"errors":[{"path":["array","bootDevices",0,"status"]},{"path":["unrelated"],"extensions":{"code":"FORBIDDEN"}}]}
            """)])
        let reading = try await client.fetchBootDevices(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.rows.map(\.id), [41, 42, 43, 44])
        XCTAssertEqual(reading.rows.map(\.kind), [.internalBoot, .internalBoot, .unknown, .internalBoot])
        XCTAssertEqual(reading.rows.map(\.status), ["DISK_DSBL", nil, nil, "DISK_OK"])
        XCTAssertEqual(reading.rows.map(\.filesystem), ["zfs", "zfs", nil, "zfs"])
        XCTAssertEqual(reading.rows.map { $0.capacity?.totalBytes }, [1_000_000, 1_000_000, nil, 1_000_000])
        XCTAssertEqual(reading.rows.map { $0.capacity?.freeBytes }, [0, nil, nil, nil])
    }

    func testAcceptsEmptyListAndRejectsMissingUnusableAndErrorAffectedLists() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"array":{"bootDevices":[]}}}"#),
            .init(200, #"{"data":{"array":{"bootDevices":null}}}"#),
            .init(200, #"{"data":{"array":{"bootDevices":[{"idx":-1}]}}}"#),
            .init(200, #"{"data":{"array":{"bootDevices":[]}},"errors":[{"path":["array","bootDevices",0]}]}"#),
            .init(200, #"{"data":{"array":{"bootDevices":[]}},"errors":[{"path":["array","bootDevices"]}]}"#),
        ])
        let empty = try await client.fetchBootDevices(for: profile)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertFalse(empty.isPartial)
        for _ in 0..<4 { await expectError(BootDevicesReadError.unavailable, client: client) }
    }

    func testHandlesPermissionAndKeyFailure() async {
        let client = client(with: [
            .init(403, ""),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"errors":[{"path":["array","bootDevices"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}},{"path":["array"],"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
        ])
        for _ in 0..<3 { await expectError(BootDevicesReadError.permissionRequired, client: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, client: client) }
    }

    func testProfileChangeClearsStaleBootSnapshotAndDiscardsLateReply() async throws {
        let old = BootDevicesReading(rows: [], isPartial: true, fetchedAt: .distantPast)
        let updated = BootDevicesReading(rows: [], isPartial: false, fetchedAt: .now)
        let other = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let holder = HeldRefresh(original: old, replacement: updated, replacementKey: other.apiKey)
        let state = FunraidState(bootDevicesReader: { try await holder.read($0) })
        state.setProfile(profile, reading: nil)
        await state.bootDevices.refresh(for: state.profile)
        await state.bootDevices.refresh(for: state.profile)
        XCTAssertEqual(state.bootDevices.reading, old)
        XCTAssertNotNil(state.bootDevices.error)

        let delayed = Task { await state.bootDevices.refresh(for: state.profile) }
        await holder.waitForHeldRefresh()
        state.setProfile(other, reading: nil)
        XCTAssertNil(state.bootDevices.reading)
        XCTAssertNil(state.bootDevices.error)
        await state.bootDevices.refresh(for: state.profile)
        await holder.release()
        await delayed.value
        XCTAssertEqual(state.bootDevices.reading, updated)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.fetchBootDevices(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
