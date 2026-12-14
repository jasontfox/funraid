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
                    "overview":{"unread":{"total":7},"archive":{"total":1}},
                    "archive":[{"id":"archived","subject":"Archived","description":"","importance":"INFO","timestamp":"2026-01-01T12:00:00Z"}],
                    "unread":[
                        {"id":"a","subject":"Old","title":"Event","description":"[example](https://example.test)","importance":"INFO","timestamp":"2026-01-01T12:00:00Z"},
                        {"id":"b","subject":"New","title":"Fallback","description":"Fallback","importance":"WARNING","timestamp":"2026-01-04T12:00:00.250Z"},
                        {"id":"c","title":42,"description":"Alert body","importance":"ALERT","timestamp":"2026-01-02T12:00:00Z"},
                        {"id":"d","subject":"Unknown time","description":"Message","importance":"FUTURE","timestamp":"invalid"},
                        {"id":"a","subject":"Duplicate"},{"id":" "},null
                    ]
                }},"errors":[{"path":["notifications","unread",1,"subject"]}]}
                """)
        ])
        _ = try await client.dashboard(for: profile)
        let reading = try await client.notifications(for: profile)
        let unread = try XCTUnwrap(reading.unread)
        XCTAssertEqual(reading.unread?.total, 7)
        XCTAssertEqual(reading.unread?.isPartial, true)
        XCTAssertEqual(unread.rows.map(\.id), ["b", "c", "a", "d"])
        XCTAssertEqual(unread.rows.map(\.heading), ["Fallback", "Notification", "Old", "Unknown time"])
        XCTAssertEqual(unread.rows.map(\.severity), [.warning, .alert, .notice, .unknown])
        XCTAssertNil(unread.rows.first?.body)
        XCTAssertEqual(unread.rows[2].body, "[example](https://example.test)")
        XCTAssertNil(unread.rows.last?.date)
        XCTAssertEqual(reading.archive?.rows.map(\.id), ["archived"])
        XCTAssertEqual(reading.archive?.total, 1)
        XCTAssertEqual(reading.archive?.isPartial, false)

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
        XCTAssertTrue(queries[1].contains("unread: list(filter: { type: UNREAD, offset: 0, limit: 20 })"))
        XCTAssertTrue(queries[1].contains("archive: list(filter: { type: ARCHIVE, offset: 0, limit: 20 })"))
        XCTAssertFalse(queries[1].contains("link"))
        XCTAssertFalse(queries[1].contains("mutation"))
    }

    func testSortsAndCapsUnexpectedExtraRows() async throws {
        let rows = (1...24).map { day in
            ["id": String(day), "subject": "Notice", "description": "",
             "importance": "INFO", "timestamp": String(format: "2026-01-%02dT12:00:00Z", day)]
        }
        let packet = try JSONSerialization.data(withJSONObject: [
            "data": ["notifications": ["overview": ["unread": ["total": 18]], "unread": rows]]
        ])
        let reading = try await client(with: [.init(200, packet)]).notifications(for: profile)
        let unread = try XCTUnwrap(reading.unread)
        XCTAssertEqual(unread.rows.count, 20)
        XCTAssertEqual(unread.rows.map(\.id), (5...24).reversed().map { String($0) })
        XCTAssertNil(reading.unread?.total)
        XCTAssertEqual(reading.unread?.isPartial, false)
    }

    func testEmptyAndInconsistentCountAndFailures() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":0}},"unread":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":5}},"unread":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":-1}},"unread":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"overview":{"unread":{"total":"2"}},"unread":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"unread":null}}}"#),
            .init(200, #"{"data":{"notifications":{"unread":[{}]}}}"#),
            .init(200, #"{"data":{"notifications":{"unread":[]}},"errors":[{"path":["notifications","unread"]}]}"#)
        ])
        let empty = try await client.notifications(for: profile)
        XCTAssertEqual(empty.unread?.rows, [])
        XCTAssertEqual(empty.unread?.total, 0)
        for _ in 0..<3 {
            let inconsistent = try await client.notifications(for: profile)
            XCTAssertNil(inconsistent.unread?.total)
            XCTAssertEqual(inconsistent.unread?.rows, [])
        }
        for _ in 0..<3 { await expectError(NotificationsReadError.unavailable, from: client) }
    }

    func testAuthorizationPriority() async {
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["notifications"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"path":["notifications","unread"],"extensions":{"code":"FORBIDDEN"}},{"extensions":{"code":"UNAUTHENTICATED"}}]}"#)
        ])
        for _ in 0..<3 { await expectError(NotificationsReadError.permissionRequired, from: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, from: client) }
    }

    func testKeepsReadablePageWhenSiblingIsUnavailable() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"notifications":{"unread":{}, "archive":[],"overview":{"unread":{"total":4},"archive":{"total":0}}}}}"#),
            .init(200, #"{"data":{"notifications":{"unread":[]}}}"#),
            .init(200, #"{"data":{"notifications":{"unread":[],"archive":[]}},"errors":[{"path":["notifications","archive"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"data":{"notifications":{"unread":[],"archive":[]}},"errors":[{"path":["notifications"],"extensions":{"code":"FORBIDDEN"}}]}"#)
        ])
        let malformed = try await client.notifications(for: profile)
        XCTAssertNil(malformed.unread)
        XCTAssertEqual(malformed.archive?.total, 0)
        for _ in 0..<2 {
            let available = try await client.notifications(for: profile)
            XCTAssertEqual(available.unread?.rows, [])
            XCTAssertNil(available.archive)
        }
        await expectError(NotificationsReadError.permissionRequired, from: client)
    }

    func testEachMoveSendsOneMutationWithUnchangedIDVariable() async throws {
        let id = #"server-uuid:notification "quoted""#
        let client = client(with: [
            .init(200, try JSONSerialization.data(withJSONObject: [
                "data": ["archiveNotification": ["id": id, "type": "ARCHIVE"]]
            ])),
            .init(200, try JSONSerialization.data(withJSONObject: [
                "data": ["unreadNotification": ["id": id, "type": "UNREAD"]]
            ]))
        ])
        try await client.moveNotification(.archive, id: id, for: profile)
        try await client.moveNotification(.markUnread, id: id, for: profile)

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        for (request, fields) in zip(requests, [
            (name: "FunraidArchiveNotification", field: "archiveNotification"),
            (name: "FunraidUnreadNotification", field: "unreadNotification")
        ]) {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url, profile.graphQLEndpoint)
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
            let body = try XCTUnwrap(request.httpBody)
            let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let query = try XCTUnwrap(packet["query"] as? String)
            XCTAssertTrue(query.contains("mutation \(fields.name)($id: PrefixedID!)"))
            XCTAssertTrue(query.contains("\(fields.field)(id: $id) { id type }"))
            XCTAssertFalse(query.contains(fields.field == "archiveNotification" ? "unreadNotification" : "archiveNotification"))
            XCTAssertFalse(query.contains(id))
            XCTAssertEqual(packet["variables"] as? [String: String], ["id": id])
        }
    }

    func testWriteErrorsAndMalformedAcknowledgments() async {
        let client = client(with: [
            .init(401, ""),
            .init(403, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}},{"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["archiveNotification"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(400, #"{"errors":[{"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(200, #"{"errors":[{"path":["archiveNotification"],"extensions":{"code":"NOT_FOUND"}}]}"#),
            .init(200, #"{"errors":[{"path":["archiveNotification"],"message":"Could not find notification in unreads: id"}]}"#),
            .init(404, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"NOT_FOUND"}}]}"#),
            .init(200, #"{"data":{"archiveNotification":null}}"#),
            .init(200, #"{"data":{"archiveNotification":{"id":"other","type":"ARCHIVE"}}}"#),
            .init(200, #"{"data":{"archiveNotification":{"id":"id","type":"UNREAD"}}}"#),
            .init(200, #"{"data":{"archiveNotification":{"id":"id","type":"ARCHIVE"}},"errors":[{"path":["archiveNotification","type"]}]}"#)
        ])
        for _ in 0..<2 { await expectMoveError(UnraidError.rejectedKey, from: client) }
        for _ in 0..<3 { await expectMoveError(NotificationActionError.permissionRequired, from: client) }
        for _ in 0..<2 { await expectMoveError(NotificationActionError.staleSource, from: client) }
        for _ in 0..<6 { await expectMoveError(NotificationActionError.unconfirmed, from: client) }
        await expectMoveError(NotificationActionError.unconfirmed, from: client) // Fixture closes without a response.
        XCTAssertEqual(FixtureProtocol.requests.count, 14)
    }

    func testStaleAndLateResponseAfterProfileReplacement() async throws {
        let old = NotificationsReading(unread: .init(rows: [], total: 0, isPartial: false), archive: nil, fetchedAt: .distantPast)
        let fresh = NotificationsReading(unread: nil, archive: .init(rows: [], total: nil, isPartial: false), fetchedAt: .now)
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

    func testOneMoveAtATimeAndSupersedingReadback() async throws {
        let initial = reading(unread: ["first", "second"], archive: [])
        let fresh = reading(unread: ["second"], archive: ["first"])
        let delayedRead = HeldTestOperation<NotificationsReading>()
        let write = HeldTestOperation<Void>()
        let readback = HeldTestOperation<NotificationsReading>()
        let reads = NotificationReadScript(steps: [
            { initial }, { await delayedRead.run() }, { await readback.run() }
        ])
        let expectedProfile = profile
        let state = FunraidState(
            notificationsReader: { _ in try await reads.read() },
            notificationsWriter: { move, id, profile in
                XCTAssertEqual(move, .archive)
                XCTAssertEqual(id, "first")
                XCTAssertEqual(profile.origin, expectedProfile.origin)
                XCTAssertEqual(profile.apiKey, expectedProfile.apiKey)
                await write.run()
            }
        )
        state.setProfile(profile, reading: nil)
        await state.notifications.refresh(for: profile)
        XCTAssertNil(state.moveNotification(.markUnread, id: "first"))
        let action = try XCTUnwrap(state.moveNotification(.archive, id: "first"))
        XCTAssertEqual(state.pendingNotificationAction?.id, "first")
        XCTAssertNil(state.moveNotification(.archive, id: "first"))
        XCTAssertNil(state.moveNotification(.archive, id: "second"))
        XCTAssertEqual(state.notifications.reading, initial)
        await write.waitForStart()

        let ordinary = Task { await state.notifications.refresh(for: profile) }
        await delayedRead.waitForStart()
        await write.finish(())
        await readback.waitForStart()
        XCTAssertNil(state.moveNotification(.archive, id: "second"))
        XCTAssertEqual(state.notifications.reading, initial)
        await readback.finish(fresh)
        await action.value
        XCTAssertNil(state.pendingNotificationAction)
        XCTAssertNil(state.notificationActionError)
        XCTAssertTrue(state.canMoveNotification(.markUnread, id: "first"))
        XCTAssertFalse(state.canMoveNotification(.archive, id: "first"))

        await delayedRead.finish(initial)
        await ordinary.value
        XCTAssertEqual(state.notifications.reading, fresh)
        XCTAssertFalse(state.notifications.isLoading)
    }

    func testDeniedAndRejectedWritesRetainSnapshotWithoutReadback() async throws {
        let initial = reading(unread: ["row"], archive: [])
        for (failure, banner) in [
            (NotificationActionError.permissionRequired as any Error, NotificationActionError.permissionRequired),
            (UnraidError.rejectedKey as any Error, NotificationActionError.rejectedKey)
        ] {
            let reads = NotificationReadScript(steps: [{ initial }])
            let state = FunraidState(
                notificationsReader: { _ in try await reads.read() },
                notificationsWriter: { _, _, _ in throw failure }
            )
            state.setProfile(profile, reading: nil)
            await state.notifications.refresh(for: profile)
            let action = try XCTUnwrap(state.moveNotification(.archive, id: "row"))
            await action.value
            let count = await reads.calls
            XCTAssertEqual(count, 1)
            XCTAssertEqual(state.notifications.reading, initial)
            XCTAssertNil(state.notifications.error)
            XCTAssertEqual(state.notificationActionError, banner)
            XCTAssertNil(state.pendingNotificationAction)
        }
    }

    func testStaleAndUncertainWritesRefreshBothSections() async throws {
        let initial = reading(unread: [], archive: ["row"])
        let moved = reading(unread: ["row"], archive: [])
        for (failure, banner) in [
            (NotificationActionError.staleSource as any Error, NotificationActionError.staleSource),
            (UnraidError.timedOut as any Error, NotificationActionError.unconfirmed)
        ] {
            let reads = NotificationReadScript(steps: [{ initial }, { moved }])
            let state = FunraidState(
                notificationsReader: { _ in try await reads.read() },
                notificationsWriter: { _, _, _ in throw failure }
            )
            state.setProfile(profile, reading: nil)
            await state.notifications.refresh(for: profile)
            let action = try XCTUnwrap(state.moveNotification(.markUnread, id: "row"))
            await action.value
            let count = await reads.calls
            XCTAssertEqual(count, 2)
            XCTAssertEqual(state.notifications.reading, moved)
            XCTAssertEqual(state.notificationActionError, banner)
            XCTAssertNil(state.pendingNotificationAction)
        }
    }

    func testFailedOrInterruptedReadbackDisablesMovesUntilRefresh() async throws {
        let initial = reading(unread: ["row", "other"], archive: [])
        let fresh = reading(unread: ["other"], archive: ["row"])
        for failure in [NotificationsReadError.unavailable as any Error, CancellationError() as any Error] {
            let reads = NotificationReadScript(steps: [{ initial }, { throw failure }, { fresh }])
            let state = FunraidState(notificationsReader: { _ in try await reads.read() }, notificationsWriter: { _, _, _ in })
            state.setProfile(profile, reading: nil)
            await state.notifications.refresh(for: profile)
            let action = try XCTUnwrap(state.moveNotification(.archive, id: "row"))
            await action.value
            XCTAssertEqual(state.notifications.reading, initial)
            XCTAssertNotNil(state.notifications.error)
            XCTAssertNil(state.pendingNotificationAction)
            XCTAssertNil(state.moveNotification(.archive, id: "other"))
            await state.notifications.refresh(for: profile)
            XCTAssertNil(state.notifications.error)
            XCTAssertTrue(state.canMoveNotification(.markUnread, id: "row"))
        }
    }

    func testPartialReadbackDropsTheUnavailableSourcePage() async throws {
        let initial = reading(unread: ["unread"], archive: ["archived"])
        let archiveOnly = reading(unread: nil, archive: ["unread", "archived"])
        let unreadOnly = reading(unread: ["unread"], archive: nil)
        for fresh in [archiveOnly, unreadOnly] {
            let reads = NotificationReadScript(steps: [{ initial }, { fresh }])
            let state = FunraidState(notificationsReader: { _ in try await reads.read() }, notificationsWriter: { _, _, _ in })
            state.setProfile(profile, reading: nil)
            await state.notifications.refresh(for: profile)
            let action = try XCTUnwrap(state.moveNotification(.archive, id: "unread"))
            await action.value
            XCTAssertEqual(state.notifications.reading, fresh)
            XCTAssertNil(state.notifications.error)
            XCTAssertEqual(state.canMoveNotification(.archive, id: "unread"), fresh.unread != nil)
            XCTAssertEqual(state.canMoveNotification(.markUnread, id: "archived"), fresh.archive != nil)
        }
    }

    func testLateWriteCannotRefreshReplacementConnection() async throws {
        let initial = reading(unread: ["row"], archive: [])
        let fresh = reading(unread: [], archive: ["replacement"])
        let lateWrite = HeldTestOperation<Void>()
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let reads = NotificationReadScript(steps: [{ initial }, { fresh }])
        let state = FunraidState(
            notificationsReader: { _ in try await reads.read() },
            notificationsWriter: { _, _, _ in
                await lateWrite.run()
                throw NotificationActionError.unconfirmed
            }
        )
        state.setProfile(profile, reading: nil)
        await state.notifications.refresh(for: profile)
        let action = try XCTUnwrap(state.moveNotification(.archive, id: "row"))
        await lateWrite.waitForStart()
        state.setProfile(replacement, reading: nil)
        XCTAssertTrue(action.isCancelled)
        XCTAssertNil(state.pendingNotificationAction)
        XCTAssertNil(state.notifications.reading)
        await state.notifications.refresh(for: replacement)
        await lateWrite.finish(())
        await action.value
        let count = await reads.calls
        XCTAssertEqual(count, 2)
        XCTAssertEqual(state.notifications.reading, fresh)
        XCTAssertNil(state.notificationActionError)
    }

    private func reading(unread: [String]?, archive: [String]?) -> NotificationsReading {
        func page(_ ids: [String]) -> NotificationPage {
            .init(rows: ids.map { .init(id: $0, heading: $0, body: nil, date: .distantPast, severity: .notice) },
                  total: ids.count, isPartial: false)
        }
        return .init(unread: unread.map(page), archive: archive.map(page), fetchedAt: .now)
    }

    func testMovePreservesTransportCancellation() async {
        let client = client(with: [.init(failure: .cancelled)])
        do {
            try await client.moveNotification(.archive, id: "row", for: profile)
            XCTFail("Expected the transport cancellation to propagate")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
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

    private func expectMoveError<Failure: Error & Equatable>(
        _ expected: Failure, from client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            try await client.moveNotification(.archive, id: "id", for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}

private actor NotificationReadScript {
    private var steps: [@Sendable () async throws -> NotificationsReading]
    private(set) var calls = 0

    init(steps: [@Sendable () async throws -> NotificationsReading]) {
        self.steps = steps
    }

    func read() async throws -> NotificationsReading {
        calls += 1
        guard !steps.isEmpty else { throw UnraidError.unexpectedResponse }
        return try await steps.removeFirst()()
    }
}

actor HeldTestOperation<Value: Sendable> {
    private var operation: CheckedContinuation<Value, Never>?
    private var started: CheckedContinuation<Void, Never>?

    func run() async -> Value {
        await withCheckedContinuation { continuation in
            operation = continuation
            started?.resume()
            started = nil
        }
    }

    func waitForStart() async {
        guard operation == nil else { return }
        await withCheckedContinuation { started = $0 }
    }

    func finish(_ value: Value) {
        operation?.resume(returning: value)
        operation = nil
    }
}
