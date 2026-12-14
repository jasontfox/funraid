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

    func testWebGUIThemeReadUsesItsOwnOperationAndDecodesKnownAndUnavailableValues() async throws {
        let themes = WebGUITheme.allCases
        let unavailable = [
            #"{"data":{}}"#, #"{"data":{"display":null}}"#, #"{"data":{"display":{}}}"#,
            #"{"data":{"display":{"theme":null}}}"#, #"{"data":{"display":{"theme":"future"}}}"#,
            #"{"data":{"display":{"theme":42}}}"#,
        ]
        let client = client(with: themes.map { .init(200, #"{"data":{"display":{"theme":"\#($0.rawValue)"}}}"#) }
                            + unavailable.map { .init(200, $0) })
        for expected in themes.map(Optional.some) + unavailable.map({ _ in nil as WebGUITheme? }) {
            let reading = try await client.readServerSettings(.webGUI, for: profile)
            XCTAssertEqual(reading.content, .webGUI(expected))
        }
        let request = try XCTUnwrap(FixtureProtocol.requests.first)
        XCTAssertEqual(request.url, profile.graphQLEndpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
        let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, ["query": "query FunraidWebGUITheme { display { theme } }"])
    }

    func testSetWebGUIThemeSendsTypedVariableAndRequiresExactAcknowledgment() async throws {
        let themes = WebGUITheme.allCases
        let client = client(with: themes.map {
            .init(200, #"{"data":{"customization":{"setTheme":{"name":"\#($0.rawValue)"}}}}"#)
        })
        for theme in themes {
            try await client.setWebGUITheme(theme, for: profile)
        }
        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, themes.count)
        for (request, theme) in zip(requests, themes) {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url, profile.graphQLEndpoint)
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), profile.apiKey)
            let data = try XCTUnwrap(request.httpBody)
            let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(packet.keys), ["query", "variables"])
            XCTAssertEqual(packet["variables"] as? [String: String], ["theme": theme.rawValue])
            XCTAssertEqual(packet["query"] as? String, """
                mutation FunraidSetWebGUITheme($theme: ThemeName!) {
                  customization { setTheme(theme: $theme) { name } }
                }
                """)
        }
    }

    func testSetWebGUIThemeClassifiesRejectionDenialAndUncertainAcknowledgments() async {
        let client = client(with: [
            .init(401, ""),
            .init(200, #"{"errors":[{"path":["customization","setTheme"],"extensions":{"code":"UNAUTHENTICATED"},"message":"Private detail"}]}"#),
            .init(403, ""),
            .init(200, #"{"errors":[{"path":["customization"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(400, #"{"errors":[{"path":["customization","setTheme"],"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(200, #"{"data":{"customization":{"setTheme":null}}}"#),
            .init(200, #"{"data":{"customization":{"setTheme":{}}}}"#),
            .init(200, #"{"data":{"customization":{"setTheme":{"name":"Azure"}}}}"#),
            .init(200, #"{"data":{"customization":{"setTheme":{"name":"white"}}}}"#),
            .init(200, #"{"data":{"customization":{"setTheme":{"name":"azure"}}},"errors":[{"path":["customization","setTheme","name"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(500, ""),
        ])
        for _ in 0..<2 { await expectThemeWriteError(UnraidError.rejectedKey, client: client) }
        for _ in 0..<3 { await expectThemeWriteError(WebGUIThemeSaveIssue.permissionRequired, client: client) }
        for _ in 0..<6 { await expectThemeWriteError(WebGUIThemeSaveIssue.unconfirmed, client: client) }
        XCTAssertEqual(FixtureProtocol.requests.count, 11)
    }

    func testSetWebGUIThemeTransportFailureIsUnconfirmed() async {
        let client = client(with: []) // With no response, the fixture closes the connection.
        await expectThemeWriteError(WebGUIThemeSaveIssue.unconfirmed, client: client)
        XCTAssertEqual(FixtureProtocol.requests.count, 1)
    }

    private func expectThemeWriteError<Failure: Error & Equatable>(
        _ expected: Failure, client: UnraidClient, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            try await client.setWebGUITheme(.azure, for: profile)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
            XCTAssertFalse(error.localizedDescription.contains("Private detail"), file: file, line: line)
        }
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
            .init(200, #"{"errors":[{"path":["display","theme"],"extensions":{"code":"FORBIDDEN"}}]}"#),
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
        XCTAssertEqual(state.serverSettings[.webGUI]?.error as? ServerSettingsReadError, .permissionRequired(.webGUI))
        let roleHolder = try XCTUnwrap(state.serverSettings[.roles])
        await roleHolder.refresh(for: state.profile)
        XCTAssertNil(roleHolder.error)
        XCTAssertEqual(roleHolder.reading, roles)
        let counts = await reader.counts
        XCTAssertEqual(counts, [.identity: 1, .license: 1, .time: 1, .roles: 2, .webGUI: 1])
    }

    func testProfileReplacementClearsAllAndDiscardsLateResult() async throws {
        let original = ServerSettingsReading(content: .roles(["Previous"]), isPartial: false, fetchedAt: .distantPast)
        let updated = ServerSettingsReading(content: .roles(["New"]), isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: original, replacement: updated, replacementKey: replacement.apiKey)
        let state = FunraidState(serverSettingsReader: { group, profile in
            switch group {
            case .roles: try await held.read(profile)
            case .webGUI: ServerSettingsReading(content: .webGUI(.black), isPartial: false, fetchedAt: .now)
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

    func testThemePreservesDraftOnRefreshAndStopsAtPreflightConflict() async throws {
        let fixture = ThemeScript(steps: [{ .black }, { .black }, { .gray }, { .gray }, { .azure }])
        let state = themeState(fixture)
        await state.refreshWebGUITheme()
        state.selectWebGUITheme(.azure)
        await state.refreshServerSettings(manual: true)
        XCTAssertEqual(state.confirmedWebGUITheme, .black)
        XCTAssertEqual(state.webGUIThemeDraft, .azure)

        let conflict = try XCTUnwrap(state.saveWebGUITheme())
        await conflict.value
        XCTAssertEqual(state.confirmedWebGUITheme, .gray)
        XCTAssertEqual(state.webGUIThemeDraft, .azure)
        XCTAssertEqual(state.webGUIThemeSaveIssue, .changedOnServer)
        let beforeRetry = await fixture.writes
        XCTAssertTrue(beforeRetry.isEmpty)

        let save = try XCTUnwrap(state.saveWebGUITheme())
        await save.value
        XCTAssertEqual(state.confirmedWebGUITheme, .azure)
        XCTAssertNil(state.webGUIThemeDraft)
        XCTAssertNil(state.webGUIThemeSaveIssue)
        XCTAssertTrue(state.savedWebGUIThemeNeedsReload)
        let writes = await fixture.writes
        XCTAssertEqual(writes, [.azure])
    }

    func testThemePreflightFailuresKeepDraftAndSendNoWrite() async throws {
        let failures: [@Sendable () async throws -> WebGUITheme?] = [
            { throw UnraidError.timedOut },
            { throw ServerSettingsReadError.permissionRequired(.webGUI) },
            { throw UnraidError.rejectedKey },
            { nil },
        ]
        for failure in failures {
            let fixture = ThemeScript(steps: [{ .black }, failure, { .black }])
            let state = themeState(fixture)
            await state.refreshWebGUITheme()
            state.selectWebGUITheme(.white)
            let save = try XCTUnwrap(state.saveWebGUITheme())
            await save.value
            XCTAssertEqual(state.webGUIThemeDraft, .white)
            XCTAssertNil(state.saveWebGUITheme())
            let writes = await fixture.writes
            XCTAssertTrue(writes.isEmpty)
            await state.refreshWebGUITheme()
            XCTAssertTrue(state.canSaveWebGUITheme)
        }
    }

    func testThemeDefiniteWriteDenialDoesNotReadBack() async throws {
        let failures: [(any Error, WebGUIThemeSaveIssue)] = [
            (WebGUIThemeSaveIssue.permissionRequired, .permissionRequired),
            (UnraidError.rejectedKey, .rejectedKey),
        ]
        for (failure, issue) in failures {
            let fixture = ThemeScript(steps: [{ .black }, { .black }], writeError: failure)
            let state = themeState(fixture)
            await state.refreshWebGUITheme()
            state.selectWebGUITheme(.gray)
            let save = try XCTUnwrap(state.saveWebGUITheme())
            await save.value
            XCTAssertEqual(state.webGUIThemeSaveIssue, issue)
            XCTAssertEqual(state.confirmedWebGUITheme, .black)
            XCTAssertEqual(state.webGUIThemeDraft, .gray)
            XCTAssertNil(state.saveWebGUITheme())
            let reads = await fixture.readCount
            let writes = await fixture.writes
            XCTAssertEqual(reads, 2)
            XCTAssertEqual(writes, [.gray])
        }
    }

    func testThemeUnconfirmedReadbackRequiresKnownManualRefreshAndAnotherSave() async throws {
        let outcomes: [(@Sendable () async throws -> WebGUITheme?, WebGUITheme?)] = [
            ({ .white }, .white), ({ nil }, nil), ({ throw UnraidError.timedOut }, .black),
        ]
        for (readback, visibleTheme) in outcomes {
            let fixture = ThemeScript(steps: [
                { .black }, { .black }, readback, { .black }, { nil }, { .black }
            ], writeError: WebGUIThemeSaveIssue.unconfirmed)
            let state = themeState(fixture)
            await state.refreshWebGUITheme()
            state.selectWebGUITheme(.gray)
            let save = try XCTUnwrap(state.saveWebGUITheme())
            await save.value
            XCTAssertEqual(state.confirmedWebGUITheme, visibleTheme)
            XCTAssertEqual(state.webGUIThemeDraft, .gray)
            XCTAssertEqual(state.webGUIThemeSaveIssue, .unconfirmed)
            XCTAssertNil(state.saveWebGUITheme())

            await state.refreshServerSettings()
            XCTAssertFalse(state.canSaveWebGUITheme)
            await state.refreshWebGUITheme()
            XCTAssertFalse(state.canSaveWebGUITheme)
            await state.refreshServerSettings(manual: true)
            XCTAssertTrue(state.canSaveWebGUITheme)
            XCTAssertEqual(state.webGUIThemeDraft, .gray)
            let writes = await fixture.writes
            XCTAssertEqual(writes, [.gray])
        }
    }

    func testSupersededThemeRecoveryCannotClearNewSaveIssue() async throws {
        let delayedRecovery = HeldTestOperation<WebGUITheme>()
        let fixture = ThemeScript(
            steps: [{ .black }, { .black }, { .black }, { await delayedRecovery.run() }, { .black }, { .black }, { .white }],
            writeError: WebGUIThemeSaveIssue.unconfirmed
        )
        let state = themeState(fixture)
        await state.refreshWebGUITheme()
        state.selectWebGUITheme(.gray)
        let firstSave = try XCTUnwrap(state.saveWebGUITheme())
        await firstSave.value
        XCTAssertEqual(state.webGUIThemeSaveIssue, .unconfirmed)

        let olderRefresh = Task { await state.refreshWebGUITheme() }
        await delayedRecovery.waitForStart()
        await state.refreshWebGUITheme()
        XCTAssertTrue(state.canSaveWebGUITheme)
        let newSave = try XCTUnwrap(state.saveWebGUITheme())
        await newSave.value
        XCTAssertEqual(state.webGUIThemeSaveIssue, .unconfirmed)
        XCTAssertEqual(state.confirmedWebGUITheme, .white)

        await delayedRecovery.finish(.black)
        await olderRefresh.value
        XCTAssertEqual(state.webGUIThemeSaveIssue, .unconfirmed)
        XCTAssertEqual(state.confirmedWebGUITheme, .white)
        XCTAssertEqual(state.webGUIThemeDraft, .gray)
        XCTAssertFalse(state.canSaveWebGUITheme)
    }

    func testThemeSaveRejectsDuplicateTapsAndSupersedesOlderRead() async throws {
        let oldRead = HeldTestOperation<WebGUITheme>()
        let write = HeldTestOperation<Void>()
        let readback = HeldTestOperation<WebGUITheme>()
        let fixture = ThemeScript(steps: [{ .black }, { .black }, { await oldRead.run() }, { await readback.run() }])
        let state = themeState(fixture) { _, _ in
            await write.run()
            throw WebGUIThemeSaveIssue.unconfirmed
        }
        await state.refreshWebGUITheme()
        state.selectWebGUITheme(.azure)
        let save = try XCTUnwrap(state.saveWebGUITheme())
        XCTAssertTrue(state.isSavingWebGUITheme)
        XCTAssertNil(state.saveWebGUITheme())
        await write.waitForStart()
        let manualRefresh = Task { await state.refreshWebGUITheme() }
        await oldRead.waitForStart()
        XCTAssertEqual(state.confirmedWebGUITheme, .black)
        await write.finish(())
        await readback.waitForStart()
        XCTAssertNil(state.saveWebGUITheme())
        await readback.finish(.azure)
        await save.value
        XCTAssertFalse(state.isSavingWebGUITheme)
        XCTAssertNil(state.webGUIThemeDraft)
        XCTAssertTrue(state.savedWebGUIThemeNeedsReload)
        await oldRead.finish(.white)
        await manualRefresh.value
        XCTAssertEqual(state.confirmedWebGUITheme, .azure)
    }

    func testThemeProfileChangeDuringPreflightCancelsBeforeWriting() async throws {
        let preflight = HeldTestOperation<WebGUITheme>()
        let fixture = ThemeScript(steps: [{ .black }, { await preflight.run() }, { .white }])
        let state = themeState(fixture)
        await state.refreshWebGUITheme()
        state.selectWebGUITheme(.azure)
        let save = try XCTUnwrap(state.saveWebGUITheme())
        await preflight.waitForStart()
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        state.setProfile(replacement, reading: nil)
        XCTAssertTrue(save.isCancelled)
        XCTAssertNil(state.webGUIThemeDraft)
        XCTAssertNil(state.confirmedWebGUITheme)
        await state.refreshWebGUITheme()
        await preflight.finish(.black)
        await save.value
        XCTAssertEqual(state.confirmedWebGUITheme, .white)
        let writes = await fixture.writes
        XCTAssertTrue(writes.isEmpty)
    }

    func testThemeProfileChangeDuringWriteIgnoresLateResult() async throws {
        let write = HeldTestOperation<Void>()
        let fixture = ThemeScript(steps: [{ .black }, { .black }, { .white }])
        let expectedProfile = profile
        let state = themeState(fixture) { theme, profile in
            XCTAssertEqual(theme, .azure)
            XCTAssertEqual(profile.apiKey, expectedProfile.apiKey)
            await write.run()
            throw WebGUIThemeSaveIssue.permissionRequired
        }
        await state.refreshWebGUITheme()
        state.selectWebGUITheme(.azure)
        let save = try XCTUnwrap(state.saveWebGUITheme())
        await write.waitForStart()
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        state.setProfile(replacement, reading: nil)
        XCTAssertTrue(save.isCancelled)
        XCTAssertFalse(state.isSavingWebGUITheme)
        await state.refreshWebGUITheme()
        await write.finish(())
        await save.value
        XCTAssertEqual(state.confirmedWebGUITheme, .white)
        XCTAssertNil(state.webGUIThemeDraft)
        XCTAssertNil(state.webGUIThemeSaveIssue)
        let reads = await fixture.readCount
        XCTAssertEqual(reads, 3)
    }

    private func themeState(
        _ fixture: ThemeScript, writer: (@Sendable (WebGUITheme, ServerProfile) async throws -> Void)? = nil
    ) -> FunraidState {
        let state = FunraidState(
            serverSettingsReader: { group, _ in
                guard group == .webGUI else { throw ServerSettingsReadError.unavailable(group) }
                return try await fixture.read()
            },
            webGUIThemeWriter: writer ?? { theme, _ in try await fixture.write(theme) }
        )
        state.setProfile(profile, reading: nil)
        return state
    }

    func testThemeSavePreservesTransportCancellation() async {
        let client = client(with: [.init(failure: .cancelled)])
        do {
            try await client.setWebGUITheme(.azure, for: profile)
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
        case .webGUI:
            throw ServerSettingsReadError.permissionRequired(.webGUI)
        case .roles:
            guard counts[group] != 1 else { throw ServerSettingsReadError.permissionRequired(.roles) }
            return roles
        }
    }
}


private actor ThemeScript {
    private var steps: [@Sendable () async throws -> WebGUITheme?]
    private let writeError: (any Error)?
    private(set) var readCount = 0
    private(set) var writes: [WebGUITheme] = []

    init(steps: [@Sendable () async throws -> WebGUITheme?], writeError: (any Error)? = nil) {
        self.steps = steps
        self.writeError = writeError
    }

    func read() async throws -> ServerSettingsReading {
        readCount += 1
        guard !steps.isEmpty else { throw UnraidError.unexpectedResponse }
        let theme = try await steps.removeFirst()()
        return .init(content: .webGUI(theme), isPartial: false, fetchedAt: .now)
    }

    func write(_ theme: WebGUITheme) throws {
        writes.append(theme)
        if let writeError { throw writeError }
    }
}
