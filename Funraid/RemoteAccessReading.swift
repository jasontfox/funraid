import Foundation

struct RemoteAccessReading: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case unsupported
        case settings(mode: RemoteAccessMode, forwarding: RemoteForwardingMethod?)
    }

    let content: Content
    let fetchedAt: Date
}

enum RemoteAccessMode: String, Sendable {
    case disabled = "Disabled"
    case always = "Always enabled"
    case onDemand = "On demand"
    case unknown = "Unknown"

    init(apiValue: String?) {
        switch apiValue {
        case "DISABLED": self = .disabled
        case "ALWAYS": self = .always
        case "DYNAMIC": self = .onDemand
        default: self = .unknown
        }
    }

    var showsForwarding: Bool { self == .always || self == .onDemand }
}

enum RemoteForwardingMethod: String, Sendable {
    case upnp = "UPnP"
    case manual = "Manual"

    init?(apiValue: String?) {
        switch apiValue {
        case "UPNP": self = .upnp
        case "STATIC": self = .manual
        default: return nil
        }
    }
}

enum RemoteAccessReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "The saved key lacks Connect read access"
        case .unavailable: "Remote access settings are unavailable"
        }
    }
}
