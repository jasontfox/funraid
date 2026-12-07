import Foundation

struct VirtualMachinesReading: Equatable, Sendable {
    let rows: [VirtualMachine]
    let isPartial: Bool
    let fetchedAt: Date
}

struct VirtualMachine: Equatable, Identifiable, Sendable {
    enum PowerState: String, Sendable {
        case running = "Running"
        case waiting = "Waiting for resources"
        case paused = "Paused"
        case shuttingDown = "Shutting down"
        case stopped = "Stopped"
        case crashed = "Crashed"
        case suspended = "Suspended"
        case unknown = "Unknown"

        init(apiValue: String?) {
            switch apiValue {
            case "RUNNING": self = .running
            case "IDLE": self = .waiting
            case "PAUSED": self = .paused
            case "SHUTDOWN": self = .shuttingDown
            case "SHUTOFF": self = .stopped
            case "CRASHED": self = .crashed
            case "PMSUSPENDED": self = .suspended
            default: self = .unknown
            }
        }
    }

    let id: String
    let name: String
    let state: PowerState
}

enum VirtualMachinesReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Virtual Machines read permission required"
        case .unavailable: "VM inventory unavailable"
        }
    }
}
