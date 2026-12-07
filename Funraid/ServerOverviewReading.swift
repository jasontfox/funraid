import Foundation

struct ServerOverviewReading: Equatable, Sendable {
    let uptimeSeconds: TimeInterval?
    let cpuPercent: Double?
    let memoryPercent: Double?
    let needsPermission: Bool
    let fetchedAt: Date

    var hasUnavailableValues: Bool {
        uptimeSeconds == nil || cpuPercent == nil || memoryPercent == nil
    }
}

enum ServerOverviewError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Server information permission required"
        case .unavailable: "Couldn't load Server Overview"
        }
    }
}
