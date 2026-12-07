import Foundation

struct PowerReading: Sendable {
    let devices: [PowerDevice]
    let isPartial: Bool
    let fetchedAt: Date
}

struct PowerDevice: Identifiable, Sendable {
    let id: String
    let name: String
    let status: [PowerStatus]
    let chargePercent: Int?
    let runtimeSeconds: Int?

    var chargeMayBeDefault: Bool { chargePercent == 100 }
    var runtimeMayBeDefault: Bool { runtimeSeconds == 3600 }
}

enum PowerStatus: String, Sendable {
    case online = "Online"
    case onBattery = "On battery"
    case lowBattery = "Low battery"
    case replaceBattery = "Replace battery"
    case overload = "Overload"
    case offline = "Offline"
    case communicationLost = "Communication lost"
    case noBattery = "No battery"
    case sourceUnavailable = "UPS source unavailable"
    case shuttingDown = "Shutting down"
    case calibrating = "Calibrating"
    case trimming = "Reducing input voltage"
    case boosting = "Boosting input voltage"
    case networkClient = "Network UPS client"

    var hidesBattery: Bool {
        switch self {
        case .offline, .communicationLost, .noBattery, .sourceUnavailable: return true
        default: return false
        }
    }

    static func parse(_ value: String?) -> [Self] {
        guard let value, value.trimmingCharacters(in: .whitespacesAndNewlines) != "Online" else { return [] }
        let tokens = value.uppercased().split(whereSeparator: \.isWhitespace)
        if tokens == ["SHUTTING", "DOWN"] { return [.shuttingDown] }
        var seen: Set<Self> = []
        return tokens.compactMap { flag in
            guard let status = Self(flag: flag), seen.insert(status).inserted else { return nil }
            return status
        }
    }

    private init?(flag: Substring) {
        switch flag {
        case "ONLINE": self = .online
        case "ONBATT": self = .onBattery
        case "LOWBATT": self = .lowBattery
        case "REPLACEBATT": self = .replaceBattery
        case "OVERLOAD": self = .overload
        case "OFFLINE": self = .offline
        case "COMMLOST": self = .communicationLost
        case "NOBATT": self = .noBattery
        case "SLAVEDOWN": self = .sourceUnavailable
        case "CAL": self = .calibrating
        case "TRIM": self = .trimming
        case "BOOST": self = .boosting
        case "SLAVE": self = .networkClient
        default: return nil
        }
    }
}

enum PowerReadError: LocalizedError, Equatable {
    case permissionRequired, unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "The saved key lacks Configuration read access"
        case .unavailable: "UPS readings are unavailable"
        }
    }
}
