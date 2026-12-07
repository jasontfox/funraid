import Foundation

enum ServerSettingsGroup: CaseIterable, Hashable, Sendable {
    case license, time, roles

    var title: String {
        switch self {
        case .license: "License"
        case .time: "Date & time"
        case .roles: "API roles"
        }
    }

    var permission: String {
        switch self {
        case .license: "REGISTRATION:READ_ANY"
        case .time: "VARS:READ_ANY"
        case .roles: "ME:READ_ANY"
        }
    }
}

struct ServerSettingsReading: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case license(ServerLicense?)
        case time(zone: String?, synchronizationEnabled: Bool?)
        case roles([String])
    }

    let content: Content
    let isPartial: Bool
    let fetchedAt: Date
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
