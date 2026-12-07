import Foundation
import XCTest
@testable import Funraid

@MainActor
final class SharesTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testRequestAndPartialRowsUseSavedConnection() async throws {
        let client = client(with: [.init(200, """
            {"data":{"shares":[
              {"name":"Zulu","free":20},
              {"name":"Alpha","free":7},
              {"name":"Alpha","free":"bad"},
              {"name":" Archive ","free":1.5},
              {"name":"disk1","free":34},
              {"name":"Too big","free":9223372036854775807},
              {"name":"Unknown","free":0},
              {"name":"Negative","free":-1},
              {"name":"Missing"},
              {"name":" "}, {"name":4}, 18, null
            ]},"errors":[{"path":["shares",0,"free"]}]}
            """)])
        let reading = try await client.shares(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertFalse(reading.needsPermission)
        XCTAssertEqual(reading.rows.count, 9)
        XCTAssertEqual(reading.rows.last?.name, "Zulu")
        XCTAssertNil(reading.rows.last?.freeBytes)
        let alphas = reading.rows.filter { $0.name == "Alpha" }
        XCTAssertEqual(alphas.map(\.id.occurrence), [0, 1])
        XCTAssertEqual(alphas.map(\.freeBytes), [7_000, nil])
        let disk = try XCTUnwrap(reading.rows.first { $0.name == "disk1" })
        XCTAssertEqual(disk.freeBytes, 34_000)
        let archive = try XCTUnwrap(reading.rows.first { $0.name == " Archive " })
        XCTAssertNil(archive.freeBytes)
        for name in ["Too big", "Unknown", "Negative", "Missing"] {
            let row = try XCTUnwrap(reading.rows.first { $0.name == name })
            XCTAssertNil(row.freeBytes)
        }

        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        struct Operation: Decodable { let query: String }
        let operation = try JSONDecoder().decode(Operation.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(operation.query, "query FunraidShares { shares { name free } }")
    }

    func testEmptyAndInvalidListsDiffer() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"shares":[]}}"#),
            .init(200, #"{"data":{"shares":{"name":"Wrong type"}}}"#),
            .init(200, #"{"data":{"shares":null}}"#),
            .init(200, #"{"data":{"shares":[{"name":" "}]} }"#),
            .init(200, #"{"data":{"shares":[]},"errors":[{"path":["shares"]}]}"#)
        ])
        let empty = try await client.shares(for: profile)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertFalse(empty.isPartial)
        for _ in 0..<4 {
            await expectError(SharesReadError.unavailable, from: client)
        }
    }

    func testPermissionDenialsAndRejectedKey() async throws {
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["shares"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, """
                {"data":{"shares":[{"name":"Archive","free":2},{"name":"Hidden"},{"name":"Data","free":5}]},"errors":[
                    {"path":["shares",0,"free"],"extensions":{"code":"FORBIDDEN"}},
                    {"path":["shares",1,"name"],"extensions":{"code":"UNAUTHORIZED"}}
                ]}
                """),
            .init(200, """
                {"data":{"shares":[{"name":null}]},"errors":[
                    {"path":["shares",0,"name"],"extensions":{"code":"FORBIDDEN"}}
                ]}
                """),
            .init(401, ""),
            .init(400, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        await expectError(SharesReadError.permissionRequired, from: client)
        await expectError(SharesReadError.permissionRequired, from: client)
        let partial = try await client.shares(for: profile)
        XCTAssertTrue(partial.needsPermission)
        XCTAssertEqual(partial.rows.map(\.name), ["Archive", "Data"])
        XCTAssertNil(partial.rows.first?.freeBytes)
        XCTAssertEqual(partial.rows.last?.freeBytes, 5_000)
        await expectError(SharesReadError.permissionRequired, from: client)
        await expectError(UnraidError.rejectedKey, from: client)
        await expectError(UnraidError.rejectedKey, from: client)
    }

    func testStaleSnapshotAndLateRefreshAfterProfileReplacement() async throws {
        let old = SharesReading(rows: [], isPartial: false, needsPermission: false, fetchedAt: .distantPast)
        let new = SharesReading(rows: [], isPartial: false, needsPermission: false, fetchedAt: Date())
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let fixture = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState(sharesReader: { try await fixture.read($0) })
        state.setProfile(profile, reading: nil)
        await state.refreshShares()
        XCTAssertEqual(state.sharesReading, old)
        await state.refreshShares()
        XCTAssertEqual(state.sharesReading, old)
        XCTAssertEqual(state.sharesError as? UnraidError, .timedOut)

        let refresh = Task { await state.refreshShares() }
        await fixture.waitForHeldRefresh()
        XCTAssertTrue(state.isLoadingShares)
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.sharesReading)
        XCTAssertNil(state.sharesError)
        await state.refreshShares()
        XCTAssertEqual(state.sharesReading, new)
        await fixture.release()
        await refresh.value
        XCTAssertEqual(state.sharesReading, new)
        XCTAssertNil(state.sharesError)
        XCTAssertFalse(state.isLoadingShares)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.shares(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
