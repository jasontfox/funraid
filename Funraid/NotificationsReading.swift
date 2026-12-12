import Foundation

struct NotificationsReading: Equatable, Sendable {
    let unread: NotificationPage?
    let archive: NotificationPage?
    let fetchedAt: Date

    func source(for move: NotificationMove) -> NotificationPage? {
        switch move {
        case .archive: unread
        case .markUnread: archive
        }
    }
}

struct NotificationPage: Equatable, Sendable {
    let rows: [ServerNotification]
    let total: Int?
    let isPartial: Bool
}

enum NotificationMove: Sendable {
    case archive
    case markUnread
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

enum NotificationActionError: LocalizedError, Equatable {
    case permissionRequired
    case rejectedKey
    case staleSource
    case unconfirmed

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Notifications update permission required"
        case .rejectedKey: "Unraid rejected the saved API key"
        case .staleSource: "The notification is no longer in this section."
        case .unconfirmed: "Unraid couldn’t confirm the action. The notification may have moved."
        }
    }
}
