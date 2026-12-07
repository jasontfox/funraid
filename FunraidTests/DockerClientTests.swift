import Foundation
import Synchronization
import UIKit
import XCTest
@testable import Funraid

@MainActor
final class DockerClientTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testDetailLoadRetainsStaleReadingAndResetsIconsWithProfile() async throws {
        let old = DockerReading(containers: [], isPartial: false, fetchedAt: .distantPast)
        let new = DockerReading(containers: [], isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let fixture = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState(dockerReader: { try await fixture.read($0) })
        state.setProfile(profile, reading: nil)
        await state.refreshDocker()
        await state.refreshDocker()
        XCTAssertEqual(state.dockerReading, old)
        XCTAssertEqual(state.dockerError as? UnraidError, .timedOut)

        let icon = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }.cgImage)
        let iconURL = try XCTUnwrap(URL(string: "https://tower.example/icon.png")) as NSURL
        state.dockerIcons.cache.setObject(icon, forKey: iconURL)

        let oldLoad = Task { await state.refreshDocker() }
        await fixture.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.dockerReading)
        XCTAssertNil(state.dockerError)
        XCTAssertNil(state.dockerIcons.cache.object(forKey: iconURL))
        await state.refreshDocker()
        await fixture.release()
        await oldLoad.value
        XCTAssertEqual(state.dockerReading, new)
        XCTAssertFalse(state.isLoadingDocker)
    }

    func testMapsEveryContainerAndSharesTheSavedProfileWithStorage() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"vars":{"name":"Tower","version":"7.4.0"}}}"#),
            .init(200, """
                {"data":{"docker":{"containers":[
                  {"id":"b","names":["/Paperless"],"state":"EXITED","autoStart":false,"isUpdateAvailable":true},
                  {"id":"a","names":["","/","/Paperless"],"state":"RUNNING","autoStart":true,"isUpdateAvailable":false,
                   "iconUrl":"https://raw.githubusercontent.com/test/icons/paperless.png"},
                  {"id":"q","names":["/Queue"],"state":"PAUSED"},
                  {"id":"u","state":"OTHER","iconUrl":"https://raw.githubusercontent.com.evil.example/icon.png"}
                ]}}}
                """)
        ])

        let storage = try await client.dashboard(for: profile)
        let reading = try await client.dockerContainers(for: profile)
        XCTAssertEqual(storage.name, "Tower")
        XCTAssertEqual(reading.containers.map(\.id), ["a", "b", "q", "u"])
        XCTAssertEqual(reading.containers.map(\.name), ["Paperless", "Paperless", "Queue", "Unnamed container"])
        XCTAssertEqual(reading.containers.map(\.state), [.running, .stopped, .paused, .unknown])
        XCTAssertEqual(reading.containers.map(\.update), [.current, .available, .unknown, .unknown])
        XCTAssertEqual(reading.containers.map { $0.update.rawValue }, ["Up to date", "Needs Update", "Unknown", "Unknown"])
        XCTAssertEqual(reading.containers.map(\.autostart), [.on, .off, .unknown, .unknown])
        XCTAssertNotNil(reading.containers.first?.iconURL)
        XCTAssertNil(reading.containers.last?.iconURL)
        XCTAssertFalse(reading.isPartial)

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.url == profile.graphQLEndpoint && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        XCTAssertTrue(try query(requests[0]).contains("query FunraidDashboard"))
        XCTAssertTrue(try query(requests[1]).contains("query FunraidDockerContainers"))
    }

    func testPartialErrorsApplyBeforeSortingAndKeepOtherRows() async throws {
        let client = client(with: [.init(200, """
            {"data":{"docker":{"containers":[
              {"id":"2","names":["/Zulu"],"state":"RUNNING","autoStart":true,"isUpdateAvailable":true},
              {"id":"1","names":["/Alpha"],"state":"EXITED","isUpdateAvailable":false},
              null
            ]}},"errors":[{"path":["docker","containers",0,"isUpdateAvailable"]},
                           {"path":["docker","containers",2,"id"]}]}
            """)])
        let reading = try await client.dockerContainers(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.containers.map(\.id), ["1", "2"])
        XCTAssertEqual(reading.containers.map(\.update), [.current, .unknown])
        XCTAssertEqual(reading.containers.last?.autostart, .on)
    }

    func testEmptyListIsSuccessfulAndMissingListFails() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"docker":{"containers":[]}}}"#),
            .init(200, #"{"data":{"docker":{"containers":null}}}"#)
        ])
        let reading = try await client.dockerContainers(for: profile)
        XCTAssertTrue(reading.containers.isEmpty)
        XCTAssertFalse(reading.isPartial)
        await expectError(DockerReadError.unavailable, from: client)
    }

    func testDeniedDockerScopeLeavesStorageAccessible() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"docker":null},"errors":[{"path":["docker"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"data":{"vars":{"name":"Tower","version":"7.4.1"}}}"#)
        ])
        await expectError(DockerReadError.permissionRequired, from: client)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
        let storage = try await client.dashboard(for: profile)
        XCTAssertEqual(storage.name, "Tower")
    }

    func testRejectedAuthenticationIsDistinctFromMissingDockerScope() async {
        let client = client(with: [
            .init(401, "{}"),
            .init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
            .init(403, "{}")
        ])
        await expectError(UnraidError.rejectedKey, from: client)
        await expectError(UnraidError.rejectedKey, from: client)
        await expectError(DockerReadError.permissionRequired, from: client)
        XCTAssertEqual(FixtureProtocol.requests.count, 3)
    }

    func testOptionalFieldRejectionRetriesOnceOnHTTP200And400() async throws {
        for status in [200, 400] {
            let client = client(with: [
                .init(status, validationErrors(fields: ["iconUrl"])),
                .init(200, #"{"data":{"docker":{"containers":[{"id":"1","isUpdateAvailable":false}]}}}"#)
            ])
            let reading = try await client.dockerContainers(for: profile)
            XCTAssertEqual(reading.containers.first?.update, .current)
            XCTAssertNil(reading.containers.first?.iconURL)
            let queries = try FixtureProtocol.requests.map(query)
            XCTAssertEqual(queries.count, 2)
            XCTAssertTrue(queries[0].contains("iconUrl"))
            XCTAssertFalse(queries[1].contains("iconUrl"))
            XCTAssertTrue(queries.allSatisfy { $0.contains("isUpdateAvailable") && $0.contains("id names state autoStart") })
        }
    }

    func testRemovesBothRejectedFieldsAndNeverRetriesTheFallback() async throws {
        let client = client(with: [
            .init(400, validationErrors(fields: ["iconUrl", "isUpdateAvailable"])),
            .init(400, validationErrors(fields: ["isUpdateAvailable"]))
        ])
        await expectError(DockerReadError.unavailable, from: client)
        let queries = try FixtureProtocol.requests.map(query)
        XCTAssertEqual(queries.count, 2)
        XCTAssertFalse(queries[1].contains("iconUrl"))
        XCTAssertFalse(queries[1].contains("isUpdateAvailable"))
    }

    func testDoesNotRetryUnrelatedOrMixedHTTP400ValidationErrors() async {
        for fields in [["state"], ["iconUrl", "state"]] {
            let client = client(with: [.init(400, validationErrors(fields: fields))])
            await expectError(DockerReadError.unavailable, from: client)
            XCTAssertEqual(FixtureProtocol.requests.count, 1)
        }
    }

    func testDownloadsAndCachesAThumbnailWithoutSendingCredentials() async throws {
        let loader = iconLoader(with: [.init(200, iconPNG())])
        let url = try XCTUnwrap(URL(string: "https://raw.githubusercontent.com/example/icon.png"))

        let image = await loader.image(from: url, serverOrigin: profile.origin)
        let thumbnail = try XCTUnwrap(image)
        XCTAssertEqual(max(thumbnail.width, thumbnail.height), 128)
        XCTAssertEqual(loader.cache.countLimit, 64)
        XCTAssertEqual(loader.cache.totalCostLimit, 4 * 1024 * 1024)

        let cached = await loader.image(from: url, serverOrigin: profile.origin)
        XCTAssertTrue(cached === thumbnail)
        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertNil(requests.first?.value(forHTTPHeaderField: "x-api-key"))
        XCTAssertNil(requests.first?.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(requests.first?.value(forHTTPHeaderField: "Authorization"))

        loader.reset()
        let afterReset = await loader.image(from: url, serverOrigin: profile.origin)
        XCTAssertNil(afterReset)
        XCTAssertEqual(FixtureProtocol.requests.count, 2)
    }

    func testRejectsIconOriginsBeforeSendingAndStripsRedirectHeaders() async throws {
        let loader = iconLoader(with: [])
        let unusableURLs = [
            "http://raw.githubusercontent.com/example/icon.png",
            "https://raw.githubusercontent.com.evil.example/icon.png",
            "https://raw.githubusercontent.com:8443/example/icon.png",
            "https://user:password@i.imgur.com/icon.png",
            "https://tower.example/icon.png"
        ]
        let delegate = DockerIconRedirects(serverOrigin: profile.origin)
        for value in unusableURLs {
            let url = try XCTUnwrap(URL(string: value))
            let loaded = await loader.image(from: url, serverOrigin: profile.origin)
            XCTAssertNil(loaded, value)
            XCTAssertNil(delegate.redirectRequest(URLRequest(url: url)), value)
        }
        XCTAssertTrue(FixtureProtocol.requests.isEmpty)
        for value in ["https://tower.example:8443/icon", "https://i.imgur.com/icon", "https://www.superlogical.com/icon"] {
            let url = try XCTUnwrap(URL(string: value))
            var proposal = URLRequest(url: url)
            proposal.setValue("test-key", forHTTPHeaderField: "x-api-key")
            proposal.setValue("example", forHTTPHeaderField: "Cookie")
            let redirect = try XCTUnwrap(delegate.redirectRequest(proposal))
            XCTAssertEqual(redirect.url, url)
            XCTAssertNil(redirect.value(forHTTPHeaderField: "x-api-key"))
            XCTAssertNil(redirect.value(forHTTPHeaderField: "Cookie"))
        }
        XCTAssertNil(delegate.redirectRequest(URLRequest(url: profile.origin)))
    }

    func testOversizedAndUndecodableIconsCanBeRequestedAgain() async throws {
        let loader = iconLoader(with: [
            .init(200, Data(count: 2 * 1024 * 1024 + 1)),
            .init(200, Data("bad image".utf8)),
            .init(200, iconPNG())
        ])
        let url = try XCTUnwrap(URL(string: "https://i.imgur.com/icon.png"))

        let oversized = await loader.image(from: url, serverOrigin: profile.origin)
        XCTAssertNil(oversized)
        let undecodable = await loader.image(from: url, serverOrigin: profile.origin)
        XCTAssertNil(undecodable)
        let image = await loader.image(from: url, serverOrigin: profile.origin)
        XCTAssertNotNil(image)
        XCTAssertEqual(FixtureProtocol.requests.count, 3)
    }

    func testLimitsDownloadsAndDiscardsResultsAcrossProfiles() async throws {
        let png = iconPNG()
        let loader = iconLoader(with: Array(repeating: .init(200, png), count: 6), hold: true)
        let urls = try (1...5).map { try XCTUnwrap(URL(string: "https://i.imgur.com/icon\($0).png")) }
        let downloads = urls.map { url in
            Task { await loader.image(from: url, serverOrigin: profile.origin) }
        }
        defer { loader.reset() }
        try await waitForIconRequests(4)
        XCTAssertEqual(FixtureProtocol.requests.count, 4)
        XCTAssertTrue(FixtureProtocol.releaseNext())
        try await waitForIconRequests(5)
        XCTAssertEqual(FixtureProtocol.requests.count, 5)
        let requested = Set(FixtureProtocol.requests.prefix(4).compactMap(\.url))
        let pendingURL = try XCTUnwrap(urls.first { !requested.contains($0) })
        loader.reset()

        let cancelled = await downloads[try XCTUnwrap(urls.firstIndex(of: pendingURL))].value
        XCTAssertNil(cancelled)
        for url in urls { XCTAssertNil(loader.cache.object(forKey: url as NSURL)) }
        FixtureProtocol.resumeReplies()
        let replacement = await loader.image(from: pendingURL, serverOrigin: profile.origin)
        XCTAssertNotNil(replacement)
        XCTAssertEqual(FixtureProtocol.requests.count, 6)
    }

    private func iconPNG() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256), format: format).pngData { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 512, height: 256))
        }
    }

    private func iconLoader(with replies: [FixtureProtocol.Reply], hold: Bool = false) -> DockerIconLoader {
        FixtureProtocol.reset(replies, hold: hold)
        return DockerIconLoader(configuration: FixtureProtocol.configuration())
    }

    private func waitForIconRequests(_ count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while FixtureProtocol.requests.count < count, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertGreaterThanOrEqual(FixtureProtocol.requests.count, count)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(_ expected: Failure, from client: UnraidClient) async {
        do {
            _ = try await client.dockerContainers(for: profile)
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? Failure, expected)
        }
    }

    private func validationErrors(fields: [String]) -> String {
        let errors = fields.map { field in
            #"{"message":"Cannot query field \"\#(field)\" on type \"DockerContainer\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}"#
        }
        return #"{"errors":[\#(errors.joined(separator: ","))]}"#
    }

    private func query(_ request: URLRequest) throws -> String {
        let body = try XCTUnwrap(request.httpBody)
        let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        return try XCTUnwrap(packet["query"])
    }
}

final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        let status: Int
        let data: Data
        let headers: [String: String]

        init(_ status: Int, _ json: String) {
            self.init(status, Data(json.utf8), headers: ["Content-Type": "application/json"])
        }

        init(_ status: Int, _ data: Data, headers: [String: String] = [:]) {
            self.status = status
            self.data = data
            self.headers = headers
        }
    }

    private struct State {
        var requests: [URLRequest] = []
        var replies: [Reply] = []
        var hold = false
        var pending: [(FixtureProtocol, Reply)] = []
    }

    private enum Delivery {
        case hold
        case respond(Reply)
        case fail
    }
    private static let state = Mutex(State())

    static var requests: [URLRequest] { state.withLock { $0.requests } }

    static func reset(_ replies: [Reply], hold: Bool = false) {
        state.withLock { $0 = State(replies: replies, hold: hold) }
    }

    static func releaseNext() -> Bool {
        let pending = state.withLock { $0.pending.isEmpty ? nil : $0.pending.removeFirst() }
        guard let (fixture, reply) = pending else { return false }
        fixture.respond(with: reply)
        return true
    }

    static func resumeReplies() {
        state.withLock { $0.hold = false }
    }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Self.self]
        return configuration
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var recorded = request
        if recorded.httpBody == nil, let stream = recorded.httpBodyStream {
            stream.open()
            var body = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&chunk, maxLength: chunk.count)
                if count <= 0 { break }
                body.append(contentsOf: chunk.prefix(count))
            }
            stream.close()
            recorded.httpBody = body
        }
        let delivery = Self.state.withLock { state -> Delivery in
            state.requests.append(recorded)
            guard !state.replies.isEmpty else { return .fail }
            let reply = state.replies.removeFirst()
            if state.hold {
                state.pending.append((self, reply))
                return .hold
            }
            return .respond(reply)
        }
        switch delivery {
        case .hold: break
        case let .respond(reply): respond(with: reply)
        case .fail: client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
        }
    }

    private func respond(with reply: Reply) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil,
                                             headerFields: reply.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        Self.state.withLock { $0.pending.removeAll { $0.0 === self } }
    }
}
