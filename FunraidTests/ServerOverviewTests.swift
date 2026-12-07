import Foundation
import XCTest
@testable import Funraid

@MainActor
final class ServerOverviewTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testUsesSavedConnectionAndServerClock() async throws {
        let client = client(with: [.init(200, """
            {"data":{"info":{"time":"2026-01-02T06:00:00.750-06:00","os":{"uptime":"2026-01-01T12:00:00Z"}},
                     "metrics":{"cpu":{"percentTotal":7.5},"memory":{"total":34359738368,"percentTotal":0}}}}
            """)])
        let reading = try await client.serverOverview(for: profile)
        XCTAssertEqual(try XCTUnwrap(reading.uptimeSeconds), 86400.75, accuracy: 0.001)
        XCTAssertEqual(reading.cpuPercent, 7.5)
        XCTAssertEqual(reading.memoryPercent, 0)
        XCTAssertFalse(reading.hasUnavailableValues)
        XCTAssertFalse(reading.needsPermission)

        XCTAssertEqual(FixtureProtocol.requests.count, 1)
        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        struct Operation: Decodable { let query: String }
        let operation = try JSONDecoder().decode(Operation.self, from: XCTUnwrap(request.httpBody))
        XCTAssertTrue(operation.query.contains("query FunraidServerOverview"))
        XCTAssertTrue(operation.query.contains("info { time os { uptime } }"))
        XCTAssertTrue(operation.query.contains("memory { total percentTotal }"))
    }

    func testMalformedOrOutOfRangeValuesLeaveSiblingReadingsUsable() async throws {
        let client = client(with: [
            .init(200, """
                {"data":{"info":{"time":12,"os":{"uptime":"2026-01-02T12:00:00Z"}},
                         "metrics":{"cpu":{"percentTotal":0},"memory":{"total":2048,"percentTotal":"15"}}}}
                """),
            .init(200, """
                {"data":{"info":{"time":"2026-01-02T12:00:45Z","os":{"uptime":"2026-01-02T12:00:00Z"}},
                         "metrics":{"cpu":{"percentTotal":[23]},"memory":{"total":"2048","percentTotal":12.5}}}}
                """),
            .init(200, """
                {"data":{"info":{"time":"2026-01-02T12:00:00Z","os":{"uptime":"2026-01-02T12:00:01Z"}},
                         "metrics":{"cpu":{"percentTotal":100.1},"memory":{"total":2048,"percentTotal":100}}}}
                """),
            .init(200, """
                {"data":{"info":{"time":"invalid","os":{"uptime":"2026-01-02T12:00:00Z"}},
                         "metrics":{"cpu":{"percentTotal":1},"memory":{"total":0,"percentTotal":0}}}}
                """),
            .init(200, """
                {"data":{"metrics":{"cpu":{"percentTotal":-1},"memory":{"percentTotal":28}}}}
                """)
        ])
        let invalidTimeAndPercent = try await client.serverOverview(for: profile)
        XCTAssertNil(invalidTimeAndPercent.uptimeSeconds)
        XCTAssertEqual(invalidTimeAndPercent.cpuPercent, 0)
        XCTAssertNil(invalidTimeAndPercent.memoryPercent)
        XCTAssertTrue(invalidTimeAndPercent.hasUnavailableValues)

        let uptimeOnly = try await client.serverOverview(for: profile)
        XCTAssertEqual(uptimeOnly.uptimeSeconds, 45)
        XCTAssertNil(uptimeOnly.cpuPercent)
        XCTAssertNil(uptimeOnly.memoryPercent)

        let memoryOnly = try await client.serverOverview(for: profile)
        XCTAssertNil(memoryOnly.uptimeSeconds)
        XCTAssertNil(memoryOnly.cpuPercent)
        XCTAssertEqual(memoryOnly.memoryPercent, 100)

        let cpuOnly = try await client.serverOverview(for: profile)
        XCTAssertNil(cpuOnly.uptimeSeconds)
        XCTAssertEqual(cpuOnly.cpuPercent, 1)
        XCTAssertNil(cpuOnly.memoryPercent)

        await assertError(ServerOverviewError.unavailable, with: client)
    }

    func testGraphQLErrorAffectsOnlyItsFieldAndMissingGroupsCanFail() async throws {
        let client = client(with: [
            .init(200, """
                {"data":{"metrics":{"cpu":{"percentTotal":1},"memory":{"total":2048,"percentTotal":31}}},
                 "errors":[{"path":["metrics","cpu","percentTotal"]}]}
                """),
            .init(200, """
                {"data":{"info":{"time":"2026-01-02T12:00:00Z","os":{"uptime":"2026-01-02T12:00:00Z"}},
                         "metrics":null}}
                """),
            .init(200, #"{"data":{"info":null,"metrics":null}}"#)
        ])
        let reading = try await client.serverOverview(for: profile)
        XCTAssertNil(reading.cpuPercent)
        XCTAssertEqual(reading.memoryPercent, 31)
        XCTAssertTrue(reading.hasUnavailableValues)
        XCTAssertFalse(reading.needsPermission)

        let idle = try await client.serverOverview(for: profile)
        XCTAssertEqual(idle.uptimeSeconds, 0)
        XCTAssertNil(idle.cpuPercent)
        XCTAssertNil(idle.memoryPercent)
        await assertError(ServerOverviewError.unavailable, with: client)
    }

    func testPermissionAndRejectedKeyResponses() async throws {
        let client = client(with: [
            .init(403, ""),
            .init(200, """
                {"data":null,"errors":[{"path":["info"],"extensions":{"code":"FORBIDDEN"}}]}
                """),
            .init(200, """
                {"data":{"metrics":{"cpu":{"percentTotal":1},"memory":{"total":2048,"percentTotal":31}}},
                 "errors":[{"path":["metrics","cpu"],"extensions":{"code":"UNAUTHORIZED"}}]}
                """),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        await assertError(ServerOverviewError.permissionRequired, with: client)
        await assertError(ServerOverviewError.permissionRequired, with: client)
        let partial = try await client.serverOverview(for: profile)
        XCTAssertNil(partial.cpuPercent)
        XCTAssertEqual(partial.memoryPercent, 31)
        XCTAssertTrue(partial.needsPermission)
        await assertError(ServerOverviewError.permissionRequired, with: client)
        await assertError(UnraidError.rejectedKey, with: client)
        await assertError(UnraidError.rejectedKey, with: client)
    }

    func testFailedRefreshKeepsSnapshotAndLateReplyCannotReplaceNewProfile() async throws {
        let old = ServerOverviewReading(
            uptimeSeconds: 120, cpuPercent: 1, memoryPercent: 20, needsPermission: false,
            fetchedAt: Date(timeIntervalSince1970: 100)
        )
        let new = ServerOverviewReading(
            uptimeSeconds: 240, cpuPercent: 2, memoryPercent: 40, needsPermission: false,
            fetchedAt: Date(timeIntervalSince1970: 200)
        )
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let fixture = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState { try await fixture.read($0) }
        state.setProfile(profile, reading: nil)
        await state.refreshServerOverview()
        XCTAssertEqual(state.overviewReading, old)
        await state.refreshServerOverview()
        XCTAssertEqual(state.overviewReading, old)
        XCTAssertEqual(state.overviewError as? UnraidError, .timedOut)

        let refresh = Task { await state.refreshServerOverview() }
        await fixture.waitForHeldRefresh()
        XCTAssertTrue(state.isLoadingOverview)
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.overviewReading)
        XCTAssertNil(state.overviewError)
        XCTAssertFalse(state.isLoadingOverview)

        await state.refreshServerOverview()
        XCTAssertEqual(state.overviewReading, new)
        await fixture.release()
        await refresh.value
        XCTAssertEqual(state.overviewReading, new)
        XCTAssertNil(state.overviewError)
        XCTAssertFalse(state.isLoadingOverview)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func assertError<Failure: Error & Equatable>(
        _ expected: Failure, with client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.serverOverview(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}

private actor HeldRefresh {
    let original: ServerOverviewReading
    let replacement: ServerOverviewReading
    let replacementKey: String
    private var originalRequests = 0
    private var response: CheckedContinuation<ServerOverviewReading, Never>?
    private var waiter: CheckedContinuation<Void, Never>?

    init(original: ServerOverviewReading, replacement: ServerOverviewReading, replacementKey: String) {
        self.original = original
        self.replacement = replacement
        self.replacementKey = replacementKey
    }

    func read(_ profile: ServerProfile) async throws -> ServerOverviewReading {
        if profile.apiKey == replacementKey { return replacement }
        originalRequests += 1
        switch originalRequests {
        case 1: return original
        case 2: throw UnraidError.timedOut
        default:
            // Intentionally return a result even if the state cancels this task.
            return await withCheckedContinuation { continuation in
                response = continuation
                waiter?.resume()
                waiter = nil
            }
        }
    }

    func waitForHeldRefresh() async {
        guard response == nil else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func release() {
        response?.resume(returning: original)
        response = nil
    }
}
