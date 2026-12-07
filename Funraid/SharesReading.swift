import Foundation

struct SharesReading: Equatable, Sendable {
    let rows: [ShareRow]
    let isPartial: Bool
    let needsPermission: Bool
    let fetchedAt: Date
}

struct ShareRow: Equatable, Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        let name: String
        let occurrence: Int
    }

    let id: ID
    let name: String
    let freeBytes: Int64?
}

enum SharesReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Shares read permission required"
        case .unavailable: "Couldn't load shares"
        }
    }
}
