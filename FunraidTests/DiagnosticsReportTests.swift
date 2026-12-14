import Foundation
import XCTest
@testable import Funraid

final class DiagnosticsReportTests: XCTestCase {
    private let now = ContinuousClock.now
    private let iOSVersion = OperatingSystemVersion(majorVersion: 26, minorVersion: 5, patchVersion: 0)
    private var environment: DiagnosticEnvironment {
        DiagnosticEnvironment(appVersion: "1.2.3", appBuild: "42", iOSVersion: iOSVersion)
    }

    func testEmptyReportAndMetadataAllowlist() {
        let history = DiagnosticHistory()
        let report = history.makeReport(environment: environment, at: now)

        XCTAssertTrue(history.isEmpty)
        XCTAssertEqual(report.recipient, "funraid.dev@gmail.com")
        XCTAssertEqual(report.subject, "Funraid diagnostics")
        XCTAssertEqual(report.body, """
            Funraid diagnostics format 1
            Funraid version: 1.2.3
            Funraid build: 42
            iOS version: 26.5.0

            Recent failures
            No reportable errors recorded.

            """)

        let invalidValues: [String?] = [
            nil, "", "1234567890", "-1", "+1", "1.2.3.4", " 1", "1\n", "１", "١",
            "1..2", ".1", "1.", "42-beta", "42\nAuthorization: test-token"
        ]
        for value in invalidValues {
            let invalid = DiagnosticEnvironment(appVersion: value, appBuild: value, iOSVersion: iOSVersion)
            let body = history.makeReport(environment: invalid, at: now).body
            XCTAssertTrue(body.contains("Funraid version: Unavailable\nFunraid build: Unavailable\n"))
        }

        let limits = DiagnosticEnvironment(
            appVersion: "123456789.012345678.000000000",
            appBuild: "0.42",
            iOSVersion: .init(majorVersion: 0, minorVersion: 999_999_999, patchVersion: 0)
        )
        let limitsBody = history.makeReport(environment: limits, at: now).body
        XCTAssertTrue(limitsBody.contains("Funraid version: 123456789.012345678.000000000\n"))
        XCTAssertTrue(limitsBody.contains("Funraid build: 0.42\n"))
        XCTAssertTrue(limitsBody.contains("iOS version: 0.999999999.0\n"))

        for version in [
            OperatingSystemVersion(majorVersion: -1, minorVersion: 0, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 1, minorVersion: 0, patchVersion: 1_000_000_000)
        ] {
            let invalid = DiagnosticEnvironment(appVersion: "1", appBuild: "1", iOSVersion: version)
            XCTAssertTrue(history.makeReport(environment: invalid, at: now).body.contains("iOS version: Unavailable\n"))
        }
    }

    func testClassificationUsesOnlyTypedCases() {
        struct UnknownError: LocalizedError {
            let secret: String
            var errorDescription: String? { secret }
        }

        let secrets = [
            "https://tower.example:8443/graphql", "192.0.2.42", "fake-password", "fake-api-key",
            "Authorization: Bearer fake-token", "fake-docker-name", "fake-id-1234",
            "/mnt/user/private-file", #"{"secret":"synthetic response"}"#
        ]
        let sensitiveText = secrets.joined(separator: " ")
        let decodingError = DecodingError.dataCorrupted(
            .init(codingPath: [], debugDescription: sensitiveText, underlyingError: UnknownError(secret: sensitiveText))
        )
        let cases: [(any Error, DiagnosticCategory?)] = [
            (UnraidError.invalidAddress, .connectionInput),
            (UnraidError.invalidKey, .connectionInput),
            (ProfileStoreError.read, .profileStorage),
            (ProfileStoreError.write, .profileStorage),
            (ProfileStoreError.remove, .profileStorage),
            (UnraidError.unreachable, .unreachable),
            (UnraidError.timedOut, .timeout),
            (URLError(.timedOut), .timeout),
            (UnraidError.untrustedCertificate, .tlsTrust),
            (URLError(.secureConnectionFailed), .tlsTrust),
            (URLError(.serverCertificateHasBadDate), .tlsTrust),
            (URLError(.serverCertificateUntrusted), .tlsTrust),
            (URLError(.serverCertificateHasUnknownRoot), .tlsTrust),
            (URLError(.serverCertificateNotYetValid), .tlsTrust),
            (UnraidError.redirected, .redirect),
            (UnraidError.rejectedKey, .authentication),
            (NotificationActionError.rejectedKey, .authentication),
            (WebGUIThemeSaveIssue.rejectedKey, .authentication),
            (UnraidError.insufficientPermissions, .permissions),
            (ServerOverviewError.permissionRequired, .permissions),
            (SharesReadError.permissionRequired, .permissions),
            (PluginsReadError.permissionRequired, .permissions),
            (VirtualMachinesReadError.permissionRequired, .permissions),
            (DockerReadError.permissionRequired, .permissions),
            (StorageDetailError.permissionRequired, .permissions),
            (ParityHistoryError.permissionRequired, .permissions),
            (NotificationsReadError.permissionRequired, .permissions),
            (NetworkServicesReadError.permissionRequired(.interfaces), .permissions),
            (NetworkServicesReadError.permissionRequired(.services), .permissions),
            (PowerReadError.permissionRequired, .permissions),
            (SystemLogReadError.permissionRequired, .permissions),
            (BootDevicesReadError.permissionRequired, .permissions),
            (RemoteAccessReadError.permissionRequired, .permissions),
            (DockerActionError.writePermissionRequired, .permissions),
            (NotificationActionError.permissionRequired, .permissions),
            (WebGUIThemeSaveIssue.permissionRequired, .permissions),
            (UnraidError.unknownVersion, .compatibility),
            (UnraidError.unsupportedVersion(sensitiveText), .compatibility),
            (UnraidError.unexpectedResponse, .unexpectedResponse),
            (decodingError, .unexpectedResponse),
            (SystemLogReadError.oversized, .unexpectedResponse),
            (DockerActionError.unconfirmed, .actionUnconfirmed),
            (NotificationActionError.unconfirmed, .actionUnconfirmed),
            (WebGUIThemeSaveIssue.unconfirmed, .actionUnconfirmed),
            (ServerOverviewError.unavailable, .other),
            (SystemLogReadError.unavailable, .other),
            (NetworkServicesReadError.unavailable(.services), .other),
            (ServerSettingsReadError.unavailable(.webGUI), .other),
            (URLError(.cannotFindHost), .other),
            (UnknownError(secret: sensitiveText), .other),
            (CancellationError(), nil),
            (URLError(.cancelled), nil)
        ]

        var history = DiagnosticHistory()
        for (index, pair) in cases.enumerated() {
            let (error, expected) = pair
            let result = DiagnosticCategory.classify(error)
            XCTAssertEqual(result, expected, "Classification case \(index)")
            if let result {
                history.record(.readDashboard, category: result, at: now)
            }
        }
        for group in ServerSettingsGroup.allCases {
            XCTAssertEqual(DiagnosticCategory.classify(ServerSettingsReadError.permissionRequired(group)), .permissions)
        }

        let body = history.makeReport(environment: environment, at: now).body
        for secret in secrets {
            XCTAssertFalse(body.contains(secret))
        }
        XCTAssertTrue(body.contains("/ Compatibility /"))
        XCTAssertTrue(body.contains("/ Unexpected response /"))
        XCTAssertTrue(body.contains("/ Other /"))
    }

    func testHistoryOrderingCoalescingAndEviction() {
        var history = DiagnosticHistory()
        history.record(.readDashboard, category: .timeout, at: now - .seconds(360))
        history.record(.readShares, category: .timeout, at: now - .seconds(300))
        history.record(.readDashboard, category: .unreachable, at: now - .seconds(240))
        history.record(.readDocker, category: .timeout, at: now - .seconds(180))
        history.record(.readDashboard, category: .timeout, at: now - .seconds(180))

        XCTAssertFalse(history.isEmpty)
        XCTAssertEqual(rows(in: history), [
            "- Dashboard / Refresh / Timeout / 3m / 2 occurrences",
            "- Docker / Read / Timeout / 3m / 1 occurrence",
            "- Dashboard / Refresh / Unreachable / 4m / 1 occurrence",
            "- Shares / Read / Timeout / 5m / 1 occurrence"
        ])

        let distinctOperations: [DiagnosticOperation] = [
            .loadConnection, .validateConnection, .verifyConnection, .saveConnection, .removeConnection,
            .readOverview, .readPlugins, .readVirtualMachines, .readStorage, .readParityHistory,
            .readNotifications, .readPower, .readSystemLog, .readBootDevices, .readRemoteAccess,
            .readNetworkInterfaces, .readReportedServices
        ]
        for operation in distinctOperations {
            history.record(operation, category: .timeout, at: now)
        }

        let retained = rows(in: history)
        XCTAssertEqual(retained.count, 20)
        XCTAssertEqual(retained.first, "- Network and Services / Read reported services / Timeout / 0m / 1 occurrence")
        XCTAssertEqual(retained.last, "- Dashboard / Refresh / Unreachable / 4m / 1 occurrence")
        XCTAssertFalse(retained.contains { $0.hasPrefix("- Shares /") })
    }

    func testCountAndRelativeAgeSaturation() {
        var history = DiagnosticHistory()
        let cases: [(Int, String)] = [
            (-120, "0m"), (0, "0m"), (59, "0m"), (60, "1m"), (86_399, "1439m"), (86_400, "24h+"),
            (86_500, "24h+")
        ]
        for (elapsedSeconds, expected) in cases {
            history.record(.readDashboard, category: .timeout, at: now - .seconds(elapsedSeconds))
            XCTAssertTrue(rows(in: history)[0].contains("/ \(expected) /"))
        }

        var repeated = DiagnosticHistory()
        for _ in 0..<999 {
            repeated.record(.readDashboard, category: .timeout, at: now)
        }
        XCTAssertEqual(rows(in: repeated), ["- Dashboard / Refresh / Timeout / 0m / 999 occurrences"])
        repeated.record(.readDashboard, category: .timeout, at: now)
        XCTAssertEqual(rows(in: repeated), ["- Dashboard / Refresh / Timeout / 0m / 999+ occurrences"])
        repeated.record(.readDashboard, category: .timeout, at: now)
        XCTAssertEqual(rows(in: repeated), ["- Dashboard / Refresh / Timeout / 0m / 999+ occurrences"])
    }

    func testByteBudgetDropsOnlyWholeRows() {
        let header = "Report\nRecent failures\n"
        let exactRow = String(repeating: "é", count: (4096 - header.utf8.count - 1) / 2)
        let exact = DiagnosticReport.bodyWithinBudget(header: header, rows: [exactRow], byteLimit: 4096)
        XCTAssertEqual(exact.utf8.count, 4096)
        XCTAssertEqual(exact, header + exactRow + "\n")

        let currentRows = ["éééé", "🙂🙂"]
        let crowdedRows = currentRows + [String(repeating: "é", count: 30), "shorter old row"]
        let expected = header + "éééé\n🙂🙂\nOlder failures omitted.\n"
        let limited = DiagnosticReport.bodyWithinBudget(
            header: header, rows: crowdedRows, byteLimit: expected.utf8.count
        )
        XCTAssertEqual(limited, expected)
        XCTAssertEqual(limited.utf8.count, expected.utf8.count)

        let overflow = DiagnosticReport.bodyWithinBudget(
            header: header, rows: [exactRow + "é", "older"], byteLimit: 4096
        )
        XCTAssertEqual(overflow, header + "Older failures omitted.\n")
    }

    private func rows(in history: DiagnosticHistory) -> [String] {
        history.makeReport(environment: environment, at: now).body
            .split(separator: "\n")
            .filter { $0.hasPrefix("- ") }
            .map(String.init)
    }
}
