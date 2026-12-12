import Foundation

enum ServerSettingsGroup: CaseIterable, Hashable, Sendable {
    case identity, license, time, roles

    var title: String {
        switch self {
        case .identity: "Identity"
        case .license: "License"
        case .time: "Date & time"
        case .roles: "API roles"
        }
    }

    var permission: String {
        switch self {
        case .license: "REGISTRATION:READ_ANY"
        case .identity, .time: "VARS:READ_ANY"
        case .roles: "ME:READ_ANY"
        }
    }
}

struct ServerSettingsReading: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case identity(ServerIdentity)
        case license(ServerLicense?)
        case time(zone: String?, synchronizationEnabled: Bool?)
        case roles([String])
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

    static func == (lhs: Self, rhs: Self) -> Bool {
        exactlyMatches(lhs.name, rhs.name) && exactlyMatches(lhs.description, rhs.description)
            && exactlyMatches(lhs.model, rhs.model)
    }

    static func exactlyMatches(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        return lhs.utf8.elementsEqual(rhs.utf8)
    }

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

enum ServerDescriptionError: LocalizedError, Equatable {
    case permissionRequired(String)
    case rejectedKey
    case arrayUnavailable
    case arrayNotStarted
    case identityUnavailable
    case conflict
    case unconfirmed
    case identityChanged(name: Bool, model: Bool)

    var errorDescription: String? {
        switch self {
        case .permissionRequired(let grant): "The saved key lacks \(grant)"
        case .rejectedKey: "Unraid rejected the saved API key"
        case .arrayUnavailable: "The array state could not be checked."
        case .arrayNotStarted: "Start the array before editing the description."
        case .identityUnavailable: "A complete current server identity could not be read."
        case .conflict: "The server identity changed while you were editing."
        case .unconfirmed: "Funraid could not confirm the change."
        case .identityChanged(let name, let model):
            "Funraid could not confirm the change. Review the \(name && model ? "name and model" : name ? "name" : "model") in the Unraid WebGUI."
        }
    }
}

struct ServerDescriptionEdit {
    var baseline: ServerIdentity
    var draft: String
    var requiresAcknowledgment = false
    var error: ServerDescriptionError?

    var validationError: String? {
        if draft.utf16.count > 64 { return "Use at most 64 UTF-16 code units." }
        if draft.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) || $0 == "\"" || $0 == "\\" }) {
            return "Remove double quotes, backslashes, and line breaks."
        }
        return nil
    }

    var canSave: Bool {
        validationError == nil && !requiresAcknowledgment && !ServerIdentity.exactlyMatches(draft, baseline.description)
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
