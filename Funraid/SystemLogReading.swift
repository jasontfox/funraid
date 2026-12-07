import Foundation

struct SystemLogReading: Sendable {
    enum Content: Sendable, Equatable {
        case unreported
        case lines([String], shortened: Bool)
    }

    let content: Content
    let fetchedAt: Date
}

enum SystemLogReadError: LocalizedError, Equatable {
    case permissionRequired
    case oversized
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            "The saved key lacks Logs read access"
        case .oversized:
            "Funraid skips logs larger than 8 MiB because Unraid scans the whole file"
        case .unavailable:
            "The system log is unavailable"
        }
    }
}
