import Foundation

struct DockerReading: Equatable, Sendable {
    let containers: [DockerContainer]
    let isPartial: Bool
    let fetchedAt: Date
}

struct DockerContainer: Equatable, Identifiable, Sendable {
    enum State: String, Sendable {
        case running = "Running"
        case paused = "Paused"
        case stopped = "Stopped"
        case unknown = "Unknown"

        init(apiValue: String?) {
            switch apiValue {
            case "RUNNING": self = .running
            case "PAUSED": self = .paused
            case "EXITED": self = .stopped
            default: self = .unknown
            }
        }
    }

    enum Update: String, Sendable {
        case available = "Needs Update"
        case current = "Up to date"
        case unknown = "Unknown"

        init(available: Bool?) {
            switch available {
            case true?: self = .available
            case false?: self = .current
            case nil: self = .unknown
            }
        }
    }

    enum Autostart: String, Sendable {
        case on = "On"
        case off = "Off"
        case unknown = "Unknown"

        init(enabled: Bool?) {
            switch enabled {
            case true?: self = .on
            case false?: self = .off
            case nil: self = .unknown
            }
        }
    }

    let id: String
    let name: String
    let state: State
    let update: Update
    let autostart: Autostart
    let iconURL: URL?

    static func permitsIconURL(_ url: URL, serverOrigin: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil,
              let host = components.host?.lowercased(), !host.isEmpty else { return false }

        let port = components.port ?? 443
        if host == serverOrigin.host(percentEncoded: false)?.lowercased(),
           port == (serverOrigin.port ?? 443) {
            return true
        }
        return port == 443 && publicIconHosts.contains(host)
    }

    private static let publicIconHosts: Set<String> = [
        "raw.githubusercontent.com", "i.imgur.com", "www.superlogical.com"
    ]
}

enum DockerReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Docker read permission required"
        case .unavailable: "Couldn't load Docker containers"
        }
    }
}
