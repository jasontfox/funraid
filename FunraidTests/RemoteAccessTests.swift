import Foundation
import XCTest
@testable import Funraid

@MainActor
final class RemoteAccessTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")
    private let unsupported = #"{"errors":[{"message":"Cannot query field \"remoteAccess\" on type \"Query\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#
    private let installed = #"{"data":{"remoteAccess":{"accessType":"ALWAYS","forwardType":"STATIC"}}}"#

    func testUsesSavedEndpointAndMapsConfiguredModes() async throws {
        let client = client(with: [
            .init(200, installed),
            .init(200, #"{"data":{"remoteAccess":{"accessType":"DISABLED","forwardType":"STATIC"}}}"#),
            .init(200, #"{"data":{"remoteAccess":{"accessType":"DYNAMIC","forwardType":"UPNP"}}}"#),
        ])
        let expected: [RemoteAccessReading.Content] = [
            .settings(mode: .always, forwarding: .manual),
            .settings(mode: .disabled, forwarding: nil),
            .settings(mode: .onDemand, forwarding: .upnp),
        ]
        for content in expected {
            let reading = try await client.readRemoteAccess(for: profile)
            XCTAssertEqual(reading.content, content)
        }
        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 3)
        for request in requests {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url, profile.graphQLEndpoint)
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
            let query = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))["query"]
            XCTAssertEqual(query, "query FunraidRemoteAccess { remoteAccess { accessType forwardType } }")
        }
    }

    func testKeepsUsableFieldsWhenAnotherFieldIsInvalidOrErrorAffected() async throws {
        let cases: [(String, RemoteAccessReading.Content)] = [
            (#"{"data":{"remoteAccess":{"accessType":"OTHER","forwardType":"UPNP"}}}"#, .settings(mode: .unknown, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"accessType":false,"forwardType":"UPNP"}}}"#, .settings(mode: .unknown, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"forwardType":"UPNP"}}}"#, .settings(mode: .unknown, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"accessType":"ALWAYS","forwardType":4}}}"#, .settings(mode: .always, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"accessType":"ALWAYS","forwardType":"OTHER"}}}"#, .settings(mode: .always, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"accessType":"ALWAYS"}}}"#, .settings(mode: .always, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"accessType":"ALWAYS","forwardType":"UPNP"}},"errors":[{"path":["remoteAccess","forwardType"]}]}"#, .settings(mode: .always, forwarding: nil)),
            (#"{"data":{"remoteAccess":{"accessType":"ALWAYS","forwardType":"UPNP"}},"errors":[{"path":["unrelated"],"extensions":{"code":"UNAUTHORIZED"}}]}"#, .settings(mode: .always, forwarding: .upnp)),
        ]
        let client = client(with: cases.map { .init(200, $0.0) })
        for (_, expected) in cases {
            let reading = try await client.readRemoteAccess(for: profile)
            XCTAssertEqual(reading.content, expected)
        }
    }

    func testOnlyExactPathlessMissingRootReturnsUnsupported() async throws {
        let client = client(with: [
            .init(400, unsupported),
            .init(200, unsupported),
            .init(400, #"{"errors":[{"message":"Cannot query field \"other\" on type \"Query\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#),
            .init(400, #"{"errors":[{"path":["remoteAccess"],"message":"Cannot query field \"remoteAccess\" on type \"Query\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#),
            .init(400, #"{"errors":[{"message":"Cannot query field \"remoteAccess\" on type \"Query\"."}]}"#),
            .init(400, #"{"errors":[{"message":"Invalid selection","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}"#),
            .init(400, installed),
            .init(200, #"{"data":{"remoteAccess":null}}"#),
            .init(200, #"{"data":{"remoteAccess":{"accessType":"ALWAYS"}},"errors":[{"path":["remoteAccess"]}]}"#),
        ])
        for _ in 0..<2 {
            let reading = try await client.readRemoteAccess(for: profile)
            XCTAssertEqual(reading.content, .unsupported)
        }
        for _ in 0..<7 { await expectError(RemoteAccessReadError.unavailable, client: client) }
    }

    func testPermissionAndAuthenticationTakePrecedence() async {
        let denialWithValidation = """
            {"errors":[{"message":"Cannot query field \\"remoteAccess\\" on type \\"Query\\".","extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}},
            {"extensions":{"code":"FORBIDDEN"}}]}
            """
        let client = client(with: [
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["remoteAccess","accessType"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(400, denialWithValidation),
            .init(401, ""),
            .init(200, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}},{"path":["remoteAccess"],"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
        ])
        for _ in 0..<3 { await expectError(RemoteAccessReadError.permissionRequired, client: client) }
        for _ in 0..<2 { await expectError(UnraidError.rejectedKey, client: client) }
    }

    func testUnsupportedReplacesOldReadingButFailedRefreshRetainsIt() async throws {
        let client = client(with: [.init(200, installed), .init(500, ""), .init(400, unsupported)])
        let state = FunraidState(remoteAccessReader: { try await client.readRemoteAccess(for: $0) })
        state.setProfile(profile, reading: nil)
        await state.remoteAccess.refresh(for: state.profile)
        let original = try XCTUnwrap(state.remoteAccess.reading)

        await state.remoteAccess.refresh(for: state.profile)
        XCTAssertEqual(state.remoteAccess.reading, original)
        XCTAssertEqual(state.remoteAccess.error as? RemoteAccessReadError, .unavailable)

        await state.remoteAccess.refresh(for: state.profile)
        XCTAssertEqual(state.remoteAccess.reading?.content, .unsupported)
        XCTAssertNil(state.remoteAccess.error)
    }

    func testProfileChangeClearsSnapshotAndIgnoresLateResponse() async throws {
        let old = RemoteAccessReading(content: .settings(mode: .always, forwarding: .upnp), fetchedAt: .distantPast)
        let new = RemoteAccessReading(content: .unsupported, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState(remoteAccessReader: { try await held.read($0) })
        state.setProfile(profile, reading: nil)
        await state.remoteAccess.refresh(for: state.profile)
        await state.remoteAccess.refresh(for: state.profile)
        let late = Task { await state.remoteAccess.refresh(for: state.profile) }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.remoteAccess.reading)
        XCTAssertNil(state.remoteAccess.error)
        await state.remoteAccess.refresh(for: state.profile)
        await held.release()
        await late.value
        XCTAssertEqual(state.remoteAccess.reading, new)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.readRemoteAccess(for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}
