import Foundation

struct PluginsReading: Equatable, Sendable {
    let rows: [PluginManifest]
    let isPartial: Bool
    let fetchedAt: Date
}

struct PluginManifest: Equatable, Identifiable, Sendable {
    let id: String
    let name: String

    init?(filename: String) {
        guard filename.hasSuffix(".plg"), !filename.contains("/"), !filename.contains("\\") else { return nil }
        let stem = String(filename.dropLast(4))
        guard !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        id = filename
        name = stem
    }
}

enum PluginsReadError: LocalizedError, Equatable {
    case permissionRequired
    case unavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: "Configuration read permission required"
        case .unavailable: "Couldn’t load plugins"
        }
    }
}
