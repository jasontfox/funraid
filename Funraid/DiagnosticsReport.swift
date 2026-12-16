import Foundation

enum DiagnosticOperation: Hashable, Sendable {
    case loadConnection, validateConnection, verifyConnection, saveConnection, removeConnection
    case readDashboard
    case readOverview, readShares, readPlugins, readVirtualMachines, readDocker, readStorage
    case readParityHistory, readNotifications, readPower, readSystemLog, readBootDevices, readRemoteAccess
    case readNetworkInterfaces, readReportedServices
    case readSettingsIdentity, readSettingsLicense, readSettingsTime, readSettingsRoles, readSettingsWebGUI
    case dockerStart, dockerStop, dockerUpdate, dockerCheckUpdates
    case archiveNotification, markNotificationUnread
    case saveWebGUITheme
    case stopArray, startParity, pauseParity, resumeParity, cancelParity

    fileprivate var labels: (feature: String, operation: String) {
        switch self {
        case .loadConnection: ("Connection", "Load profile")
        case .validateConnection: ("Connection", "Validate connection")
        case .verifyConnection: ("Connection", "Verify connection")
        case .saveConnection: ("Connection", "Save profile")
        case .removeConnection: ("Connection", "Remove profile")
        case .readDashboard: ("Dashboard", "Refresh")
        case .readOverview: ("Server Overview", "Read")
        case .readShares: ("Shares", "Read")
        case .readPlugins: ("Plugins", "Read")
        case .readVirtualMachines: ("Virtual Machines", "Read")
        case .readDocker: ("Docker", "Read")
        case .readStorage: ("Storage Detail", "Read")
        case .readParityHistory: ("Parity History", "Read")
        case .readNotifications: ("Notifications", "Read")
        case .readPower: ("Power", "Read")
        case .readSystemLog: ("System Log", "Read")
        case .readBootDevices: ("Boot Devices", "Read")
        case .readRemoteAccess: ("Remote Access", "Read")
        case .readNetworkInterfaces: ("Network and Services", "Read interfaces")
        case .readReportedServices: ("Network and Services", "Read reported services")
        case .readSettingsIdentity: ("Server Settings", "Read identity")
        case .readSettingsLicense: ("Server Settings", "Read license")
        case .readSettingsTime: ("Server Settings", "Read date and time")
        case .readSettingsRoles: ("Server Settings", "Read API roles")
        case .readSettingsWebGUI: ("Server Settings", "Read WebGUI")
        case .dockerStart: ("Docker", "Start")
        case .dockerStop: ("Docker", "Stop")
        case .dockerUpdate: ("Docker", "Update")
        case .dockerCheckUpdates: ("Docker", "Check for updates")
        case .archiveNotification: ("Notifications", "Archive")
        case .markNotificationUnread: ("Notifications", "Mark unread")
        case .saveWebGUITheme: ("Server Settings", "Save WebGUI theme")
        case .stopArray: ("Array Management", "Stop array")
        case .startParity: ("Array Management", "Start parity check")
        case .pauseParity: ("Array Management", "Pause parity check")
        case .resumeParity: ("Array Management", "Resume parity check")
        case .cancelParity: ("Array Management", "Cancel parity check")
        }
    }
}

enum DiagnosticCategory: Hashable, Sendable {
    case connectionInput, profileStorage, unreachable, timeout, tlsTrust, redirect
    case authentication, permissions, compatibility, unexpectedResponse, actionUnconfirmed, other

    fileprivate var label: String {
        switch self {
        case .connectionInput: "Connection input"
        case .profileStorage: "Local profile storage"
        case .unreachable: "Unreachable"
        case .timeout: "Timeout"
        case .tlsTrust: "TLS trust"
        case .redirect: "Redirect"
        case .authentication: "Authentication"
        case .permissions: "Permissions"
        case .compatibility: "Compatibility"
        case .unexpectedResponse: "Unexpected response"
        case .actionUnconfirmed: "Action unconfirmed"
        case .other: "Other"
        }
    }

    static func classify(_ error: any Error) -> DiagnosticCategory? {
        switch error {
        case is CancellationError:
            return nil
        case is ProfileStoreError:
            return .profileStorage
        case is DecodingError:
            return .unexpectedResponse
        case let error as UnraidError:
            switch error {
            case .invalidAddress, .invalidKey: return .connectionInput
            case .rejectedKey: return .authentication
            case .insufficientPermissions: return .permissions
            case .unreachable: return .unreachable
            case .timedOut: return .timeout
            case .untrustedCertificate: return .tlsTrust
            case .redirected: return .redirect
            case .unexpectedResponse: return .unexpectedResponse
            case .unknownVersion, .unsupportedVersion: return .compatibility
            }
        case let error as URLError:
            switch error.code {
            case .cancelled: return nil
            case .timedOut: return .timeout
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                return .tlsTrust
            default: return .other
            }
        case let error as DockerUpdateCheckError:
            switch error {
            case .writePermissionRequired: return .permissions
            case .unavailable: return .compatibility
            case .serverFailure: return .unexpectedResponse
            case .unconfirmed: return .actionUnconfirmed
            }
        case let error as DockerActionError:
            switch error {
            case .writePermissionRequired: return .permissions
            case .unconfirmed: return .actionUnconfirmed
            }
        case let error as NotificationActionError:
            switch error {
            case .permissionRequired: return .permissions
            case .rejectedKey: return .authentication
            case .unconfirmed: return .actionUnconfirmed
            case .staleSource: return .other
            }
        case let error as WebGUIThemeSaveIssue:
            switch error {
            case .permissionRequired: return .permissions
            case .rejectedKey: return .authentication
            case .unconfirmed: return .actionUnconfirmed
            case .changedOnServer: return .other
            }
        case let error as SystemLogReadError:
            switch error {
            case .permissionRequired: return .permissions
            case .oversized: return .unexpectedResponse
            case .unavailable: return .other
            }
        case let error as NetworkServicesReadError:
            if case .permissionRequired = error { return .permissions }
            return .other
        case let error as ServerSettingsReadError:
            if case .permissionRequired = error { return .permissions }
            return .other
        default:
            if error as? ServerOverviewError == .permissionRequired
                || error as? SharesReadError == .permissionRequired
                || error as? PluginsReadError == .permissionRequired
                || error as? VirtualMachinesReadError == .permissionRequired
                || error as? DockerReadError == .permissionRequired
                || error as? StorageDetailError == .permissionRequired
                || error as? ParityHistoryError == .permissionRequired
                || error as? NotificationsReadError == .permissionRequired
                || error as? PowerReadError == .permissionRequired
                || error as? BootDevicesReadError == .permissionRequired
                || error as? RemoteAccessReadError == .permissionRequired {
                return .permissions
            }
            return .other
        }
    }
}

struct DiagnosticEnvironment: Equatable, Sendable {
    fileprivate let appVersion: String
    fileprivate let appBuild: String
    fileprivate let iOSVersion: String

    init(appVersion: String?, appBuild: String?, iOSVersion: OperatingSystemVersion) {
        self.appVersion = Self.bundleVersion(appVersion)
        self.appBuild = Self.bundleVersion(appBuild)
        let components = [iOSVersion.majorVersion, iOSVersion.minorVersion, iOSVersion.patchVersion]
        self.iOSVersion = components.allSatisfy { (0...999_999_999).contains($0) }
            ? components.map { String($0) }.joined(separator: ".")
            : "Unavailable"
    }

    static func current() -> DiagnosticEnvironment {
        DiagnosticEnvironment(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            iOSVersion: ProcessInfo.processInfo.operatingSystemVersion
        )
    }

    private static func bundleVersion(_ value: String?) -> String {
        guard let value, value.utf8.prefix(30).count <= 29 else { return "Unavailable" }
        let groups = value.utf8.split(separator: 46, omittingEmptySubsequences: false)
        guard (1...3).contains(groups.count), groups.allSatisfy({ group in
            (1...9).contains(group.count) && group.allSatisfy { (48...57).contains($0) }
        }) else { return "Unavailable" }
        return value
    }
}

struct DiagnosticReport: Equatable, Sendable {
    let recipient = "funraid.dev@gmail.com"
    let subject = "Funraid diagnostics"
    let body: String

    fileprivate init(environment: DiagnosticEnvironment, rows: [String]) {
        let header = """
            Funraid diagnostics format 1
            Funraid version: \(environment.appVersion)
            Funraid build: \(environment.appBuild)
            iOS version: \(environment.iOSVersion)

            Recent failures

            """
        let failureRows = rows.isEmpty ? ["No reportable errors recorded."] : rows
        body = Self.bodyWithinBudget(header: header, rows: failureRows, byteLimit: 4096)
    }

    // The header includes its trailing LF. Rows contain no line separators.
    static func bodyWithinBudget(header: String, rows: [String], byteLimit: Int) -> String {
        let headerBytes = header.utf8.count
        guard headerBytes <= byteLimit else { return "" }

        let rowBytes = rows.map { $0.utf8.count + 1 }
        let remaining = byteLimit - headerBytes
        if rowBytes.reduce(0, +) <= remaining {
            return rows.reduce(into: header) { $0 += $1 + "\n" }
        }

        let omitted = "Older failures omitted.\n"
        var available = remaining - omitted.utf8.count
        guard available >= 0 else { return header }
        var body = header
        for (row, bytes) in zip(rows, rowBytes) {
            guard bytes <= available else { break }
            body += row + "\n"
            available -= bytes
        }
        return body + omitted
    }
}

struct DiagnosticHistory: Sendable {
    private struct Entry: Sendable {
        let operation: DiagnosticOperation
        let category: DiagnosticCategory
        let instant: ContinuousClock.Instant
        let count: Int

        func row(at now: ContinuousClock.Instant) -> String {
            let labels = operation.labels
            let minutes = max(0, instant.duration(to: now).components.seconds / 60)
            let age = minutes >= 1440 ? "24h+" : "\(minutes)m"
            let occurrences = count == 1 ? "1 occurrence" : "\(count == 1000 ? "999+" : String(count)) occurrences"
            return "- \(labels.feature) / \(labels.operation) / \(category.label) / \(age) / \(occurrences)"
        }
    }

    private var entries: [Entry] = []

    init() {}

    var isEmpty: Bool { entries.isEmpty }

    mutating func record(_ operation: DiagnosticOperation, category: DiagnosticCategory, at instant: ContinuousClock.Instant) {
        var count = 1
        if let index = entries.firstIndex(where: { $0.operation == operation && $0.category == category }) {
            count = min(entries.remove(at: index).count + 1, 1000)
        }
        entries.insert(Entry(operation: operation, category: category, instant: instant, count: count), at: 0)
        if entries.count > 20 {
            entries.removeLast()
        }
    }

    func makeReport(environment: DiagnosticEnvironment, at instant: ContinuousClock.Instant) -> DiagnosticReport {
        DiagnosticReport(environment: environment, rows: entries.map { $0.row(at: instant) })
    }
}
