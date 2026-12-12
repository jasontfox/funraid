import Foundation
import XCTest
@testable import Funraid

@MainActor
final class ServerSettingsTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")
    private let identity = #"{"data":{"vars":{"name":"Tower","comment":" Home server's files ","sysModel":"Custom"}}}"#
    private let licensed = #"{"data":{"registration":{"type":"BASIC","state":"BASIC","expiration":"0","updateExpiration":null}}}"#

    func testSeparateQueriesUseTheSavedEndpointAndKey() async throws {
        let client = client(with: [
            .init(200, identity),
            .init(200, licensed),
            .init(200, #"{"data":{"systemTime":{"timeZone":"America/New_York","useNtp":false}}}"#),
            .init(200, #"{"data":{"me":{"roles":["VIEWER"," GUEST ","ADMIN","VIEWER","Future"]}}}"#),
        ])
        let reading = try await client.readServerSettings(.identity, for: profile)
        XCTAssertEqual(reading.content, .identity(.init(name: "Tower", description: " Home server's files ", model: "Custom")))
        XCTAssertFalse(reading.isPartial)
        let license = try await client.readServerSettings(.license, for: profile)
        XCTAssertEqual(license.content, .license(.init(plan: "Basic", state: "Registered", expiration: nil, updateExpiration: nil)))
        XCTAssertFalse(license.isPartial)
        let time = try await client.readServerSettings(.time, for: profile)
        XCTAssertEqual(time.content, .time(zone: "America/New_York", synchronizationEnabled: false))
        let roles = try await client.readServerSettings(.roles, for: profile)
        XCTAssertEqual(roles.content, .roles(["Admin", "Future", "Guest", "Viewer"]))
        XCTAssertFalse(roles.isPartial)

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 4)
        XCTAssertTrue(requests.allSatisfy {
            $0.httpMethod == "POST" && $0.url == profile.graphQLEndpoint
                && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        let queries = try requests.map {
            try JSONDecoder().decode([String: String].self, from: XCTUnwrap($0.httpBody))["query"]
        }
        XCTAssertEqual(queries, [
            "query FunraidServerIdentity { vars { name comment sysModel } }",
            "query FunraidRegistration { registration { type state expiration updateExpiration } }",
            "query FunraidTimeSettings { systemTime { timeZone useNtp } }",
            "query FunraidAPIRoles { me { roles } }",
        ])
    }

    func testIdentityPreservesEmptyStringsAndValidSiblings() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"vars":{"name":"Tower-2.lab","comment":"","sysModel":""}},"errors":[{"path":["me"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"data":{"vars":{"name":"Tower","comment":null,"sysModel":19}}}"#),
            .init(200, #"{"data":{"vars":{"name":"Tower","comment":"Present","sysModel":"Custom"}},"errors":[{"path":["vars","comment"],"extensions":{"code":"FORBIDDEN"}}]}"#),
        ])
        let empty = try await client.readServerSettings(.identity, for: profile)
        XCTAssertEqual(empty.content, .identity(.init(name: "Tower-2.lab", description: "", model: "")))
        XCTAssertFalse(empty.isPartial)
        XCTAssertFalse(empty.requiresPermission)

        let malformed = try await client.readServerSettings(.identity, for: profile)
        XCTAssertEqual(malformed.content, .identity(.init(name: "Tower", description: nil, model: nil)))
        XCTAssertTrue(malformed.isPartial)
        XCTAssertFalse(malformed.requiresPermission)

        let denied = try await client.readServerSettings(.identity, for: profile)
        XCTAssertEqual(denied.content, .identity(.init(name: "Tower", description: nil, model: "Custom")))
        XCTAssertTrue(denied.isPartial)
        XCTAssertTrue(denied.requiresPermission)
    }

    func testIdentityRequiresAnEligibleHostnameForACompleteBaseline() {
        XCTAssertTrue(ServerIdentity(name: "ABCDEFGHIJKLMN1", description: "", model: "").isComplete)
        for name in ["", "ABCDEFGHIJKLMN10", "Tower-", "Tower.", "Tower_1", "Töwer", "Tower\n"] {
            XCTAssertFalse(ServerIdentity(name: name, description: "", model: "").isComplete, name.debugDescription)
        }
    }

    func testDescriptionValidationAndExactUnicodeComparison() {
        let baseline = ServerIdentity(name: "Tower", description: "\u{e9}", model: "")
        var edit = ServerDescriptionEdit(baseline: baseline, draft: "e\u{301}")
        XCTAssertTrue(edit.canSave)
        edit.draft = ""
        XCTAssertTrue(edit.canSave)
        edit.draft = String(repeating: "😀", count: 32)
        XCTAssertTrue(edit.canSave)
        edit.draft += " "
        XCTAssertFalse(edit.canSave)
        for text in ["a\nb", "a\rb", "a\\b", "a\"b", "a\u{2028}b"] {
            edit.draft = text
            XCTAssertFalse(edit.canSave, text.debugDescription)
        }
    }

    func testDescriptionMutationKeepsExactTextAndOmitsModel() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"updateServerIdentity":{"name":"Tower","comment":" Café's files "}}}"#),
        ])
        try await client.updateServerDescription(" Café's files ", name: "Tower", for: profile)
        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["variables"] as? [String: String], ["name": "Tower", "comment": " Café's files "])
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        XCTAssertFalse(try XCTUnwrap(body["query"] as? String).contains("sysModel"))
    }

    func testDescriptionConflictPreservesDraftAndAmbiguousWriteUsesReadback() async throws {
        let latest = #"{"data":{"vars":{"name":"Tower","comment":"Another editor","sysModel":"Custom"}}}"#
        let confirmed = #"{"data":{"vars":{"name":"Tower","comment":"My draft","sysModel":"Custom"}}}"#
        let client = client(with: [
            .init(200, identity),
            .init(200, #"{"data":{"array":{"state":"STARTED"}}}"#),
            .init(200, latest),
            .init(200, #"{"data":{"array":{"state":"STARTED"}}}"#),
            .init(200, latest),
            .init(200, #"{"data":{"updateServerIdentity":{"name":"Tower","comment":"Malformed acknowledgment"}}}"#),
            .init(200, confirmed),
        ])
        let state = descriptionState(client)
        await state.reloadDescriptionIdentity()
        state.beginDescriptionEdit()
        state.changeDescriptionDraft("My draft")
        let first = try XCTUnwrap(state.saveDescription())
        XCTAssertNil(state.saveDescription())
        await first.value
        XCTAssertEqual(FixtureProtocol.requests.count, 3)
        XCTAssertEqual(state.descriptionEdit?.error, .conflict)
        XCTAssertEqual(state.descriptionEdit?.draft, "My draft")
        XCTAssertNil(state.saveDescription())

        state.acknowledgeDescriptionBaseline()
        let second = try XCTUnwrap(state.saveDescription())
        await second.value
        XCTAssertNil(state.descriptionEdit)
        XCTAssertEqual(FixtureProtocol.requests.count, 7)
        XCTAssertEqual(state.serverSettings[.identity]?.reading?.content,
                       .identity(.init(name: "Tower", description: "My draft", model: "Custom")))
    }

    func testDescriptionBlockedArrayChecksDoNotReadIdentityOrWrite() async throws {
        let client = client(with: [
            .init(200, identity),
            .init(200, #"{"data":{"array":{"state":"STOPPED"}}}"#),
            .init(200, #"{"data":{"array":{"state":"STARTED"}},"errors":[{"path":["array","state"]}]}"#),
            .init(403, ""),
            .init(401, ""),
        ])
        let state = descriptionState(client)
        await state.reloadDescriptionIdentity()
        state.beginDescriptionEdit()
        state.changeDescriptionDraft("My draft")
        let failures: [ServerDescriptionError] = [
            .arrayNotStarted, .arrayUnavailable, .permissionRequired("ARRAY:READ_ANY"), .rejectedKey,
        ]
        for failure in failures {
            let attempt = try XCTUnwrap(state.saveDescription())
            await attempt.value
            XCTAssertEqual(state.descriptionEdit?.error, failure)
        }
        XCTAssertEqual(FixtureProtocol.requests.count, 5)
    }

    func testDescriptionMutationDenialAndFailedReadbackKeepDraft() async throws {
        let started = #"{"data":{"array":{"state":"STARTED"}}}"#
        let client = client(with: [
            .init(200, identity), .init(200, started), .init(200, identity),
            .init(200, #"{"errors":[{"path":["updateServerIdentity"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, started), .init(200, identity),
            .init(200, #"{"data":{"updateServerIdentity":{"name":"Tower","comment":"My draft"}}}"#),
            .init(500, ""), .init(200, identity),
        ])
        let state = descriptionState(client)
        await state.reloadDescriptionIdentity()
        state.beginDescriptionEdit()
        state.changeDescriptionDraft("My draft")

        let denied = try XCTUnwrap(state.saveDescription())
        await denied.value
        XCTAssertEqual(state.descriptionEdit?.error, .permissionRequired("SERVERS:UPDATE_ANY"))
        XCTAssertEqual(FixtureProtocol.requests.count, 4)

        let ambiguous = try XCTUnwrap(state.saveDescription())
        await ambiguous.value
        XCTAssertEqual(state.descriptionEdit?.error, .unconfirmed)
        XCTAssertNotNil(state.serverSettings[.identity]?.reading)
        XCTAssertNotNil(state.serverSettings[.identity]?.error)
        XCTAssertFalse(state.canAcknowledgeDescriptionBaseline)
        XCTAssertNil(state.saveDescription())

        await state.reloadDescriptionIdentity()
        XCTAssertTrue(state.canAcknowledgeDescriptionBaseline)
        XCTAssertNil(state.saveDescription())
        state.acknowledgeDescriptionBaseline()
        XCTAssertEqual(state.descriptionEdit?.draft, "My draft")
        XCTAssertEqual(state.descriptionEdit?.canSave, true)
    }

    func testProfileChangeDuringDescriptionPreflightPreventsWrite() async throws {
        let old = ServerSettingsReading(
            content: .identity(.init(name: "Tower", description: "", model: "Old")), isPartial: false, fetchedAt: .now
        )
        let new = ServerSettingsReading(
            content: .identity(.init(name: "Replacement", description: "", model: "New")), isPartial: false, fetchedAt: .now
        )
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState(
            serverSettingsReader: { _, profile in try await held.read(profile) },
            descriptionArrayCheck: { _ in },
            descriptionWriter: { _, _, _ in XCTFail("A replaced profile must not send a write") }
        )
        state.setProfile(profile, reading: nil)
        await state.reloadDescriptionIdentity()
        state.beginDescriptionEdit()
        state.changeDescriptionDraft("My draft")
        await state.reloadDescriptionIdentity()

        let save = try XCTUnwrap(state.saveDescription())
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        await state.reloadDescriptionIdentity()
        await held.release()
        await save.value
        XCTAssertNil(state.descriptionEdit)
        XCTAssertFalse(state.isSavingDescription)
        XCTAssertEqual(state.serverSettings[.identity]?.reading, new)
    }

    func testRegistrationNullPlanLabelsAndDateBoundaries() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"registration":null}}"#),
            .init(200, #"{"data":{"registration":{"type":"TRIAL","state":"TRIAL","expiration":"1704067200000","updateExpiration":"253402300799999"}}}"#),
            .init(200, #"{"data":{"registration":{"type":" FUTURE ","state":"EEXPIRED","expiration":"253402300800000","updateExpiration":"bad"}}}"#),
            .init(200, #"{"data":{"registration":{"type":"INVALID","state":"EGUID","expiration":97,"updateExpiration":null}}}"#),
        ])
        let empty = try await client.readServerSettings(.license, for: profile)
        XCTAssertEqual(empty.content, .license(nil))
        XCTAssertFalse(empty.isPartial)

        let valid = try await client.readServerSettings(.license, for: profile)
        let expiration = Date(timeIntervalSince1970: 1_704_067_200)
        let limit = Date(timeIntervalSince1970: 253_402_300_799.999)
        XCTAssertEqual(valid.content, .license(.init(plan: "Trial", state: "Trial", expiration: expiration, updateExpiration: limit)))
        XCTAssertFalse(valid.isPartial)
        XCTAssertEqual(ServerLicense.formattedDate(expiration),
                       expiration.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt)))

        let future = try await client.readServerSettings(.license, for: profile)
        XCTAssertEqual(future.content, .license(.init(plan: "FUTURE", state: "Expired", expiration: nil, updateExpiration: nil)))
        XCTAssertTrue(future.isPartial)
        let invalid = try await client.readServerSettings(.license, for: profile)
        XCTAssertEqual(invalid.content, .license(.init(plan: "Invalid", state: "EGUID", expiration: nil, updateExpiration: nil)))
        XCTAssertTrue(invalid.isPartial)
        XCTAssertEqual(ServerLicense.planNames, [
            "BASIC": "Basic", "PLUS": "Plus", "PRO": "Pro", "STARTER": "Starter",
            "UNLEASHED": "Unleashed", "LIFETIME": "Lifetime", "TRIAL": "Trial", "INVALID": "Invalid",
        ])
    }

    func testPartialFieldsPreserveSiblingsAndIgnoreUnrelatedErrors() async throws {
        let client = client(with: [
            .init(200, """
                {"data":{"registration":{"type":"PLUS","state":"PLUS","expiration":"10000"}},
                 "errors":[{"path":["registration","expiration"]}]}
                """),
            .init(200, """
                {"data":{"systemTime":{"timeZone":"UTC","useNtp":"yes"}},
                 "errors":[{"path":["registration"],"extensions":{"code":"FORBIDDEN"}}]}
                """),
            .init(200, """
                {"data":{"me":{"roles":["CONNECT","VIEWER",99,"","Admin","ADMIN","Unknown"]}},
                 "errors":[{"path":["me","roles",1]}]}
                """),
            .init(200, #"{"data":{"me":{"roles":[]}}}"#),
        ])
        let license = try await client.readServerSettings(.license, for: profile)
        XCTAssertEqual(license.content, .license(.init(plan: "Plus", state: "Registered", expiration: nil, updateExpiration: nil)))
        XCTAssertTrue(license.isPartial)
        let time = try await client.readServerSettings(.time, for: profile)
        XCTAssertEqual(time.content, .time(zone: "UTC", synchronizationEnabled: nil))
        XCTAssertTrue(time.isPartial)
        let roles = try await client.readServerSettings(.roles, for: profile)
        XCTAssertEqual(roles.content, .roles(["Admin", "Connect", "Unknown"]))
        XCTAssertTrue(roles.isPartial)
        let emptyRoles = try await client.readServerSettings(.roles, for: profile)
        XCTAssertEqual(emptyRoles.content, .roles([]))
        XCTAssertFalse(emptyRoles.isPartial)
    }

    func testRejectsMissingMalformedAndErrorAffectedRoots() async {
        let cases: [(ServerSettingsGroup, String)] = [
            (.identity, #"{"data":{"vars":{"name":null,"comment":null}}}"#),
            (.identity, #"{"data":{"vars":{"name":"Tower","comment":"Present","sysModel":"Custom"}},"errors":[{"path":["vars"]}]}"#),
            (.license, #"{"data":{}}"#),
            (.license, #"{"data":{"registration":12}}"#),
            (.license, #"{"data":{"registration":null},"errors":[{"path":["registration","state"]}]}"#),
            (.time, #"{"data":{"systemTime":{"timeZone":"","useNtp":2}}}"#),
            (.time, #"{"data":{"systemTime":{"timeZone":"UTC","useNtp":true}},"errors":[{"path":["systemTime"]}]}"#),
            (.roles, #"{"data":{"me":{"roles":[" "]}}}"#),
            (.roles, #"{"data":{"me":{"roles":[]}},"errors":[{"path":["me","roles",0]}]}"#),
        ]
        for (group, json) in cases {
            let client = client(with: [.init(200, json)])
            await expectError(ServerSettingsReadError.unavailable(group), group: group, client: client)
        }
    }

    func testDenialUsesOperationGrantAndRejectedKeyTakesPrecedence() async {
        let client = client(with: [
            .init(200, #"{"data":{"vars":null},"errors":[{"path":["vars"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(403, ""),
            .init(400, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(200, #"{"errors":[{"path":["me","roles",0],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(200, #"{"errors":[{"extensions":{"code":"FORBIDDEN"}},{"path":["me"],"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
            .init(401, ""),
            .init(400, licensed),
        ])
        for group in ServerSettingsGroup.allCases {
            await expectError(ServerSettingsReadError.permissionRequired(group), group: group, client: client)
        }
        await expectError(UnraidError.rejectedKey, group: .roles, client: client)
        await expectError(UnraidError.rejectedKey, group: .time, client: client)
        await expectError(ServerSettingsReadError.unavailable(.license), group: .license, client: client)
    }

    func testDeniedSectionStaysLocalAndRetryRestoresIt() async throws {
        let roles = ServerSettingsReading(content: .roles(["Viewer"]), isPartial: false, fetchedAt: .now)
        let reader = SettingsReader(roles: roles)
        let state = FunraidState(serverSettingsReader: { group, _ in try await reader.read(group) })
        state.setProfile(profile, reading: nil)
        await state.refreshServerSettings()
        XCTAssertEqual(state.serverSettings[.identity]?.reading?.content, .identity(.init(name: "Tower", description: "", model: "")))
        XCTAssertEqual(state.serverSettings[.license]?.reading?.content, .license(nil))
        XCTAssertEqual(state.serverSettings[.time]?.reading?.content, .time(zone: "UTC", synchronizationEnabled: true))
        XCTAssertEqual(state.serverSettings[.roles]?.error as? ServerSettingsReadError, .permissionRequired(.roles))
        let roleHolder = try XCTUnwrap(state.serverSettings[.roles])
        await roleHolder.refresh(for: state.profile)
        XCTAssertNil(roleHolder.error)
        XCTAssertEqual(roleHolder.reading, roles)
        let counts = await reader.counts
        XCTAssertEqual(counts, [.identity: 1, .license: 1, .time: 1, .roles: 2])
    }

    func testProfileReplacementClearsAllAndDiscardsLateResult() async throws {
        let original = ServerSettingsReading(content: .roles(["Previous"]), isPartial: false, fetchedAt: .distantPast)
        let updated = ServerSettingsReading(content: .roles(["New"]), isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: original, replacement: updated, replacementKey: replacement.apiKey)
        let state = FunraidState(serverSettingsReader: { group, profile in
            switch group {
            case .roles: try await held.read(profile)
            case .identity: ServerSettingsReading(content: .identity(.init(name: "Tower", description: "", model: "")), isPartial: false, fetchedAt: .now)
            case .license: ServerSettingsReading(content: .license(nil), isPartial: false, fetchedAt: .now)
            case .time: ServerSettingsReading(content: .time(zone: "UTC", synchronizationEnabled: false), isPartial: false, fetchedAt: .now)
            }
        })
        state.setProfile(profile, reading: nil)
        await state.refreshServerSettings()
        await state.refreshServerSettings()
        XCTAssertEqual(state.serverSettings[.roles]?.reading, original)
        XCTAssertEqual(state.serverSettings[.roles]?.error as? UnraidError, .timedOut)
        let late = Task { await state.refreshServerSettings() }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertTrue(state.serverSettings.values.allSatisfy { $0.reading == nil && $0.error == nil })
        await state.refreshServerSettings()
        await held.release()
        await late.value
        XCTAssertEqual(state.serverSettings[.roles]?.reading, updated)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func descriptionState(_ client: UnraidClient) -> FunraidState {
        let state = FunraidState(
            serverSettingsReader: { try await client.readServerSettings($0, for: $1) },
            descriptionArrayCheck: { try await client.checkDescriptionArrayState(for: $0) },
            descriptionWriter: { try await client.updateServerDescription($0, name: $1, for: $2) }
        )
        state.setProfile(profile, reading: nil)
        return state
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, group: ServerSettingsGroup, client: UnraidClient,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await client.readServerSettings(group, for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}

private actor SettingsReader {
    let roles: ServerSettingsReading
    private(set) var counts: [ServerSettingsGroup: Int] = [:]

    init(roles: ServerSettingsReading) { self.roles = roles }

    func read(_ group: ServerSettingsGroup) throws -> ServerSettingsReading {
        counts[group, default: 0] += 1
        switch group {
        case .identity:
            return ServerSettingsReading(content: .identity(.init(name: "Tower", description: "", model: "")), isPartial: false, fetchedAt: .now)
        case .license:
            return ServerSettingsReading(content: .license(nil), isPartial: false, fetchedAt: .now)
        case .time:
            return ServerSettingsReading(content: .time(zone: "UTC", synchronizationEnabled: true), isPartial: false, fetchedAt: .now)
        case .roles:
            guard counts[group] != 1 else { throw ServerSettingsReadError.permissionRequired(.roles) }
            return roles
        }
    }
}
