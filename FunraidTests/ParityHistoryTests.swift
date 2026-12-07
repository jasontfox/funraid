import Foundation
import XCTest
@testable import Funraid

@MainActor
final class ParityHistoryTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testReadsNewestTwentyDatedChecksWithSavedConnection() async throws {
        let rows = (1...24).map { day in
            ["date": String(format: "2026-01-%02dT12:00:00Z", day),
             "status": "COMPLETED", "duration": day, "errors": 0] as [String: Any]
        } + [["date": "invalid", "status": "FAILED"]]
        let packet = try JSONSerialization.data(withJSONObject: ["data": ["parityHistory": rows]])
        let client = client(with: [
            .init(200, #"{"data":{"vars":{"name":"Tower","version":"7.4.0"}}}"#),
            .init(200, packet)
        ])
        _ = try await client.dashboard(for: profile)
        let reading = try await client.parityHistory(for: profile)
        XCTAssertEqual(reading.rows.count, 20)
        XCTAssertEqual(reading.datedCount, 24)
        XCTAssertEqual(reading.rows.map(\.durationSeconds), (5...24).reversed().map { Optional($0) })
        XCTAssertTrue(reading.isPartial)
        XCTAssertTrue(reading.hasReportedRecords)
        XCTAssertTrue(reading.rows.allSatisfy { $0.reportedErrors == 0 && $0.status == .completed })
        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.url == profile.graphQLEndpoint && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        struct Operation: Decodable { let query: String }
        let queries = try requests.map { try JSONDecoder().decode(Operation.self, from: XCTUnwrap($0.httpBody)).query }
        XCTAssertFalse(queries[0].contains("parityHistory"))
        XCTAssertEqual(queries[1], "query FunraidParityHistory { parityHistory { date status duration errors } }")
    }

    func testEqualInstantsAndFieldErrorsUseOriginalOrder() async throws {
        let client = client(with: [.init(200, """
            {"data":{"parityHistory":[
                {"date":"2026-01-01T12:00:00.250Z","status":"CANCELLED","duration":0,"errors":0},
                {"date":"2026-01-02T12:00:00Z","status":"FAILED","duration":17,"errors":3},
                {"date":"2026-01-01T07:00:00.250-05:00","status":"FUTURE","duration":-1,"errors":"bad"},
                {"date":"2026-01-01T12:00:00.250Z","status":"CANCELLED","duration":0,"errors":0}
            ]},"errors":[{"path":["parityHistory",1,"errors"]}]}
            """)])
        let reading = try await client.parityHistory(for: profile)
        XCTAssertEqual(reading.rows.map(\.status), [.failed, .cancelled, .unknown, .cancelled])
        XCTAssertEqual(reading.rows.map(\.reportedErrors), [nil, 0, nil, 0])
        XCTAssertEqual(reading.rows.map(\.durationSeconds), [17, 0, nil, 0])
        let ties = Array(reading.rows.dropFirst())
        XCTAssertEqual(Set(ties.map(\.date)).count, 1)
        XCTAssertEqual(ties.map(\.id.occurrence), [0, 1, 2])
        XCTAssertEqual(Set(ties.map(\.id)).count, 3)
        XCTAssertTrue(reading.isPartial)
    }

    func testNoRecordsNoDatesAndLoadFailureDiffer() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"parityHistory":[]}}"#),
            .init(200, #"{"data":{"parityHistory":[{"date":"unknown"},null]}}"#),
            .init(200, #"{"data":{"parityHistory":[]},"errors":[{"path":["parityHistory",0,"date"]}]}"#),
            .init(200, #"{"data":{"parityHistory":null}}"#)
        ])
        let empty = try await client.parityHistory(for: profile)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertFalse(empty.hasReportedRecords)
        let undated = try await client.parityHistory(for: profile)
        XCTAssertTrue(undated.rows.isEmpty)
        XCTAssertEqual(undated.datedCount, 0)
        XCTAssertTrue(undated.hasReportedRecords)
        XCTAssertFalse(undated.isPartial)
        for _ in 0..<2 { await expectError(ParityHistoryError.unavailable, from: client) }
    }

    func testPermissionAndAuthenticationPriority() async {
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["parityHistory"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"path":["parityHistory"],"extensions":{"code":"FORBIDDEN"}},{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        for _ in 0..<3 { await expectError(ParityHistoryError.permissionRequired, from: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, from: client) }
    }

    func testStaleAndLateResponseAfterProfileReplacement() async throws {
        let before = ParityHistoryReading(rows: [], datedCount: 0, hasReportedRecords: false, isPartial: false, fetchedAt: .distantPast)
        let after = ParityHistoryReading(rows: [], datedCount: 0, hasReportedRecords: false, isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: before, replacement: after, replacementKey: replacement.apiKey)
        let state = FunraidState(parityHistoryReader: { try await held.read($0) })
        state.setProfile(profile, reading: nil)
        await state.parityHistory.refresh(for: state.profile)
        await state.parityHistory.refresh(for: state.profile)
        XCTAssertEqual(state.parityHistory.reading, before)
        XCTAssertEqual(state.parityHistory.error as? UnraidError, .timedOut)
        let first = Task { await state.parityHistory.refresh(for: state.profile) }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.parityHistory.reading)
        XCTAssertNil(state.parityHistory.error)
        await state.parityHistory.refresh(for: state.profile)
        await held.release()
        await first.value
        XCTAssertEqual(state.parityHistory.reading, after)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.parityHistory(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
