import Foundation

struct NetworkServicesReading: Equatable, Sendable {
    let rows: [NetworkServiceRow]
    let isPartial: Bool
    let fetchedAt: Date
}

struct NetworkServiceRow: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let status: NetworkServiceStatus
}

enum NetworkServiceStatus: String, Sendable {
    case up = "Up"
    case down = "Down"
    case dormant = "Dormant"
    case testing = "Testing"
    case notPresent = "Not present"
    case lowerLayerDown = "Lower layer down"
    case online = "Online"
    case offline = "Offline"
    case enabled = "Enabled"
    case disabled = "Disabled"
    case unknown = "Unknown"

    init?(interfaceState: String?) {
        switch UnraidClient.nonEmpty(interfaceState)?.lowercased() {
        case "up": self = .up
        case "down": self = .down
        case "dormant": self = .dormant
        case "testing": self = .testing
        case "notpresent": self = .notPresent
        case "lowerlayerdown": self = .lowerLayerDown
        case "unknown": self = .unknown
        default: return nil
        }
    }
}

enum NetworkServiceGroup: Equatable, Sendable {
    case interfaces
    case services

    var permission: String {
        switch self {
        case .interfaces: "INFO:READ_ANY"
        case .services: "SERVICES:READ_ANY"
        }
    }

    var permissionName: String {
        switch self {
        case .interfaces: "Server information"
        case .services: "Services"
        }
    }
}

enum NetworkServicesReadError: LocalizedError, Equatable {
    case permissionRequired(NetworkServiceGroup)
    case unavailable(NetworkServiceGroup)

    var errorDescription: String? {
        switch self {
        case let .permissionRequired(group): "\(group.permissionName) read permission required"
        case .unavailable(.interfaces): "Couldn’t load network interfaces"
        case .unavailable(.services): "Couldn’t load reported services"
        }
    }
}
