import Foundation
import XCTest
@testable import Funraid

@MainActor
final class PluginsTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testReadUsesSavedKeyAndPreservesUsableFilenames() async throws {
        let client = client(with: [.init(200, #"""
            {"data":{"installedUnraidPlugins":[
                "Plugin10.plg","Plugin2.plg","Plugin2.plg"," Zulu .plg",
                ".plg","  .plg","other.PLG","dir/plugin.plg","dir\\plugin.plg",null,42
            ]}}
            """#)])
        let reading = try await client.installedPlugins(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(Set(reading.rows.map(\.id)), ["Plugin10.plg", "Plugin2.plg", " Zulu .plg"])
        XCTAssertEqual(reading.rows.map(\.name).filter { $0.hasPrefix("Plugin") }, ["Plugin2", "Plugin10"])
        XCTAssertTrue(reading.rows.contains { $0.name == " Zulu " })

        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        struct Operation: Decodable { let query: String }
        let operation = try JSONDecoder().decode(Operation.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(operation.query, "query FunraidInstalledPlugins { installedUnraidPlugins }")
    }

    func testEmptyIsDistinctFromUnavailable() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"installedUnraidPlugins":[]}}"#),
            .init(200, #"{"data":{"installedUnraidPlugins":null}}"#),
            .init(200, #"{"data":{"installedUnraidPlugins":["garbage"]}}"#),
            .init(200, #"{"data":{"installedUnraidPlugins":[]},"errors":[{"path":["installedUnraidPlugins"]}]}"#)
        ])
        let empty = try await client.installedPlugins(for: profile)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertFalse(empty.isPartial)
        for _ in 0..<3 { await expectError(PluginsReadError.unavailable, from: client) }
    }

    func testPermissionAndKeyRejection() async {
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["installedUnraidPlugins"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        for _ in 0..<3 { await expectError(PluginsReadError.permissionRequired, from: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, from: client) }
    }

    func testOverlappingRefreshesShareARequest() async {
        let reading = PluginsReading(rows: [], isPartial: false, fetchedAt: .now)
        let held = HeldPluginRequest(reading: reading)
        let state = FunraidState(pluginsReader: { _ in await held.read() })
        state.setProfile(profile, reading: nil)
        let first = Task { await state.refreshPlugins() }
        await held.waitForFirstRead()
        var second: Task<Void, Never>?
        await withCheckedContinuation { (started: CheckedContinuation<Void, Never>) in
            second = Task {
                started.resume()
                await state.refreshPlugins()
            }
        }
        await held.release()
        await first.value
        await second?.value
        let calls = await held.calls
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(state.pluginsReading, reading)
    }

    func testRefreshFailureAndProfileReplacement() async throws {
        let old = PluginsReading(rows: [], isPartial: false, fetchedAt: .distantPast)
        let fresh = PluginsReading(rows: [], isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: fresh, replacementKey: replacement.apiKey)
        let state = FunraidState(pluginsReader: { try await held.read($0) })
        state.setProfile(profile, reading: nil)
        await state.refreshPlugins()
        await state.refreshPlugins()
        XCTAssertEqual(state.pluginsReading, old)
        XCTAssertEqual(state.pluginsError as? UnraidError, .timedOut)

        let oldLoad = Task { await state.refreshPlugins() }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.pluginsReading)
        XCTAssertNil(state.pluginsError)
        await state.refreshPlugins()
        await held.release()
        await oldLoad.value
        XCTAssertEqual(state.pluginsReading, fresh)
        XCTAssertFalse(state.isLoadingPlugins)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.installedPlugins(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}

private actor HeldPluginRequest {
    let reading: PluginsReading
    private(set) var calls = 0
    private var releaseFirst: CheckedContinuation<Void, Never>?
    private var firstStarted: CheckedContinuation<Void, Never>?

    init(reading: PluginsReading) { self.reading = reading }

    func read() async -> PluginsReading {
        calls += 1
        if calls == 1 {
            await withCheckedContinuation {
                releaseFirst = $0
                firstStarted?.resume()
                firstStarted = nil
            }
        }
        return reading
    }

    func waitForFirstRead() async {
        guard calls == 0 else { return }
        await withCheckedContinuation { firstStarted = $0 }
    }

    func release() {
        releaseFirst?.resume()
        releaseFirst = nil
    }
}
