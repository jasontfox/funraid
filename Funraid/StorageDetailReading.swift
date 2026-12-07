import Foundation

struct StorageDetailReading: Equatable, Sendable {
    let capacity: StorageCapacity?
    let dataDrives: [StorageDevice]?
    let poolDevices: [StorageDevice]?
    let isPartial: Bool
    let fetchedAt: Date
}

struct StorageCapacity: Equatable, Sendable {
    let totalBytes: Int64
    let usedBytes: Int64?
    let freeBytes: Int64?

    init?(totalKB: Int64?, usedKB: Int64?, freeKB: Int64?) {
        guard let totalKB, totalKB > 0,
              totalKB <= Int64.max / 1_000 else { return nil }
        totalBytes = totalKB * 1_000
        usedBytes = usedKB.flatMap { (0...totalKB).contains($0) ? $0 * 1_000 : nil }
        freeBytes = freeKB.flatMap { (0...totalKB).contains($0) ? $0 * 1_000 : nil }
    }
}

struct StorageDevice: Equatable, Identifiable, Sendable {
    let id: Int
    let name: String
    let status: String?
    let capacity: StorageCapacity?
    let ioErrors: Int64?
}

enum StorageDetailError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Array read permission required"
        case .unavailable: "Storage details unavailable"
        }
    }
}
