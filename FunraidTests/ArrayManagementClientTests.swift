import Foundation
import Synchronization
import XCTest
@testable import Funraid

@MainActor
final class ArrayManagementClientTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://array.example", apiKey: "fixture-key")

    func testSixNamedMutationsEachSubmitExactlyOneRequest() async throws {
        let expected = [
            "mutation FunraidArrayStart { array { setState(input: {desiredState: START}) { state } } }",
            "mutation FunraidArrayStop { array { setState(input: {desiredState: STOP}) { state } } }",
            "mutation FunraidParityStart { parityCheck { start(correct: false) } }",
            "mutation FunraidParityPause { parityCheck { pause } }",
            "mutation FunraidParityResume { parityCheck { resume } }",
            "mutation FunraidParityCancel { parityCheck { cancel } }",
        ]
        let arrayResponse = #"{"data":{"array":{"setState":{"state":"STARTED"}}}}"#
        let replies = [arrayResponse, arrayResponse] + ["start", "pause", "resume", "cancel"].map {
            "{\"data\":{\"parityCheck\":{\"\($0)\":[]}}}"
        }
        let client = client(with: replies.map { .init(code: 200, body: Data($0.utf8)) })
        for action in ArrayManagementAction.allCases {
            let result = await client.performArrayAction(action, for: profile)
            XCTAssertEqual(result, .acknowledged, action.rawValue)
        }
        let requests = ArrayTransportFixture.requests
        XCTAssertEqual(requests.map(\.query), expected)
        for (index, request) in requests.enumerated() {
            XCTAssertEqual(request.url, profile.graphQLEndpoint)
            XCTAssertEqual(request.method, "POST")
            XCTAssertEqual(request.key, "fixture-key")
            let cap = index < 2 ? 30.0 : 10.0
            XCTAssertGreaterThan(request.timeout, cap - 1)
            XCTAssertLessThanOrEqual(request.timeout, cap)
        }
    }

    func testCorrectingParityStartSendsOneExplicitTrue() async {
        let reply = Data(#"{"data":{"parityCheck":{"start":[]}}}"#.utf8)
        let client = client(with: [.init(code: 200, body: reply)])
        let result = await client.performArrayAction(.startParity, for: profile, correct: true)
        XCTAssertEqual(result, .acknowledged)
        XCTAssertEqual(ArrayTransportFixture.requests.map(\.query), [
            "mutation FunraidParityStart { parityCheck { start(correct: true) } }"
        ])
    }

    func testOnlyExplicitRelevantWriteDenialsRejectWithoutReadback() async {
        let replies: [(Int, String, ArraySubmission)] = [
            (401, "{}", .rejectedKey),
            (403, "{}", .writePermission),
            (200, #"{"errors":[{"path":["array","setState"],"extensions":{"code":"FORBIDDEN"}}]}"#, .writePermission),
            (200, #"{"errors":[{"path":["array","setState","state"],"extensions":{"code":"FORBIDDEN"}}]}"#, .ambiguous),
            (200, #"{"errors":[{"path":["array","setState"],"extensions":{"code":"FORBIDDEN"}},{"path":["array","setState","state"],"extensions":{"code":"INTERNAL_SERVER_ERROR"}}]}"#, .ambiguous),
            (200, #"{"data":{"array":{"setState":5}},"errors":[{"path":["array","setState"],"extensions":{"code":"FORBIDDEN"}}]}"#, .ambiguous),
            (200, #"{"errors":[{"path":["array","someOtherField"],"extensions":{"code":"FORBIDDEN"}}]}"#, .ambiguous),
            (200, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#, .ambiguous),
            (200, #"{"data":{"array":{"setState":{"state":"STARTED"}}},"errors":[{"path":["array","setState"],"extensions":{"code":"FORBIDDEN"}}]}"#, .ambiguous),
            (200, #"{"data":{"array":{"setState":[]}}}"#, .ambiguous),
            (500, #"{}"#, .ambiguous),
        ]
        let client = client(with: replies.map { .init(code: $0.0, body: Data($0.1.utf8)) })
        for (_, payload, expected) in replies {
            let result = await client.performArrayAction(.stopArray, for: profile)
            XCTAssertEqual(result, expected, payload)
        }
        XCTAssertEqual(ArrayTransportFixture.requests.count, replies.count)
    }

    func testTransportCancellationHasDistinctSubmissionResult() async {
        FixtureProtocol.reset([.init(failure: .cancelled)])
        let client = UnraidClient(configuration: FixtureProtocol.configuration())
        let result = await client.performArrayAction(.stopArray, for: profile)
        XCTAssertEqual(result, .transportCancelled)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
    }

    func testScopedDashboardFallbackSharesDeadlineAndCannotAuthorizeActions() async throws {
        let validation = #"{"errors":[{"message":"Cannot query field \"mdResync\" on type \"Vars\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#
        let body = try ArrayManagementFixture.packet()
        let client = client(with: [.init(code: 400, body: Data(validation.utf8)), .init(code: 200, body: body)])
        let reading = try await client.dashboard(for: profile)
        XCTAssertEqual(reading.name, "Fixture Tower")
        XCTAssertNil(reading.array.management)
        let requests = ArrayTransportFixture.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests[0].query.contains("mdResyncCorr"))
        XCTAssertFalse(requests[1].query.contains("mdResyncCorr"))
        XCTAssertLessThan(requests[1].timeout, requests[0].timeout)
    }

    func testDashboardAvoidsFallbackOnKeyACLTransportOrUnrelatedValidation() async {
        let validation = #"{"errors":[{"message":"Cannot query field \"version\" on type \"Vars\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#
        let graphAuth = #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#
        let replies: [(Int, String, UnraidError)] = [
            (401, "{}", .rejectedKey), (403, "{}", .insufficientPermissions), (302, "{}", .redirected),
            (400, validation, .unexpectedResponse), (400, graphAuth, .rejectedKey), (503, "{}", .unexpectedResponse),
        ]
        let client = client(with: replies.map { .init(code: $0.0, body: Data($0.1.utf8)) })
        for (_, _, expected) in replies {
            do {
                _ = try await client.dashboard(for: profile)
                XCTFail("Expected request to fail")
            } catch {
                XCTAssertEqual(error as? UnraidError, expected)
            }
        }
        XCTAssertEqual(ArrayTransportFixture.requests.count, replies.count)
    }

    func testDeadlineCancelsPartialDashboardBody() async throws {
        let probe = ArrayTransportFixture.CancellationProbe()
        let client = client(with: [.init(code: 200, body: Data("{\"data\":".utf8), cancellation: probe)])
        do {
            _ = try await client.dashboard(for: profile, deadline: .init(seconds: 0.2))
            XCTFail("Expected request to expire")
        } catch {
            XCTAssertEqual(error as? UnraidError, .timedOut)
        }
        for _ in 0..<30 where !probe.isStopped {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(ArrayTransportFixture.requests.count, 1)
        XCTAssertTrue(probe.isStopped)
    }

    private func client(with replies: [ArrayTransportFixture.Reply]) -> UnraidClient {
        ArrayTransportFixture.reset(replies)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ArrayTransportFixture.self]
        return UnraidClient(configuration: configuration)
    }
}

private final class ArrayTransportFixture: URLProtocol, @unchecked Sendable {
    final class CancellationProbe: Sendable {
        private let stopped = Mutex(false)

        var isStopped: Bool { stopped.withLock { $0 } }

        func markStopped() { stopped.withLock { $0 = true } }
    }

    struct Reply {
        let code: Int
        let body: Data
        var cancellation: CancellationProbe? = nil
    }

    struct Request {
        let query: String
        let url: URL?
        let method: String?
        let key: String?
        let timeout: TimeInterval
    }

    private struct State {
        var replies: [Reply] = []
        var requests: [Request] = []
    }

    private static let state = Mutex(State())
    private let cancellation = Mutex<CancellationProbe?>(nil)

    static var requests: [Request] { state.withLock { $0.requests } }

    static func reset(_ replies: [Reply]) { state.withLock { $0 = State(replies: replies) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&chunk, maxLength: chunk.count)
                if count <= 0 { break }
                body.append(contentsOf: chunk.prefix(count))
            }
            stream.close()
        }
        let query = (try? JSONDecoder().decode([String: String].self, from: body))?["query"] ?? ""
        let reply = Self.state.withLock { state -> Reply? in
            state.requests.append(Request(query: query, url: request.url, method: request.httpMethod,
                                          key: request.value(forHTTPHeaderField: "x-api-key"), timeout: request.timeoutInterval))
            return state.replies.isEmpty ? nil : state.replies.removeFirst()
        }
        guard let reply, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply.code, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        cancellation.withLock { $0 = reply.cancellation }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        if reply.cancellation == nil {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        let probe = cancellation.withLock { $0 }
        probe?.markStopped()
    }
}
