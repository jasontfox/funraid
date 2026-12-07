import Foundation
import XCTest
@testable import Funraid

@MainActor
final class StorageDetailTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testCapacityAndIndependentRequestWithSharedKey() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"vars":{"name":"Tower","version":"7.4.0"}}}"#),
            .init(200, """
                {"data":{"array":{
                  "capacity":{"kilobytes":{"total":"10000","used":"4000","free":"6000"}},
                  "disks":[
                    {"idx":2,"name":"disk2","status":"DISK_OK","fsSize":4000,"fsUsed":0,"fsFree":4000,"numErrors":0},
                    {"idx":1,"name":"disk1","status":"DISK_OK","fsSize":6000,"fsUsed":4000,"fsFree":2000,"numErrors":4}
                  ],
                  "caches":[
                    {"idx":1,"name":"pool","status":"DISK_OK","fsSize":1000,"fsUsed":1000,"fsFree":0,"numErrors":0}
                  ]
                }}}
                """)
        ])
        let dashboard = try await client.dashboard(for: profile)
        XCTAssertEqual(dashboard.name, "Tower")
        let reading = try await client.storageDetail(for: profile)
        XCTAssertEqual(reading.capacity?.totalBytes, 10_000_000)
        XCTAssertEqual(reading.capacity?.usedBytes, 4_000_000)
        XCTAssertEqual(reading.capacity?.freeBytes, 6_000_000)
        XCTAssertEqual(reading.dataDrives?.map(\.id), [1, 2])
        XCTAssertEqual(reading.dataDrives?.last?.capacity?.usedBytes, 0)
        XCTAssertEqual(reading.dataDrives?.first?.ioErrors, 4)
        XCTAssertEqual(reading.poolDevices?.first?.id, 1)
        XCTAssertEqual(reading.poolDevices?.first?.capacity?.freeBytes, 0)
        XCTAssertEqual(reading.poolDevices?.first?.ioErrors, 0)
        XCTAssertFalse(reading.isPartial)
        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.url == profile.graphQLEndpoint && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        struct Operation: Decodable { let query: String }
        let queries = try requests.map { try JSONDecoder().decode(Operation.self, from: XCTUnwrap($0.httpBody)).query }
        XCTAssertTrue(queries[0].contains("query FunraidDashboard"))
        XCTAssertFalse(queries[0].contains("kilobytes"))
        XCTAssertEqual(queries[1].split(whereSeparator: \.isWhitespace).joined(separator: " "),
                       "query FunraidStorageDetail { array { capacity { kilobytes { total used free } } disks { idx name status fsSize fsUsed fsFree numErrors } caches { idx name status fsSize fsUsed fsFree numErrors } } }")
    }

    func testFieldErrorOnlySuppressesItsMeasurementAndAggregate() async throws {
        let client = client(with: [.init(200, """
            {"data":{"array":{
              "capacity":{"kilobytes":{"total":"500","used":"200","free":"300"}},
              "disks":[{"idx":2,"fsSize":300,"fsUsed":101,"fsFree":199,"status":"DISK_OK","numErrors":0},
                       {"idx":1,"name":"One","fsSize":200,"fsUsed":99,"fsFree":101,"numErrors":-1}],
              "caches":[]
            }},"errors":[{"path":["array","disks",0,"fsFree"]}]}
            """)])
        let reading = try await client.storageDetail(for: profile)
        XCTAssertEqual(reading.capacity?.totalBytes, 500_000)
        XCTAssertEqual(reading.capacity?.usedBytes, 200_000)
        XCTAssertNil(reading.capacity?.freeBytes)
        XCTAssertEqual(reading.dataDrives?.map(\.id), [1, 2])
        XCTAssertEqual(reading.dataDrives?.last?.name, "Data slot 2")
        XCTAssertNil(reading.dataDrives?.last?.capacity?.freeBytes)
        XCTAssertEqual(reading.dataDrives?.first?.capacity?.freeBytes, 101_000)
        XCTAssertNil(reading.dataDrives?.first?.ioErrors)
        XCTAssertEqual(reading.poolDevices, [])
        XCTAssertTrue(reading.isPartial)
    }

    func testIncompleteDriveRowsSuppressAggregateAndKeepUsableRows() async throws {
        let client = client(with: [
            .init(200, """
                {"data":{"array":{
                  "capacity":{"kilobytes":{"total":"500","used":"200","free":"300"}},
                  "disks":[{"idx":1,"fsSize":0,"fsUsed":99,"fsFree":101}],
                  "caches":"malformed"
                }}}
                """),
            .init(200, """
                {"data":{"array":{
                  "capacity":{"kilobytes":{"total":"500","used":"200","free":"300"}},
                  "disks":[{"idx":1,"name":"Keep","fsSize":500,"fsUsed":200,"fsFree":300},
                           {"idx":1,"name":"Duplicate","fsSize":500},null,{}],
                  "caches":[]
                }}}
                """)
        ])
        let badTotal = try await client.storageDetail(for: profile)
        XCTAssertNil(badTotal.capacity)
        XCTAssertNil(badTotal.dataDrives?.first?.capacity)
        XCTAssertNil(badTotal.poolDevices)
        let skippedRows = try await client.storageDetail(for: profile)
        XCTAssertTrue(skippedRows.isPartial)
        XCTAssertNil(skippedRows.capacity)
        XCTAssertEqual(skippedRows.dataDrives?.map(\.name), ["Keep"])
        XCTAssertEqual(skippedRows.poolDevices, [])

        XCTAssertNil(StorageCapacity(totalKB: Int64.max, usedKB: 0, freeKB: 0))
        XCTAssertNil(StorageCapacity(totalKB: -1, usedKB: nil, freeKB: nil))
        let bounded = StorageCapacity(totalKB: 10, usedKB: 11, freeKB: -1)
        XCTAssertEqual(bounded?.totalBytes, 10_000)
        XCTAssertNil(bounded?.usedBytes)
        XCTAssertNil(bounded?.freeBytes)
    }

    func testUnavailableAndAuthorization() async {
        let client = client(with: [
            .init(200, #"{"data":{"array":{"disks":[],"caches":[]}},"errors":[{"path":["array"]}]}"#),
            .init(200, #"{"data":{"array":{"disks":null,"caches":null}}}"#),
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["array"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        for _ in 0..<2 { await expectError(StorageDetailError.unavailable, from: client) }
        for _ in 0..<3 { await expectError(StorageDetailError.permissionRequired, from: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, from: client) }
    }

    func testStaleReadingAndProfileReplacement() async throws {
        let old = StorageDetailReading(capacity: nil, dataDrives: [], poolDevices: [], isPartial: true, fetchedAt: .distantPast)
        let new = StorageDetailReading(capacity: nil, dataDrives: [], poolDevices: nil, isPartial: true, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState(storageDetailReader: { try await held.read($0) })
        state.setProfile(profile, reading: nil)
        await state.storageDetail.refresh(for: state.profile)
        await state.storageDetail.refresh(for: state.profile)
        XCTAssertEqual(state.storageDetail.reading, old)
        XCTAssertEqual(state.storageDetail.error as? UnraidError, .timedOut)
        let oldLoad = Task { await state.storageDetail.refresh(for: state.profile) }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.storageDetail.reading)
        XCTAssertNil(state.storageDetail.error)
        await state.storageDetail.refresh(for: state.profile)
        await held.release()
        await oldLoad.value
        XCTAssertEqual(state.storageDetail.reading, new)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.storageDetail(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
