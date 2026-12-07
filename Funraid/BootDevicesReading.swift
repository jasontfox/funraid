import Foundation

struct BootDevicesReading: Equatable, Sendable {
    let rows: [BootDevice]
    let isPartial: Bool
    let fetchedAt: Date
}

struct BootDevice: Equatable, Identifiable, Sendable {
    enum Kind: String, Equatable, Sendable {
        case flash = "USB flash"
        case internalBoot = "Internal boot device"
        case unknown = "Boot device"

        init(apiValue: String?) {
            switch apiValue {
            case "FLASH": self = .flash
            case "BOOT": self = .internalBoot
            default: self = .unknown
            }
        }
    }

    let id: Int
    let kind: Kind
    let status: String?
    let filesystem: String?
    let capacity: StorageCapacity?
}

enum BootDevicesReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Array read permission required"
        case .unavailable: "Boot device details unavailable"
        }
    }
}
