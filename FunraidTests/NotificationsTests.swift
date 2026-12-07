import Foundation
import XCTest
@testable import Funraid

@MainActor
final class NotificationsTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testIndependentReadAndPartialEntries() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"vars":{"name":"Tower","version":"7.4.0"}}}"#),
            .init(200, """
                {"data":{"notifications":{
                    "overview":{"unread":{"total":7}},
                    "list":[
                        {"id":"a","subject":"Old","title":"Event","description":"[example](https://example.test)","importance":"INFO","timestamp":"2026-01-01T12:00:00Z"},
                        {"id":"b","subject":"New","title":"Fallback","description":"Fallback","importance":"WARNING","timestamp":"2026-01-04T12:00:00.250Z"},
                        {"id":"c","title":42,"description":"Alert body","importance":"ALERT","timestamp":"2026-01-02T12:00:00Z"},
                        {"id":"d","subject":"Unknown time","description":"Message","importance":"FUTURE","timestamp":"invalid"},
                        {"id":"a","subject":"Duplicate"},{"id":" "},null
                    ]
                }},"errors":[{"path":["notifications","list",1,"subject"]}]}
                """)
        ])
        _ = try await client.dashboard(for: profile)
        let reading = try await client.notifications(for: profile)
        XCTAssertEqual(reading.unreadTotal, 7)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.rows.map(\.id), ["b", "c", "a", "d"])
        XCTAssertEqual(reading.rows.map(\.heading), ["Fallback", "Notification", "Old", "Unknown time"])
        XCTAssertEqual(reading.rows.map(\.severity), [.warning, .alert, .notice, .unknown])
        XCTAssertNil(reading.rows.first?.body)
        XCTAssertEqual(reading.rows[2].body, "[example](https://example.test)")
        XCTAssertNil(reading.rows.last?.date)

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.httpMethod == "POST" && $0.url == profile.graphQLEndpoint
                && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        struct Operation: Decodable { let query: String }
        let queries = try requests.map { try JSONDecoder().decode(Operation.self, from: XCTUnwrap($0.httpBody)).query }
        XCTAssertFalse(queries[0].contains("notifications"))
        XCTAssertTrue(queries[1].contains("query FunraidNotifications"))
        XCTAssertTrue(queries[1].contains("list(filter: { type: UNREAD, offset: 0, limit: 20 })"))
        XCTAssertFalse(queries[1].contains("link"))
        XCTAssertFalse(queries[1].contains("mutation"))
    }

    func testSortsAndCapsUnexpectedExtraRows() async throws {
        let rows = (1...24).map { day in
            ["id": String(day), "subject": "Notice", "description": "",
             "importance": "INFO", "timestamp": String(format: "2026-01-%02dT12:00:00Z", day)]
        }
        let packet = try JSONSerialization.data(withJSONObject: [
            "data": ["notifications": ["overview": ["unread": ["total": 18]], "list": rows]]
        ])
        let reading = try await client(with: [.init(200, packet)]).notifications(for: profile)
        XCTAssertEqual(reading.rows.count, 20)
        XCTAssertEqual(reading.rows.map(\.id), (5...24).reversed().map { String($0) })
        XCTAssertNil(reading.unreadTotal)
        XCTAssertFalse(reading.isPartial)
    }

    func testEmptyAndInconsistentCountAndFailures() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":0}},"list":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":5}},"list":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":-1}},"list":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":"2"}},"list":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"list":null}}}"#),
            .init(200, #"{"data":{"notifications":{"list":[{}]}}}"#),
            .init(200, #"{"data":{"notifications":{"list":[]}},"errors":[{"path":["notifications","list"]}]}"#)
        ])
        let empty = try await client.notifications(for: profile)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertEqual(empty.unreadTotal, 0)
        for _ in 0..<3 {
            let inconsistent = try await client.notifications(for: profile)
            XCTAssertNil(inconsistent.unreadTotal)
            XCTAssertTrue(inconsistent.rows.isEmpty)
        }
        for _ in 0..<3 { await expectError(NotificationsReadError.unavailable, from: client) }
    }

    func testAuthorizationPriority() async {
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["notifications"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"path":["notifications","list"],"extensions":{"code":"FORBIDDEN"}},{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        for _ in 0..<3 { await expectError(NotificationsReadError.permissionRequired, from: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, from: client) }
    }

    func testStaleAndLateResponseAfterProfileReplacement() async throws {
        let old = NotificationsReading(rows: [], unreadTotal: 0, isPartial: false, fetchedAt: .distantPast)
        let fresh = NotificationsReading(rows: [], unreadTotal: nil, isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: fresh, replacementKey: replacement.apiKey)
        let state = FunraidState(notificationsReader: { try await held.read($0) })
        state.setProfile(profile, reading: nil)
        await state.notifications.refresh(for: state.profile)
        await state.notifications.refresh(for: state.profile)
        XCTAssertEqual(state.notifications.reading, old)
        XCTAssertEqual(state.notifications.error as? UnraidError, .timedOut)
        let request = Task { await state.notifications.refresh(for: state.profile) }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.notifications.reading)
        XCTAssertNil(state.notifications.error)
        await state.notifications.refresh(for: state.profile)
        await held.release()
        await request.value
        XCTAssertEqual(state.notifications.reading, fresh)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.notifications(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
