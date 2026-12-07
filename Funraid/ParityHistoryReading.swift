import Foundation

struct ParityHistoryReading: Equatable, Sendable {
    let rows: [ParityHistoryRow]
    let datedCount: Int
    let hasReportedRecords: Bool
    let isPartial: Bool
    let fetchedAt: Date
}

struct ParityHistoryRow: Equatable, Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        let date: Date
        let occurrence: Int
    }

    enum Status: String, Sendable {
        case completed = "Completed"
        case cancelled = "Cancelled"
        case failed = "Failed"
        case unknown = "Unknown"

        init(apiValue: String?) {
            switch apiValue {
            case "COMPLETED": self = .completed
            case "CANCELLED": self = .cancelled
            case "FAILED": self = .failed
            default: self = .unknown
            }
        }
    }

    let id: ID
    let status: Status
    let durationSeconds: Int?
    let reportedErrors: Int?

    var date: Date { id.date }
}

enum ParityHistoryError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Array read permission required"
        case .unavailable: "Couldn’t load parity history"
        }
    }
}
