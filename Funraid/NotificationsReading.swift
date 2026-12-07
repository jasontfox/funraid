import Foundation

struct NotificationsReading: Equatable, Sendable {
    let rows: [ServerNotification]
    let unreadTotal: Int?
    let isPartial: Bool
    let fetchedAt: Date
}

struct ServerNotification: Equatable, Identifiable, Sendable {
    enum Severity: String, Sendable {
        case notice = "Notice"
        case warning = "Warning"
        case alert = "Alert"
        case unknown = "Unknown"

        init(apiValue: String?) {
            switch apiValue {
            case "INFO": self = .notice
            case "WARNING": self = .warning
            case "ALERT": self = .alert
            default: self = .unknown
            }
        }
    }

    let id: String
    let heading: String
    let body: String?
    let date: Date?
    let severity: Severity
}

enum NotificationsReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Notifications read permission required"
        case .unavailable: "Couldn’t load notifications"
        }
    }
}
