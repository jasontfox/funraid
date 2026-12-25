import Foundation
import SwiftUI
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
                   "iconUrl":"https://raw.githubusercontent.com/test/icons/paperless.png",
                   "webUiUrl":"http://192.0.2.4:8123/path?mode=general","imageId":"sha256:one","isOrphaned":false},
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
        XCTAssertEqual(reading.containers.map(\.primaryName), [nil, "Paperless", "Queue", nil])
        XCTAssertEqual(reading.containers.first?.webUIURL?.absoluteString, "http://192.0.2.4:8123/path?mode=general")
        XCTAssertEqual(reading.containers.first?.imageID, "sha256:one")
        XCTAssertEqual(reading.containers.first?.isOrphaned, false)
        XCTAssertFalse(reading.isPartial)

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.url == profile.graphQLEndpoint && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        XCTAssertTrue(try query(requests[0]).contains("query FunraidDashboard"))
        let dockerQuery = try query(requests[1])
        for field in ["query FunraidDockerContainers", "webUiUrl", "imageId", "isOrphaned"] {
            XCTAssertTrue(dockerQuery.contains(field))
        }
    }

    func testOptionalDockerMetadataDoesNotDiscardRows() async throws {
        let client = client(with: [.init(200, """
            {"data":{"docker":{"containers":[
              {"id":"a","names":["/A"],"state":"RUNNING","webUiUrl":null,"imageId":null,"isOrphaned":null},
              {"id":"b","names":["/B"],"state":"RUNNING","webUiUrl":false,"imageId":[],"isOrphaned":"false",
               "iconUrl":42,"isUpdateAvailable":{}},
              {"id":"c","names":["/C"],"state":"RUNNING","webUiUrl":"https://ui.example","imageId":"sha256:c","isOrphaned":false},
              {"id":"d","names":["/D"],"state":"RUNNING"}
            ]}},"errors":[
              {"path":["docker","containers",2,"webUiUrl"],"extensions":{"code":"FORBIDDEN"}},
              {"path":["docker","containers",2,"imageId"]},
              {"path":["docker","containers",2,"isOrphaned"]}
            ]}
            """)])
        let reading = try await client.dockerContainers(for: profile)
        XCTAssertTrue(reading.isPartial)
        XCTAssertEqual(reading.containers.map(\.id), ["a", "b", "c", "d"])
        XCTAssertTrue(reading.containers.allSatisfy {
            $0.state == .running && $0.webUIURL == nil && $0.imageID == nil &&
            $0.isOrphaned == nil && $0.iconURL == nil && $0.update == .unknown
        })
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
    }

    func testStrictWebUIURL() {
        for url in ["https://host.example:8443/path?q=a%20b", "http://[fd00::1]:8080/index?q=1"] {
            XCTAssertEqual(DockerContainer.webUIURL(from: url)?.absoluteString, url)
        }
        for url in ["/path", "//host.example/path", "ftp://host.example", "https:///path",
                    "https://user:password@host.example/", "http://[IP]:[PORT:80]/",
                    "http://host.example/?port=%5BPORT%3A80%5D", "https://host.example/path with spaces",
                    "https://host.example/%zz", "https://host.example:65536/", "https://host.example:/",
                    "https://host.example:9999999999999999999999/", "https://%00host.example/",
                    "https://host%2F.example/", "https://%5BIP%5D/path"] {
            XCTAssertNil(DockerContainer.webUIURL(from: url), url)
        }
    }

    func testDockerReadRejectsRedirectWithStandardTimeout() async {
        let client = client(with: [
            .init(302, Data(), headers: ["Location": "https://redirect.example/graphql"])
        ])
        await expectError(UnraidError.redirected, from: client)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
        XCTAssertEqual(FixtureProtocol.requests.first?.timeoutInterval, 15)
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
            .init(400, validationErrors(fields: ["iconUrl", "isUpdateAvailable", "webUiUrl", "imageId"])),
            .init(400, validationErrors(fields: ["isUpdateAvailable"]))
        ])
        await expectError(DockerReadError.unavailable, from: client)
        let queries = try FixtureProtocol.requests.map(query)
        XCTAssertEqual(queries.count, 2)
        XCTAssertFalse(queries[1].contains("iconUrl"))
        XCTAssertFalse(queries[1].contains("isUpdateAvailable"))
        XCTAssertFalse(queries[1].contains("webUiUrl"))
        XCTAssertFalse(queries[1].contains("imageId"))
        XCTAssertTrue(queries[1].contains("isOrphaned"))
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
        try await waitForRequests(4)
        XCTAssertEqual(FixtureProtocol.requests.count, 4)
        XCTAssertTrue(FixtureProtocol.releaseNext())
        try await waitForRequests(5)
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

    func testNamedDockerActionsPassExactOpaqueIDsAndUseOperationSpecificTimeouts() async throws {
        let id = #"Opaque::value / ? & % 👋"#
        let client = client(with: [
            mutation(.start, id: id),
            mutation(.stop, id: id, state: "EXITED"),
            mutation(.update, id: id)
        ])
        for action in [DockerAction.start, .stop, .update] {
            let acknowledgment = try await client.performDockerAction(action, id: id, for: profile)
            XCTAssertEqual(acknowledgment.id, id)
        }

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 3)
        for (request, action) in zip(requests, [DockerAction.start, .stop, .update]) {
            let body = try XCTUnwrap(request.httpBody)
            let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let query = try XCTUnwrap(packet["query"] as? String)
            XCTAssertTrue(query.contains("mutation \(action.operation)($id: PrefixedID!)"))
            XCTAssertTrue(query.contains("\(action.field)(id: $id)"))
            XCTAssertFalse(query.contains(id))
            XCTAssertEqual(packet["variables"] as? [String: String], ["id": id])
            XCTAssertEqual(request.timeoutInterval, action == .update ? 300 : 15)
            XCTAssertEqual(request.url, profile.graphQLEndpoint)
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        }
    }

    func testDockerMutationDenialAndMalformedResponseClassification() async {
        let client = client(with: [
            .init(403, "{}"),
            .init(200, #"{"data":{"docker":{"stop":null}},"errors":[{"path":["docker","stop"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"errors":[{"path":["docker"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
            .init(401, "{}"),
            .init(200, #"{"errors":[{"path":["docker","start"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"data":{"docker":{"stop":{"id":"opaque","state":[]}}}}"#),
            .init(200, #"{"data":{"docker":{"stop":null}}}"#),
            .init(302, Data(), headers: ["Location": "https://redirect.example/graphql"])
        ])
        for expected in [DockerActionError.writePermissionRequired, .writePermissionRequired, .writePermissionRequired,
                         nil, nil, .unconfirmed, .unconfirmed, .unconfirmed, nil] {
            do {
                _ = try await client.performDockerAction(.stop, id: "opaque", for: profile)
                XCTFail("Expected the mutation to fail")
            } catch {
                XCTAssertEqual(error as? DockerActionError, expected)
                if expected == nil {
                    let count = FixtureProtocol.requests.count
                    XCTAssertEqual(error as? UnraidError, count == 9 ? .redirected : .rejectedKey)
                }
            }
        }
        XCTAssertEqual(FixtureProtocol.requests.count, 9)
    }

    func testDockerUpdateCheckSendsExactMutationWithNoVariables() async throws {
        let client = client(with: [checkAcknowledgment])
        try await client.checkDockerUpdates(for: profile)

        XCTAssertEqual(FixtureProtocol.requests.count, 1)
        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        XCTAssertEqual(request.timeoutInterval, 300)
        let body = try XCTUnwrap(request.httpBody)
        let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(packet, ["query": "mutation FunraidCheckDockerUpdates { refreshDockerDigests }"])
    }

    func testFailedDockerUpdateChecksKeepInventoryAndDoNotReadBack() async throws {
        let cases: [(FixtureProtocol.Reply, DockerUpdateCheckStatus, String)] = [
            (.init(401, "{}"), .rejectedKey, "Authentication"),
            (.init(200, #"{"errors":[{"extensions":{"code":"UNAUTHENTICATED"}}]}"#), .rejectedKey, "Authentication"),
            (.init(403, "{}"), .failed(.writePermissionRequired), "Permissions"),
            (.init(200, #"{"errors":[{"path":["refreshDockerDigests"],"extensions":{"code":"FORBIDDEN"}}]}"#),
             .failed(.writePermissionRequired), "Permissions"),
            (.init(200, #"{"errors":[{"extensions":{"code":"UNAUTHORIZED"}}]}"#),
             .failed(.writePermissionRequired), "Permissions"),
            (.init(400, #"{"errors":[{"message":"Cannot query field \"refreshDockerDigests\" on type \"Mutation\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#),
             .failed(.unavailable), "Compatibility"),
            (.init(400, #"{"errors":[{"message":"Cannot query field \"docker\" on type \"Mutation\"."}]}"#),
             .failed(.unconfirmed), "Action unconfirmed"),
            (.init(200, #"{"errors":[{"path":["docker"],"extensions":{"code":"FORBIDDEN"}}]}"#),
             .failed(.unconfirmed), "Action unconfirmed"),
            (.init(200, #"{"data":{"refreshDockerDigests":false}}"#), .failed(.serverFailure), "Unexpected response"),
            (.init(200, #"{"data":{"refreshDockerDigests":"true"}}"#), .failed(.unconfirmed), "Action unconfirmed"),
            (.init(200, #"{"data":{"refreshDockerDigests":true},"errors":[{"message":"private registry text"}]}"#),
             .failed(.unconfirmed), "Action unconfirmed"),
            (.init(400, #"{"data":{"refreshDockerDigests":true}}"#), .failed(.unconfirmed), "Action unconfirmed"),
            (.init(500, "{}"), .failed(.unconfirmed), "Action unconfirmed"),
            (.init(failure: .timedOut), .failed(.unconfirmed), "Timeout"),
            (.init(failure: .networkConnectionLost), .failed(.unconfirmed), "Unreachable")
        ]
        for (reply, expected, category) in cases {
            let state = actionState(with: [inventory(), reply])
            await state.refreshDocker()
            let inventory = try XCTUnwrap(state.dockerReading)
            let task = try XCTUnwrap(state.beginDockerUpdateCheck())
            await task.value

            XCTAssertEqual(state.dockerUpdateCheckStatus, expected)
            XCTAssertEqual(state.dockerReading, inventory)
            XCTAssertEqual(FixtureProtocol.requests.count, 2)
            let report = state.makeDiagnosticReport().body
            XCTAssertTrue(report.contains("Docker / Check for updates / \(category) /"))
            XCTAssertFalse(report.contains("private registry text"))
        }
    }

    func testDockerUpdateCheckRefreshesSelectedContainerAndKeepsUnknownStatus() async throws {
        let mixed = FixtureProtocol.Reply(200, """
            {"data":{"docker":{"containers":[
              {"id":"opaque","names":["/A"],"state":"RUNNING","imageId":"old","isUpdateAvailable":true},
              {"id":"unknown","names":["/B"],"state":"RUNNING"}
            ]}}}
            """)
        let state = actionState(with: [inventory(update: false), checkAcknowledgment, mixed])
        XCTAssertNil(state.beginDockerUpdateCheck())
        await state.refreshDocker()
        let task = try XCTUnwrap(state.beginDockerUpdateCheck())
        XCTAssertEqual(state.dockerUpdateCheckStatus, .checking)
        state.selectDockerContainer("opaque")
        await task.value

        XCTAssertEqual(state.dockerUpdateCheckStatus, .finished)
        XCTAssertEqual(state.selectedDockerContainer?.update, .available)
        XCTAssertEqual(state.selectedDockerContainer?.imageID, "old")
        XCTAssertEqual(state.dockerReading?.containers.first(where: { $0.id == "unknown" })?.update, .unknown)
        XCTAssertEqual(FixtureProtocol.requests.count, 3)
        XCTAssertTrue(try query(FixtureProtocol.requests[2]).hasPrefix("query FunraidDockerContainers"))
    }

    func testDockerUpdateCheckFromDetailContinuesAcrossSelectionChanges() async throws {
        let initial = batchInventory([batchRow("a", update: false), batchRow("b")])
        let refreshed = batchInventory([batchRow("a"), batchRow("b", update: false)])
        let state = actionState(with: [initial, checkAcknowledgment, refreshed])
        await state.refreshDocker()
        XCTAssertTrue(state.canReviewDockerBatch)
        state.selectDockerContainer("a")
        XCTAssertEqual(state.selectedDockerContainer?.update, .current)
        FixtureProtocol.holdReplies()
        defer { FixtureProtocol.resumeReplies() }

        let check = try XCTUnwrap(state.beginDockerUpdateCheck())
        try await waitForRequests(2)
        state.selectDockerContainer(nil)
        XCTAssertEqual(state.dockerUpdateCheckStatus, .checking)
        XCTAssertNil(state.beginDockerUpdateCheck())
        XCTAssertFalse(state.canReviewDockerBatch)
        state.reviewDockerBatch()
        XCTAssertNil(state.dockerBatch)
        state.selectDockerContainer("a")
        XCTAssertEqual(state.dockerUpdateCheckStatus, .checking)

        FixtureProtocol.resumeReplies()
        XCTAssertTrue(FixtureProtocol.releaseNext())
        await check.value

        XCTAssertEqual(state.dockerUpdateCheckStatus, .finished)
        XCTAssertEqual(state.selectedDockerContainer?.update, .available)
        state.selectDockerContainer(nil)
        XCTAssertEqual(state.dockerUpdateCheckStatus, .finished)
        XCTAssertEqual(state.dockerReading?.containers.map(\.update), [.available, .current])
        try assertBatchRequests(["read", "mutation FunraidCheckDockerUpdates { refreshDockerDigests }", "read"])
    }

    func testDockerUpdateCheckFromPausedOrphanKeepsOriginalSelectionWhenIDChanges() async throws {
        let initial = batchInventory([batchRow("old", name: "/A", state: "PAUSED", update: nil, orphaned: true)])
        let refreshed = batchInventory([batchRow("new", name: "/A")])
        let state = actionState(with: [initial, checkAcknowledgment, refreshed])
        await state.refreshDocker()
        state.selectDockerContainer("old")
        XCTAssertEqual(state.selectedDockerContainer?.state, .paused)
        XCTAssertEqual(state.selectedDockerContainer?.isOrphaned, true)
        XCTAssertEqual(state.selectedDockerContainer?.update, .unknown)

        let check = try XCTUnwrap(state.beginDockerUpdateCheck())
        await check.value

        XCTAssertEqual(state.dockerUpdateCheckStatus, .finished)
        XCTAssertEqual(state.selectedDockerID, "old")
        XCTAssertNil(state.selectedDockerContainer)
        XCTAssertEqual(state.dockerReading?.containers.map(\.id), ["new"])
        XCTAssertEqual(state.dockerReading?.containers.map(\.name), ["A"])
        state.selectDockerContainer(nil)
        XCTAssertTrue(state.canCheckDockerUpdates)
        try assertBatchRequests(["read", "mutation FunraidCheckDockerUpdates { refreshDockerDigests }", "read"])
    }

    func testDockerUpdateCheckFromDetailRetainsPermissionFailureAfterReturningToList() async throws {
        let state = actionState(with: [inventory(), .init(403, "{}")])
        await state.refreshDocker()
        let original = try XCTUnwrap(state.dockerReading)
        state.selectDockerContainer("opaque")
        XCTAssertNotNil(state.selectedDockerContainer)

        let check = try XCTUnwrap(state.beginDockerUpdateCheck())
        await check.value

        XCTAssertEqual(state.dockerUpdateCheckStatus, .failed(.writePermissionRequired))
        state.selectDockerContainer(nil)
        XCTAssertEqual(state.dockerUpdateCheckStatus, .failed(.writePermissionRequired))
        XCTAssertEqual(state.dockerReading, original)
        try assertBatchRequests(["read", "mutation FunraidCheckDockerUpdates { refreshDockerDigests }"])
    }

    func testFailedDockerUpdateCheckReadbackRetainsInventoryAndOrdinaryRefreshRecovers() async throws {
        let state = actionState(with: [
            inventory(update: false), checkAcknowledgment, .init(failure: .timedOut), inventory(update: true)
        ])
        await state.refreshDocker()
        let inventory = try XCTUnwrap(state.dockerReading)
        let task = try XCTUnwrap(state.beginDockerUpdateCheck())
        await task.value

        XCTAssertEqual(state.dockerUpdateCheckStatus, .reloadFailed)
        XCTAssertEqual(state.dockerReading, inventory)
        XCTAssertEqual(state.dockerError as? UnraidError, .timedOut)
        XCTAssertNil(state.beginDockerUpdateCheck())
        XCTAssertTrue(state.makeDiagnosticReport().body.contains("Docker / Read / Timeout /"))
        XCTAssertEqual(FixtureProtocol.requests.count, 3)

        await state.refreshDocker()
        XCTAssertEqual(state.dockerUpdateCheckStatus, .finished)
        XCTAssertEqual(state.dockerReading?.containers.first?.update, .available)
        XCTAssertEqual(FixtureProtocol.requests.count, 4)
        XCTAssertTrue(try query(FixtureProtocol.requests[3]).hasPrefix("query FunraidDockerContainers"))
    }

    func testDockerUpdateCheckSerializesWritesAndSupersedesOlderReads() async throws {
        let state = actionState(with: [inventory(update: false), checkAcknowledgment,
                                       inventory(update: false), inventory(update: true)])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        let target = try XCTUnwrap(state.selectedDockerContainer)
        let confirmation = try XCTUnwrap(state.dockerConfirmation(for: .stop, container: target))
        FixtureProtocol.holdReplies()
        defer { FixtureProtocol.resumeReplies() }

        let check = try XCTUnwrap(state.beginDockerUpdateCheck())
        XCTAssertNil(state.beginDockerUpdateCheck())
        XCTAssertNil(state.beginDockerAction(confirmation))
        XCTAssertNil(state.dockerConfirmation(for: .stop, container: target))
        try await waitForRequests(2)
        let earlierRead = Task { await state.refreshDocker() }
        try await waitForRequests(3)
        XCTAssertTrue(FixtureProtocol.releaseNext())

        try await waitForRequests(4)
        await earlierRead.value
        XCTAssertEqual(state.dockerUpdateCheckStatus, .checking)
        var joinedRead: Task<Void, Never>?
        await withCheckedContinuation { (started: CheckedContinuation<Void, Never>) in
            joinedRead = Task {
                started.resume()
                await state.refreshDocker()
            }
        }
        XCTAssertTrue(FixtureProtocol.releaseNext())
        await joinedRead?.value
        await check.value
        XCTAssertEqual(state.dockerUpdateCheckStatus, .finished)
        XCTAssertEqual(state.selectedDockerContainer?.update, .available)
        XCTAssertNil(state.beginDockerAction(confirmation))
        XCTAssertEqual(FixtureProtocol.requests.count, 4)
    }

    func testProfileChangeDiscardsDockerUpdateCheckDuringMutationOrReadback() async throws {
        let replacement = try ServerProfile(address: "https://secondary.example", apiKey: "secondary-test-key")
        for holdReadback in [false, true] {
            var replies = [inventory(), checkAcknowledgment]
            if holdReadback { replies.append(inventory(update: true)) }
            replies.append(inventory(id: "new-profile"))
            let state = actionState(with: replies)
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            FixtureProtocol.holdReplies()
            let check = try XCTUnwrap(state.beginDockerUpdateCheck())
            try await waitForRequests(2)
            if holdReadback {
                XCTAssertTrue(FixtureProtocol.releaseNext())
                try await waitForRequests(3)
            }

            state.setProfile(replacement, reading: nil)
            FixtureProtocol.resumeReplies()
            await check.value
            XCTAssertNil(state.dockerUpdateCheckStatus)
            XCTAssertNil(state.dockerReading)
            XCTAssertNil(state.selectedDockerContainer)
            XCTAssertFalse(state.hasDiagnosticFailures)
            await state.refreshDocker()
            XCTAssertEqual(state.dockerReading?.containers.first?.id, "new-profile")
            XCTAssertEqual(FixtureProtocol.requests.count, holdReadback ? 4 : 3)
        }
    }

    func testDockerUpdateConfirmsExactImageAndFollowsAcknowledgedReplacement() async throws {
        for returnedID in ["opaque", "replacement"] {
            let old = inventory()
            let state = actionState(with: [old, old, mutation(.update, id: returnedID),
                                           inventory(id: returnedID, state: "EXITED", image: "new")])
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            try await settle(.update, in: state)
            XCTAssertEqual(state.dockerActivity?.phase, .result(.confirmed(observedState: .stopped)))
            XCTAssertEqual(state.selectedDockerID, returnedID)
            XCTAssertEqual(state.selectedDockerContainer?.imageID, "new")
            XCTAssertEqual(state.selectedDockerContainer?.update, .available)
            XCTAssertEqual(FixtureProtocol.requests.count, 4)
        }
    }

    func testDockerUpdateCannotBeConfirmedFromOnlyNewIDOrCachedIndicator() async throws {
        for (receiptName, freshImage) in [("/A", "old"), ("/A", "different"), ("/Other", "new")] {
            let old = inventory()
            let state = actionState(with: [old, old, mutation(.update, id: "replacement", name: receiptName),
                                           inventory(id: "replacement", image: freshImage, update: false)])
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            try await settle(.update, in: state)
            XCTAssertEqual(state.dockerActivity?.phase,
                           .result(.unconfirmed(.found(state: .running, update: .current, replacement: true))))
            XCTAssertEqual(state.selectedDockerID, receiptName == "/A" ? "replacement" : "opaque")
            XCTAssertEqual(FixtureProtocol.requests.count, 4)
        }
    }

    func testDockerUpdateCannotBeConfirmedIfAcknowledgmentReturnsOriginalImage() async throws {
        let old = inventory()
        let state = actionState(with: [old, old, mutation(.update, id: "opaque", image: "old"), old])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        try await settle(.update, in: state)
        XCTAssertEqual(state.dockerActivity?.phase,
                       .result(.unconfirmed(.found(state: .running, update: .available, replacement: false))))
    }

    func testIncompleteReceiptPreservesReplacementIdentityAndRecoveryAfterRename() async throws {
        let old = inventory()
        for invalidEvidence in ["", #","imageId":[] "#, #","imageId":"new","state":[] "#] {
            let receipt = FixtureProtocol.Reply(200, """
                {"data":{"docker":{"updateContainer":{
                  "id":"replacement","names":["/A"]\(invalidEvidence)
                }}}}
                """)
            let state = actionState(with: [old, old, receipt, inventory(id: "replacement", image: "new"),
                                           inventory(id: "replacement", name: "/Renamed", image: "new")])
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            try await settle(.update, in: state)
            XCTAssertEqual(state.selectedDockerID, "replacement")
            XCTAssertEqual(state.dockerActivity?.phase,
                           .result(.unconfirmed(.found(state: .running, update: .available, replacement: true))))

            state.dismissDockerActivity()
            await state.refreshDocker()
            XCTAssertNil(state.selectedDockerContainer)
            state.selectDockerContainer("replacement")
            let renamed = try XCTUnwrap(state.selectedDockerContainer)
            XCTAssertTrue(state.dockerUpdateNeedsCheck(renamed))
            XCTAssertNil(state.dockerConfirmation(for: .update, container: renamed))
        }
    }

    func testUpdateTimeoutAndDisconnectReconcileOnceAndGateSameNameReplacement() async throws {
        for error in [URLError.Code.timedOut, .networkConnectionLost] {
            let old = inventory()
            let replacement = inventory(id: "replacement", image: "new")
            let state = actionState(with: [old, old, .init(failure: error), replacement,
                                           replacement, mutation(.update, id: "replacement", image: "newer"),
                                           inventory(id: "replacement", image: "newer")])
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            try await settle(.update, in: state)
            XCTAssertEqual(state.dockerActivity?.phase,
                           .result(.unconfirmed(.found(state: .running, update: .available, replacement: true))))
            XCTAssertEqual(state.selectedDockerID, "opaque")
            XCTAssertNil(state.selectedDockerContainer)
            let firstQueries = try FixtureProtocol.requests.map(query)
            XCTAssertEqual(firstQueries.count, 4)
            XCTAssertEqual(firstQueries.filter { $0.contains("mutation") }.count, 1)
            XCTAssertTrue(firstQueries.last?.contains("query FunraidDockerContainers") == true)

            state.dismissDockerActivity()
            state.selectDockerContainer("replacement")
            let candidate = try XCTUnwrap(state.selectedDockerContainer)
            XCTAssertTrue(state.dockerUpdateNeedsCheck(candidate))
            XCTAssertNil(state.dockerConfirmation(for: .update, container: candidate))
            state.acknowledgeDockerUpdateCheck(candidate)
            try await settle(.update, in: state)
            let retry = try XCTUnwrap(FixtureProtocol.requests[5].httpBody)
            let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: retry) as? [String: Any])
            XCTAssertEqual(packet["variables"] as? [String: String], ["id": "replacement"])
            XCTAssertEqual(state.dockerActivity?.phase, .result(.confirmed(observedState: .running)))
        }
    }

    func testStaleDockerConfirmationAndPreflightChangesPreventDispatch() async throws {
        let before = inventory()
        for changed in [inventory(id: "replacement"), inventory(state: "EXITED"),
                        inventory(image: "another"), inventory(name: "/Other"), inventory(update: false),
                        inventory(orphaned: "true"), inventory(orphaned: "null")] {
            let state = actionState(with: [before, changed])
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            try await settle(.update, in: state)
            XCTAssertEqual(state.dockerActivity?.phase, .result(.changedBeforeDispatch))
            XCTAssertEqual(FixtureProtocol.requests.count, 2)
            XCTAssertTrue(try FixtureProtocol.requests.allSatisfy { try query($0).hasPrefix("query ") })
        }

        let state = actionState(with: [before, before])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        let candidate = try XCTUnwrap(state.selectedDockerContainer)
        let confirmation = try XCTUnwrap(state.dockerConfirmation(for: .stop, container: candidate))
        await state.refreshDocker()
        XCTAssertNil(state.beginDockerAction(confirmation))
        XCTAssertEqual(state.dockerActivity?.phase, .result(.changedBeforeDispatch))
        XCTAssertEqual(FixtureProtocol.requests.count, 2)
    }

    func testDockerRefreshFailureRetainsStaleReadingAndRequiresRefreshBeforeNextWrite() async throws {
        let old = inventory()
        let state = actionState(with: [old, old, mutation(.stop, id: "opaque", state: "EXITED"),
                                       .init(failure: .timedOut), inventory(state: "EXITED")])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        try await settle(.stop, in: state)
        XCTAssertEqual(state.dockerActivity?.phase, .result(.unconfirmed(.refreshFailed)))
        XCTAssertEqual(state.selectedDockerContainer?.state, .running)
        XCTAssertEqual(state.dockerError as? UnraidError, .timedOut)
        let stale = try XCTUnwrap(state.selectedDockerContainer)
        XCTAssertNil(state.dockerConfirmation(for: .stop, container: stale))
        await state.refreshDocker()
        let refreshed = try XCTUnwrap(state.selectedDockerContainer)
        XCTAssertEqual(refreshed.state, .stopped)
        XCTAssertNotNil(state.dockerConfirmation(for: .start, container: refreshed))
    }

    func testDockerRuntimeActionNeedsMatchingAcknowledgmentAndFreshExpectedState() async throws {
        for (returnedID, observed, confirmed) in [
            ("opaque", "RUNNING", true), ("other", "RUNNING", false), ("opaque", "EXITED", false)
        ] {
            let old = inventory(state: "EXITED")
            let state = actionState(with: [old, old, mutation(.start, id: returnedID), inventory(state: observed)])
            await state.refreshDocker()
            state.selectDockerContainer("opaque")
            try await settle(.start, in: state)
            let observedState = DockerContainer.State(apiValue: observed)
            let result: DockerActionActivity.Result = confirmed
                ? .confirmed(observedState: observedState)
                : .unconfirmed(.found(state: observedState, update: .available, replacement: false))
            XCTAssertEqual(state.dockerActivity?.phase, .result(result))
        }

        let old = inventory()
        let state = actionState(with: [old, old, mutation(.stop, id: "opaque", state: "EXITED"),
                                       .init(200, #"{"data":{"docker":{"containers":[]}}}"#)])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        try await settle(.stop, in: state)
        XCTAssertEqual(state.dockerActivity?.phase, .result(.unconfirmed(.targetMissing)))
    }

    func testDockerReadAndWritePermissionResultsKeepReadableRows() async throws {
        let old = inventory()
        let readDenied = actionState(with: [old, .init(403, "{}")])
        await readDenied.refreshDocker()
        readDenied.selectDockerContainer("opaque")
        try await settle(.stop, in: readDenied)
        XCTAssertEqual(readDenied.dockerActivity?.phase, .result(.readPermissionRequired))
        XCTAssertEqual(readDenied.selectedDockerContainer?.state, .running)
        XCTAssertEqual(FixtureProtocol.requests.count, 2)

        for (status, result) in [(401, DockerActionActivity.Result.rejectedKey), (403, .writePermissionRequired)] {
            let denied = actionState(with: [old, old, .init(status, "{}")])
            await denied.refreshDocker()
            denied.selectDockerContainer("opaque")
            try await settle(.stop, in: denied)
            XCTAssertEqual(denied.dockerActivity?.phase, .result(result))
            XCTAssertEqual(denied.selectedDockerContainer?.state, .running)
            XCTAssertNil(denied.dockerError)
            XCTAssertEqual(FixtureProtocol.requests.count, 3)
        }
    }

    func testDockerReadbackSupersedesConcurrentRefreshWhileWriteRemainsProfileOwned() async throws {
        let old = inventory()
        let state = actionState(with: [old, old, mutation(.stop, id: "opaque", state: "EXITED"),
                                       old, inventory(state: "EXITED")])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        let target = try XCTUnwrap(state.selectedDockerContainer)
        let confirmation = try XCTUnwrap(state.dockerConfirmation(for: .stop, container: target))
        FixtureProtocol.holdReplies()
        defer { FixtureProtocol.resumeReplies() }
        let action = try XCTUnwrap(state.beginDockerAction(confirmation))
        try await waitForRequests(2)
        XCTAssertEqual(state.dockerActivity?.phase, .checkingContainer)
        XCTAssertTrue(FixtureProtocol.releaseNext())
        try await waitForRequests(3)
        XCTAssertEqual(state.dockerActivity?.phase, .writing)
        XCTAssertNil(state.beginDockerUpdateCheck())
        XCTAssertNil(state.beginDockerAction(confirmation))
        state.selectDockerContainer(nil)
        let concurrent = Task { await state.refreshDocker() }
        try await waitForRequests(4)
        FixtureProtocol.resumeReplies()
        XCTAssertTrue(FixtureProtocol.releaseNext())
        await action.value
        await concurrent.value
        XCTAssertEqual(FixtureProtocol.requests.count, 5)
        XCTAssertEqual(state.dockerReading?.containers.first?.state, .stopped)
        XCTAssertEqual(state.dockerActivity?.phase, .result(.confirmed(observedState: .stopped)))
    }

    func testChangingProfileDiscardsOldDockerActionAndSelection() async throws {
        let old = inventory()
        let state = actionState(with: [old, old, mutation(.update, id: "old-result"), inventory(id: "new-profile")])
        await state.refreshDocker()
        state.selectDockerContainer("opaque")
        let target = try XCTUnwrap(state.selectedDockerContainer)
        let confirmation = try XCTUnwrap(state.dockerConfirmation(for: .update, container: target))
        FixtureProtocol.holdReplies()
        defer { FixtureProtocol.resumeReplies() }
        let action = try XCTUnwrap(state.beginDockerAction(confirmation))
        try await waitForRequests(2)
        XCTAssertTrue(FixtureProtocol.releaseNext())
        try await waitForRequests(3)
        XCTAssertEqual(state.dockerActivity?.phase, .writing)

        let newProfile = try ServerProfile(address: "https://secondary.example", apiKey: "secondary-test-key")
        state.setProfile(newProfile, reading: nil)
        FixtureProtocol.resumeReplies()
        await action.value
        XCTAssertNil(state.dockerActivity)
        XCTAssertNil(state.selectedDockerID)
        XCTAssertNil(state.dockerReading)
        XCTAssertNil(state.beginDockerAction(confirmation))
        await state.refreshDocker()
        XCTAssertEqual(state.dockerReading?.containers.first?.id, "new-profile")
        XCTAssertEqual(FixtureProtocol.requests.count, 4)
    }

    func testBatchPreviewClassifiesAvailableRowsInOrder() async throws {
        let first = batchRow("a", name: "//Duplicate")
        let paused = batchRow("b", name: "//Duplicate", state: "PAUSED", orphaned: true, image: nil)
        let orphan = batchRow("c", orphaned: true, image: nil)
        var noName = batchRow("d")
        noName["names"] = ["/", "/d"]
        let noImage = batchRow("e", image: " ")
        let unknown = batchRow("f", update: nil)
        let current = batchRow("g", update: false)
        let single = batchInventory([first])
        let mixed = batchInventory(
            [first, paused, orphan, noName, noImage, unknown, current, batchRow("a", name: "/Later")],
            partial: true
        )
        let state = actionState(with: [batchInventory([]), batchInventory([unknown, current]), single, mixed])

        await state.refreshDocker()
        XCTAssertNil(state.dockerBatchPreview)
        XCTAssertFalse(state.canReviewDockerBatch)
        await state.refreshDocker()
        XCTAssertNil(state.dockerBatchPreview)
        XCTAssertFalse(state.canReviewDockerBatch)
        await state.refreshDocker()
        XCTAssertEqual(state.dockerBatchPreview?.targets.map(\.id), ["a"])
        XCTAssertEqual(state.dockerBatchPreview?.totalCount, 1)
        XCTAssertTrue(state.canReviewDockerBatch)
        await state.refreshDocker()

        let preview = try XCTUnwrap(state.dockerBatchPreview)
        XCTAssertTrue(preview.snapshot.isPartial)
        XCTAssertEqual(preview.targets.map(\.id), ["a"])
        XCTAssertEqual(preview.exclusions.map(\.container.id), ["b", "c", "d", "e"])
        XCTAssertEqual(preview.exclusions.map(\.reason), ["Paused", "Orphaned", "Incomplete details", "Incomplete details"])
        XCTAssertEqual(preview.totalCount, 5)
        XCTAssertEqual(preview.blockedCount, 4)
        XCTAssertEqual(preview.targets.map(preview.displayName), ["/Duplicate (a)"])
        XCTAssertEqual(preview.displayName(for: preview.exclusions[0].container), "/Duplicate (b)")
        XCTAssertEqual(DockerBatch.exclusionReason(for: preview.exclusions[0].container, needsCheck: true), "Verify in WebGUI")

        let noID = DockerContainer(
            id: " ", name: "Missing ID", state: .running, update: .available, autostart: .unknown,
            iconURL: nil, primaryName: "Missing ID", webUIURL: nil, imageID: "old", isOrphaned: false
        )
        XCTAssertEqual(DockerBatch.exclusionReason(for: noID, needsCheck: false), "Incomplete details")
        try assertBatchRequests(["read", "read", "read", "read"])
    }

    func testBatchReviewCancellationAndRefreshDispatchNothing() async throws {
        let initial = batchInventory([batchRow("a")])
        let state = actionState(with: [initial, initial])
        await state.refreshDocker()
        state.reviewDockerBatch()
        XCTAssertEqual(state.dockerBatch?.phase, .review)
        state.dismissDockerBatch()
        XCTAssertNil(state.dockerBatch)
        XCTAssertNil(state.beginDockerBatch())

        state.reviewDockerBatch()
        await state.refreshDocker()
        XCTAssertNil(state.beginDockerBatch())
        XCTAssertEqual(state.dockerBatch?.phase, .staleReview)
        state.dismissDockerBatch()
        XCTAssertTrue(state.canReviewDockerBatch)
        try assertBatchRequests(["read", "read"])
    }

    func testCancellingBatchObserverDuringPreflightStillUpdatesBothTargets() async throws {
        try await verifyBatchObserverCancellation(holdWrite: false)
    }

    func testCancellingBatchObserverDuringWriteStillUpdatesBothTargets() async throws {
        try await verifyBatchObserverCancellation(holdWrite: true)
    }

    private func verifyBatchObserverCancellation(holdWrite: Bool) async throws {
        let first = batchRow("a")
        let second = batchRow("b", state: "EXITED")
        let firstReplacement = batchRow("new-a", name: "/a", update: false, image: "new")
        let secondReplacement = batchRow("new-b", name: "/b", state: "EXITED", update: false, image: "new")
        let initial = batchInventory([first, second])
        let intermediate = batchInventory([firstReplacement, second])
        let state = actionState(with: [
            initial, initial, mutation(.update, id: "new-a", name: "/a"), intermediate,
            intermediate, mutation(.update, id: "new-b", state: "EXITED", name: "/b"),
            batchInventory([firstReplacement, secondReplacement])
        ])
        await state.refreshDocker()
        var confirmations: [DockerActionConfirmation] = []
        for (action, id) in [(DockerAction.start, "b"), (.stop, "a"), (.update, "a")] {
            state.selectDockerContainer(id)
            let target = try XCTUnwrap(state.selectedDockerContainer)
            confirmations.append(try XCTUnwrap(state.dockerConfirmation(for: action, container: target)))
        }
        state.selectDockerContainer(nil)
        state.reviewDockerBatch()

        FixtureProtocol.holdReplies()
        defer {
            FixtureProtocol.resumeReplies()
            while FixtureProtocol.releaseNext() {}
        }
        let observer = try XCTUnwrap(state.beginDockerBatch())
        XCTAssertEqual(state.dockerBatch?.phase, .running(index: 0))
        try await waitForRequests(2)
        if holdWrite {
            XCTAssertTrue(FixtureProtocol.releaseNext())
            try await waitForRequests(3)
        }
        XCTAssertEqual(state.dockerActivity?.phase, holdWrite ? .writing : .checkingContainer)
        XCTAssertNil(state.beginDockerBatch())
        state.dismissDockerBatch()
        XCTAssertEqual(state.dockerBatch?.phase, .running(index: 0))
        await state.refreshDocker()
        XCTAssertNil(state.beginDockerUpdateCheck())
        for confirmation in confirmations {
            XCTAssertNil(state.beginDockerAction(confirmation))
        }
        XCTAssertEqual(FixtureProtocol.requests.count, holdWrite ? 3 : 2)

        observer.cancel()
        FixtureProtocol.resumeReplies()
        XCTAssertTrue(FixtureProtocol.releaseNext())
        await observer.value
        XCTAssertEqual(state.dockerBatch?.phase, .finished)
        XCTAssertEqual(state.dockerBatch?.targets.map(\.id), ["a", "b"])
        XCTAssertEqual(state.dockerBatch?.outcomes, [.confirmed(observedState: .running), .confirmed(observedState: .stopped)])
        XCTAssertEqual(state.dockerReading?.containers.map(\.id), ["new-a", "new-b"])
        XCTAssertNil(state.dockerActivity)
        XCTAssertNil(state.selectedDockerID)
        try assertBatchRequests(["read", "read", "update:a", "read", "read", "update:b", "read"])
    }

    func testBatchSkipsChangedTargetsAndNeverAddsNewTargets() async throws {
        let ids = ["a-missing", "b-state", "c-name", "d-image", "e-orphaned", "f-current", "g-retained"]
        let initial = batchInventory(ids.map { batchRow($0) })
        let changed = [
            batchRow("b-state", state: "EXITED"),
            batchRow("c-name", name: "/renamed"),
            batchRow("d-image", image: "different"),
            batchRow("e-orphaned", orphaned: true),
            batchRow("f-current", update: false),
            batchRow("g-retained"),
            batchRow("h-new")
        ]
        let final = Array(changed.dropLast(2)) + [
            batchRow("g-replacement", name: "/g-retained", update: false, image: "new"), batchRow("h-new")
        ]
        let state = actionState(
            with: [initial] + Array(repeating: batchInventory(changed), count: ids.count) + [
                mutation(.update, id: "g-replacement", name: "/g-retained"), batchInventory(final)
            ]
        )
        await state.refreshDocker()
        state.reviewDockerBatch()
        let observer = try XCTUnwrap(state.beginDockerBatch())
        await observer.value

        XCTAssertEqual(state.dockerBatch?.phase, .finished)
        XCTAssertEqual(state.dockerBatch?.targets.map(\.id), ids)
        XCTAssertEqual(state.dockerBatch?.outcomes, Array(repeating: .changedBeforeDispatch, count: 6) + [
            .confirmed(observedState: .running)
        ])
        try assertBatchRequests(Array(repeating: "read", count: 8) + ["update:g-retained", "read"])
    }

    func testBatchStopsAfterMidRunFailureAndLeavesUntouchedSuffix() async throws {
        let first = batchRow("a")
        let second = batchRow("b")
        let third = batchRow("c")
        let replacement = batchRow("new-a", name: "/a", update: false, image: "new")
        let mismatched = batchRow("new-b", name: "/b", image: "other")
        let intermediate = batchInventory([replacement, second, third])
        let mismatchedReading = batchInventory([replacement, mismatched, third])
        let observedFailure = DockerActionActivity.Result.unconfirmed(.found(state: .running, update: .available, replacement: true))
        let cases: [(DockerActionActivity.Result, [FixtureProtocol.Reply], [String], String?)] = [
            (.readPermissionRequired, [.init(403, "{}")], ["read"], nil),
            (.preflightFailed, [.init(failure: .timedOut)], ["read"], nil),
            (.rejectedKey, [intermediate, .init(401, "{}")], ["read", "update:b"], nil),
            (.writePermissionRequired, [intermediate, .init(403, "{}")], ["read", "update:b"], nil),
            (observedFailure, [intermediate, .init(failure: .timedOut), mismatchedReading], ["read", "update:b", "read"], "new-b"),
            (observedFailure, [intermediate, mutation(.update, id: "new-b", name: "/b"), mismatchedReading],
             ["read", "update:b", "read"], "new-b"),
            (.unconfirmed(.refreshFailed), [intermediate, mutation(.update, id: "new-b", name: "/b"), .init(failure: .timedOut)],
             ["read", "update:b", "read"], "b")
        ]

        for (result, replies, requests, blockedID) in cases {
            let initial = batchInventory([first, second, third])
            let state = actionState(with: [initial, initial, mutation(.update, id: "new-a", name: "/a"), intermediate] + replies)
            await state.refreshDocker()
            state.reviewDockerBatch()
            let observer = try XCTUnwrap(state.beginDockerBatch())
            await observer.value

            XCTAssertEqual(state.dockerBatch?.phase, .finished)
            XCTAssertEqual(state.dockerBatch?.outcomes, [.confirmed(observedState: .running), result])
            XCTAssertEqual(state.dockerBatch?.targets.dropFirst(2).map(\.id), ["c"])
            try assertBatchRequests(["read", "read", "update:a", "read"] + requests)
            state.dismissDockerBatch()
            let preview = try XCTUnwrap(state.dockerBatchPreview)
            XCTAssertEqual(preview.exclusions.map(\.container.id), blockedID.map { [$0] } ?? [])
            XCTAssertEqual(preview.exclusions.map(\.reason), blockedID.map { _ in ["Verify in WebGUI"] } ?? [])
            XCTAssertTrue(preview.targets.contains { $0.id == "c" })
        }
    }

    func testBatchFallbackAfterDispatchRequiresWebGUIRecovery() throws {
        let target = DockerContainer(
            id: "a", name: "Name", state: .running, update: .available, autostart: .unknown,
            iconURL: nil, primaryName: "Name", webUIURL: nil, imageID: "old", isOrphaned: false
        )
        for phase in [DockerActionActivity.Phase.writing, .checkingResult] {
            let outcome = DockerBatch.terminalOutcome(for: target, phase: phase)
            XCTAssertEqual(outcome.result, .unconfirmed(.refreshFailed))
            let recovery = try XCTUnwrap(outcome.recovery)
            XCTAssertEqual(recovery.ids, ["a"])
            XCTAssertEqual(recovery.primaryName, "Name")
        }
    }

    func testChangingProfileDuringHeldBatchPreflightDiscardsOldWork() async throws {
        try await verifyBatchProfileSwitch(holdWrite: false)
    }

    func testChangingProfileDuringHeldBatchWriteDiscardsOldWork() async throws {
        try await verifyBatchProfileSwitch(holdWrite: true)
    }

    private func verifyBatchProfileSwitch(holdWrite: Bool) async throws {
        let initial = batchInventory([batchRow("a"), batchRow("b")])
        let newInventory = batchInventory([batchRow("new-profile")])
        var replies = [initial, initial]
        if holdWrite { replies.append(mutation(.update, id: "new-a", name: "/a")) }
        replies.append(newInventory)
        let state = actionState(with: replies)
        await state.refreshDocker()
        state.reviewDockerBatch()
        FixtureProtocol.holdReplies()
        defer { FixtureProtocol.resumeReplies() }
        let observer = try XCTUnwrap(state.beginDockerBatch())
        try await waitForRequests(2)
        if holdWrite {
            XCTAssertTrue(FixtureProtocol.releaseNext())
            try await waitForRequests(3)
        }
        XCTAssertEqual(state.dockerActivity?.phase, holdWrite ? .writing : .checkingContainer)

        let newProfile = try ServerProfile(address: "https://secondary.example", apiKey: "secondary-test-key")
        state.setProfile(newProfile, reading: nil)
        FixtureProtocol.resumeReplies()
        await state.refreshDocker()
        await observer.value

        XCTAssertNil(state.dockerActivity)
        XCTAssertNil(state.dockerBatch)
        XCTAssertNil(state.dockerError)
        XCTAssertNil(state.selectedDockerID)
        XCTAssertEqual(state.dockerReading?.containers.map(\.id), ["new-profile"])
        try assertBatchRequests(holdWrite ? ["read", "read", "update:a", "read"] : ["read", "read", "read"])
        XCTAssertEqual(FixtureProtocol.requests.last?.url, newProfile.graphQLEndpoint)
    }

    private func batchRow(
        _ id: String, name: String? = nil, state: String = "RUNNING", update: Bool? = true,
        orphaned: Bool = false, image: String? = "old"
    ) -> [String: Any] {
        var row: [String: Any] = ["id": id, "names": [name ?? "/\(id)"], "state": state, "isOrphaned": orphaned]
        row["isUpdateAvailable"] = update
        row["imageId"] = image
        return row
    }

    private func batchInventory(_ rows: [[String: Any]], partial: Bool = false) -> FixtureProtocol.Reply {
        var payload: [String: Any] = ["data": ["docker": ["containers": rows]]]
        if partial { payload["errors"] = [["path": ["docker", "containers", rows.count, "id"]]] }
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return .init(200, data)
    }

    private func assertBatchRequests(
        _ expected: [String], file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let requests = try FixtureProtocol.requests.map { request in
            let operation = try query(request)
            if operation.contains("query FunraidDockerContainers") { return "read" }
            if operation.contains("mutation FunraidUpdateDockerContainer") {
                let body = try XCTUnwrap(request.httpBody)
                let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                let id = try XCTUnwrap((packet["variables"] as? [String: String])?["id"])
                return "update:\(id)"
            }
            return operation
        }
        XCTAssertEqual(requests, expected, file: file, line: line)
    }

    private var checkAcknowledgment: FixtureProtocol.Reply {
        .init(200, #"{"data":{"refreshDockerDigests":true}}"#)
    }

    private func actionState(with replies: [FixtureProtocol.Reply]) -> FunraidState {
        let client = client(with: replies)
        let state = FunraidState(dockerReader: { try await client.dockerContainers(for: $0) },
                                 dockerWriter: { try await client.performDockerAction($0, id: $1, for: $2) },
                                 dockerChecker: { try await client.checkDockerUpdates(for: $0) })
        state.setProfile(profile, reading: nil)
        return state
    }

    private func settle(_ action: DockerAction, in state: FunraidState) async throws {
        let container = try XCTUnwrap(state.selectedDockerContainer)
        let confirmation = try XCTUnwrap(state.dockerConfirmation(for: action, container: container))
        let task = try XCTUnwrap(state.beginDockerAction(confirmation))
        await task.value
    }

    private func inventory(
        id: String = "opaque", name: String = "/A", state: String = "RUNNING", image: String = "old",
        update: Bool = true, orphaned: String = "false"
    ) -> FixtureProtocol.Reply {
        .init(200, """
            {"data":{"docker":{"containers":[
              {"id":"\(id)","names":["\(name)"],"state":"\(state)","imageId":"\(image)",
               "isOrphaned":\(orphaned),"isUpdateAvailable":\(update)}
            ]}}}
            """)
    }

    private func mutation(
        _ action: DockerAction, id: String, state: String = "RUNNING", name: String = "/A", image: String = "new"
    ) -> FixtureProtocol.Reply {
        let fields = ["id": id, "state": state, "names": [name], "imageId": image] as [String: Any]
        let data = try! JSONSerialization.data(withJSONObject: ["data": ["docker": [action.field: fields]]])
        return .init(200, data)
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

    private func waitForRequests(_ count: Int) async throws {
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
        let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        return try XCTUnwrap(packet["query"] as? String)
    }
}

@MainActor
final class ActionButtonStyleTests: XCTestCase {
    func testAccessibilityLabelWrapsWithinCompactWidth() {
        let short = measureButton("Update Plex")
        let long = measureButton(
            "Update Home Network Media Library and Photo Backup",
            dynamicTypeSize: .accessibility3
        )

        assertCompactSize(short)
        assertCompactSize(long)
        XCTAssertGreaterThan(long.height, short.height)
    }

    func testDisabledAndBusyControlsRetainCompactTouchTargets() {
        let disabled = measureButton("Check for Updates", disabled: true)
        let busy = measureButton(
            "Checking for updates…",
            dynamicTypeSize: .accessibility3,
            disabled: true,
            busy: true
        )

        assertCompactSize(disabled)
        assertCompactSize(busy)
    }

    func testCaptureActionButtonAppearance() throws {
        try attachScreenshot("ActionButtons-Standard.png", dynamicTypeSize: .large)
        try attachScreenshot("ActionButtons-Accessibility.png", dynamicTypeSize: .accessibility3)
    }

    private func attachScreenshot(_ name: String, dynamicTypeSize: DynamicTypeSize) throws {
        let width: CGFloat = 320
        let fixture = VStack(spacing: 12) {
            Button("Update Home Network Media Library") {}
                .buttonStyle(ActionButtonStyle(symbol: "arrow.up.to.line", primary: true))
            Button("Open Web UI") {}
                .buttonStyle(ActionButtonStyle(symbol: "safari"))
            Button("Stop", role: .destructive) {}
                .buttonStyle(ActionButtonStyle(symbol: "stop.fill"))
            Button("Check for Updates") {}
                .buttonStyle(ActionButtonStyle(symbol: "magnifyingglass"))
                .disabled(true)
            Button("Checking for updates…") {}
                .buttonStyle(ActionButtonStyle(symbol: "magnifyingglass", busy: true))
                .disabled(true)
        }
        .padding(16)
        .frame(width: width)
        .background(Color.mochaBase)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(dynamicTypeSize)

        let host = UIHostingController(rootView: fixture)
        host.safeAreaRegions = []
        let size = host.sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        let bounds = CGRect(x: 0, y: 0, width: width, height: ceil(size.height))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        // A live window draws the UIKit-backed progress indicator.
        let window = UIWindow(windowScene: scene)
        window.frame = bounds
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
        }
        let pixels = try XCTUnwrap(image.cgImage)
        let data = try XCTUnwrap(pixels.dataProvider?.data) as Data
        XCTAssertEqual(pixels.bitsPerPixel, 32)
        XCTAssertTrue(data.dropFirst(4).enumerated().contains { offset, component in
            component != data[offset % 4]
        }, "The rendered action buttons must differ from the background")
        let png = try XCTUnwrap(image.pngData())
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func measureButton(
        _ title: String,
        dynamicTypeSize: DynamicTypeSize = .large,
        disabled: Bool = false,
        busy: Bool = false
    ) -> CGSize {
        let button = Button(title) {}
            .buttonStyle(ActionButtonStyle(symbol: "arrow.up.to.line", busy: busy))
            .disabled(disabled)
            .dynamicTypeSize(dynamicTypeSize)
        let host = UIHostingController(rootView: button)
        return host.sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))
    }

    private func assertCompactSize(_ size: CGSize, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(size.width, 320, file: file, line: line)
        XCTAssertGreaterThanOrEqual(size.height, 48, file: file, line: line)
    }
}

final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        let status: Int
        let data: Data
        let headers: [String: String]
        let failure: URLError.Code?

        init(_ status: Int, _ json: String) {
            self.init(status, Data(json.utf8), headers: ["Content-Type": "application/json"])
        }

        init(_ status: Int, _ data: Data, headers: [String: String] = [:]) {
            self.status = status
            self.data = data
            self.headers = headers
            failure = nil
        }

        init(failure: URLError.Code) {
            status = 0
            data = Data()
            headers = [:]
            self.failure = failure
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

    static func holdReplies() {
        state.withLock { $0.hold = true }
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
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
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
