import Foundation

enum ServerSettingsGroup: CaseIterable, Hashable, Sendable {
    case identity, license, time, roles, webGUI

    var title: String {
        switch self {
        case .identity: "Identity"
        case .license: "License"
        case .time: "Date & time"
        case .roles: "API roles"
        case .webGUI: "WebGUI"
        }
    }

    var permission: String {
        switch self {
        case .license: "REGISTRATION:READ_ANY"
        case .identity, .time: "VARS:READ_ANY"
        case .roles: "ME:READ_ANY"
        case .webGUI: "DISPLAY:READ_ANY"
        }
    }
}

enum WebGUITheme: String, CaseIterable, Codable, Sendable {
    case azure, black, gray, white

    var title: String { rawValue.capitalized }
}

enum WebGUIThemeSaveIssue: Equatable, Error {
    case changedOnServer
    case permissionRequired
    case rejectedKey
    case unconfirmed

    static let permission = "CUSTOMIZATIONS:UPDATE_ANY"
}

struct ServerSettingsReading: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case identity(ServerIdentity)
        case license(ServerLicense?)
        case time(zone: String?, synchronizationEnabled: Bool?)
        case roles([String])
        case webGUI(WebGUITheme?)
    }

    let content: Content
    let isPartial: Bool
    let fetchedAt: Date
    let requiresPermission: Bool

    init(content: Content, isPartial: Bool, fetchedAt: Date, requiresPermission: Bool = false) {
        self.content = content
        self.isPartial = isPartial
        self.fetchedAt = fetchedAt
        self.requiresPermission = requiresPermission
    }
}

struct ServerIdentity: Equatable, Sendable {
    let name: String?
    let description: String?
    let model: String?

    var isComplete: Bool {
        guard let name, let last = name.utf8.last, name.utf8.count <= 15,
              last != 45, last != 46, description != nil, model != nil else { return false }
        return name.utf8.allSatisfy { byte in
            switch byte {
            case 45, 46, 48...57, 65...90, 97...122: true
            default: false
            }
        }
    }
}

struct ServerLicense: Equatable, Sendable {
    let plan: String?
    let state: String?
    let expiration: Date?
    let updateExpiration: Date?

    static let planNames = [
        "BASIC": "Basic", "PLUS": "Plus", "PRO": "Pro", "STARTER": "Starter",
        "UNLEASHED": "Unleashed", "LIFETIME": "Lifetime", "TRIAL": "Trial", "INVALID": "Invalid",
    ]

    static func stateLabel(_ state: String) -> String {
        switch state {
        case "BASIC", "PLUS", "PRO", "STARTER", "UNLEASHED", "LIFETIME": "Registered"
        case "TRIAL": "Trial"
        case "EEXPIRED": "Expired"
        default: state
        }
    }

    static func formattedDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }
}

enum ServerSettingsReadError: LocalizedError, Equatable {
    case permissionRequired(ServerSettingsGroup)
    case unavailable(ServerSettingsGroup)

    var errorDescription: String? {
        switch self {
        case .permissionRequired(let group): "The saved key lacks \(group.permission)"
        case .unavailable: "This section is unavailable"
        }
    }
}
