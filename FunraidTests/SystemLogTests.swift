import Foundation
import XCTest
@testable import Funraid

@MainActor
final class SystemLogTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")
    private let validInventory = FixtureProtocol.Reply(200, #"{"data":{"logFiles":[{"name":"syslog","size":8388608}]}}"#)

    func testReadsOnlyCurrentSyslogWithSavedEndpointAndKey() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"logFiles":[{"name":"syslog.1","size":"unused"},{"name":"syslog","size":8388608}]}}"#),
            try page("Earlier marker\n\nCódigo [literal](https://example.com)\nNow\n")
        ])
        let reading = try await client.fetchSystemLog(for: profile)
        XCTAssertEqual(reading.content, .lines(["Earlier marker", "", "Código [literal](https://example.com)", "Now"], shortened: false))
        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.httpMethod == "POST" && $0.url == profile.graphQLEndpoint
                && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        let queries = try requests.map {
            try JSONDecoder().decode([String: String].self, from: XCTUnwrap($0.httpBody))["query"]
        }
        XCTAssertEqual(queries, [
            "query FunraidSystemLogInventory { logFiles { name size } }",
            "query FunraidSystemLog { logFile(path: \"syslog\", lines: 25) { content } }",
        ])
    }

    func testStopsAfterInventoryWhenSyslogIsUnreportedOrTooLarge() async throws {
        for json in [
            #"{"data":{"logFiles":[]}}"#,
            #"{"data":{"logFiles":[{"name":"SYSLOG","size":0},{"name":"syslog.1","size":0}]}}"#,
        ] {
            let client = client(with: [.init(200, json)])
            let reading = try await client.fetchSystemLog(for: profile)
            XCTAssertEqual(reading.content, .unreported)
            XCTAssertEqual(FixtureProtocol.requests.count, 1)
        }
        let client = client(with: [
            .init(200, #"{"data":{"logFiles":[{"name":"syslog","size":8388609}]}}"#)
        ])
        await expectError(SystemLogReadError.oversized, client: client)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
    }

    func testRejectsInvalidOrAmbiguousInventoryWithoutReadingFile() async {
        let cases = [
            #"{"data":null}"#,
            #"{"data":{"logFiles":[{"name":"syslog","size":0},{"name":"syslog","size":0}]}}"#,
            #"{"data":{"logFiles":[{"name":"syslog","size":"42"}]}}"#,
            #"{"data":{"logFiles":[{"name":"syslog","size":-1}]}}"#,
            #"{"data":{"logFiles":[{"name":" "}]}}"#,
            #"{"data":{"logFiles":[null,{"name":"syslog","size":0}]}}"#,
            #"{"data":{"logFiles":[{"name":"syslog","size":0}]},"errors":[{"path":["logFiles",0,"name"]}]}"#,
            #"{"data":{"logFiles":[]},"errors":[{"path":["logFiles"]}]}"#,
        ]
        for json in cases {
            let client = client(with: [.init(200, json)])
            await expectError(SystemLogReadError.unavailable, client: client)
            XCTAssertEqual(FixtureProtocol.requests.count, 1)
        }
    }

    func testKeepsLatest25LinesClipsUTF8AndReplacesControlCharacters() async throws {
        let long = String(repeating: "s", count: 1023)
        let entries = (1...25).map { "Line \($0)" } + [long + "é", "tab\tEsc\u{1B}"]
        let client = client(with: [validInventory, try page(entries.joined(separator: "\n") + "\n")])
        let reading = try await client.fetchSystemLog(for: profile)
        XCTAssertEqual(reading.content, .lines(Array(entries.dropFirst(2).dropLast(2)) + [long + "�", "tab\tEsc�"], shortened: true))
    }

    func testEmptyStringSucceedsAndUnusableOrOversizedPageFails() async throws {
        let empty = client(with: [validInventory, try page("")])
        let reading = try await empty.fetchSystemLog(for: profile)
        XCTAssertEqual(reading.content, .lines([], shortened: false))

        for reply in [
            .init(200, #"{"data":{"logFile":null}}"#),
            .init(200, #"{"data":{"logFile":{"content":0}}}"#),
            .init(200, #"{"data":{"logFile":{"content":"affected"}},"errors":[{"path":["logFile","content"]}]}"#),
            try page(String(repeating: "a", count: 256 * 1024)),
        ] {
            let client = client(with: [validInventory, reply])
            await expectError(SystemLogReadError.unavailable, client: client)
            XCTAssertEqual(FixtureProtocol.requests.count, 2)
        }
    }

    func testChecksAuthorizationIndependentlyOnBothRequests() async throws {
        let inventoryFailure = client(with: [.init(403, "")])
        await expectError(SystemLogReadError.permissionRequired, client: inventoryFailure)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)

        let cases: [(FixtureProtocol.Reply, any Error)] = [
            (.init(400, #"{"errors":[{"path":["logFile","content"],"extensions":{"code":"FORBIDDEN"}}]}"#), SystemLogReadError.permissionRequired),
            (.init(200, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}},{"extensions":{"code":"UNAUTHENTICATED"}}]}"#), UnraidError.rejectedKey),
            (.init(401, ""), UnraidError.rejectedKey),
        ]
        for (reply, expected) in cases {
            let client = client(with: [validInventory, reply])
            do {
                _ = try await client.fetchSystemLog(for: profile)
                XCTFail("Expected \(expected)")
            } catch {
                XCTAssertEqual(error as? SystemLogReadError, expected as? SystemLogReadError)
                XCTAssertEqual(error as? UnraidError, expected as? UnraidError)
            }
            XCTAssertEqual(FixtureProtocol.requests.count, 2)
        }

        let ok = client(with: [validInventory, .init(200, """
            {"data":{"logFile":{"content":"Small page"}},
             "errors":[{"path":["unrelated"],"extensions":{"code":"UNAUTHORIZED"}}]}
            """)])
        let reading = try await ok.fetchSystemLog(for: profile)
        XCTAssertEqual(reading.content, .lines(["Small page"], shortened: false))
    }

    func testStaleReadRemainsWithOriginalTimestampUntilProfileResets() async throws {
        let client = client(with: [validInventory, try page("Last message"), .init(403, "")])
        let state = FunraidState(systemLogReader: { try await client.fetchSystemLog(for: $0) })
        state.setProfile(profile, reading: nil)
        await state.systemLog.refresh(for: state.profile)
        let successfulTime = try XCTUnwrap(state.systemLog.reading?.fetchedAt)
        await state.systemLog.refresh(for: state.profile)
        XCTAssertEqual(state.systemLog.reading?.content, .lines(["Last message"], shortened: false))
        XCTAssertEqual(state.systemLog.reading?.fetchedAt, successfulTime)
        XCTAssertEqual(state.systemLog.error as? SystemLogReadError, .permissionRequired)
        state.setProfile(nil, reading: nil)
        XCTAssertNil(state.systemLog.reading)
        XCTAssertNil(state.systemLog.error)
        XCTAssertFalse(state.systemLog.isLoading)
    }

    private func page(_ content: String) throws -> FixtureProtocol.Reply {
        let data = try JSONEncoder().encode(["data": ["logFile": ["content": content]]])
        return .init(200, String(decoding: data, as: UTF8.self))
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError(
        _ expected: SystemLogReadError, client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.fetchSystemLog(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? SystemLogReadError, expected, file: file, line: line)
        }
    }
}
