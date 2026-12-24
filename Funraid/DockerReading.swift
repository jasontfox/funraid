import Foundation

struct DockerReading: Equatable, Sendable {
    let containers: [DockerContainer]
    let isPartial: Bool
    let fetchedAt: Date
}

struct DockerBatch: Equatable {
    struct Exclusion: Equatable {
        let container: DockerContainer
        let reason: String
    }

    enum Phase: Equatable {
        case review
        case running(index: Int)
        case staleReview
        case finished

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }
    }

    let generation: UUID
    let snapshot: DockerReading
    let targets: [DockerContainer]
    let exclusions: [Exclusion]
    var phase: Phase = .review
    var outcomes: [DockerActionActivity.Result] = []

    var totalCount: Int { targets.count + exclusions.count }
    var blockedCount: Int { exclusions.count }

    init?(generation: UUID, snapshot: DockerReading, needsCheck: (DockerContainer) -> Bool) {
        var targets: [DockerContainer] = []
        var exclusions: [Exclusion] = []
        var seenIDs: Set<String> = []
        for container in snapshot.containers {
            guard seenIDs.insert(container.id).inserted, container.update == .available else { continue }
            if let reason = Self.exclusionReason(for: container, needsCheck: needsCheck(container)) {
                exclusions.append(Exclusion(container: container, reason: reason))
            } else {
                targets.append(container)
            }
        }
        guard !targets.isEmpty || !exclusions.isEmpty else { return nil }
        self.generation = generation
        self.snapshot = snapshot
        self.targets = targets
        self.exclusions = exclusions
    }

    func displayName(for container: DockerContainer) -> String {
        let hasDuplicateName = targets.contains { $0.id != container.id && $0.name == container.name }
            || exclusions.contains { $0.container.id != container.id && $0.container.name == container.name }
        return hasDuplicateName ? "\(container.name) (\(container.id))" : container.name
    }

    static func exclusionReason(for container: DockerContainer, needsCheck: Bool) -> String? {
        if needsCheck { return "Verify in WebGUI" }
        if container.state == .paused { return "Paused" }
        if container.isOrphaned == true { return "Orphaned" }
        guard DockerAction.update.isEligible(container), DockerContainer.nonblank(container.id) != nil,
              DockerContainer.nonblank(container.primaryName) != nil,
              DockerContainer.nonblank(container.imageID) != nil else { return "Incomplete details" }
        return nil
    }

    static func terminalOutcome(
        for target: DockerContainer, phase: DockerActionActivity.Phase?
    ) -> (result: DockerActionActivity.Result, recovery: DockerUpdateRecovery?) {
        switch phase {
        case .result(let result):
            return (result, nil)
        case .writing, .checkingResult:
            let recovery = target.primaryName.map { DockerUpdateRecovery(ids: [target.id], primaryName: $0) }
            return (.unconfirmed(.refreshFailed), recovery)
        case .checkingContainer, nil:
            return (.preflightFailed, nil)
        }
    }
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
    let primaryName: String?
    let webUIURL: URL?
    let imageID: String?
    let isOrphaned: Bool?

    static func normalizedPrimaryName(_ name: String?) -> String? {
        guard let name else { return nil }
        return nonblank(name.hasPrefix("/") ? String(name.dropFirst()) : name)
    }

    static func nonblank(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    static func webUIURL(from value: String) -> URL? {
        guard let url = URL(string: value, encodingInvalidCharacters: false),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              components.user == nil, components.password == nil,
              let host = components.percentEncodedHost?.removingPercentEncoding, !host.isEmpty,
              host.rangeOfCharacter(from: invalidHostCharacters) == nil,
              let start = value.range(of: "://")?.upperBound else { return nil }

        let authority = value[start...].prefix { !"/?#".contains($0) }
        if let colon = authority.lastIndex(of: ":"), !authority[colon...].contains("]") {
            guard let port = components.port, (1...65535).contains(port) else { return nil }
        }
        let templateFields = [host, components.path, components.query, components.fragment]
        if templateFields.contains(where: { $0?.range(of: #"\[(IP|PORT(?::[^\]]*)?)\]"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
            return nil
        }
        return url
    }

    private static let invalidHostCharacters = CharacterSet.whitespacesAndNewlines
        .union(.controlCharacters)
        .union(CharacterSet(charactersIn: "/?#@\\"))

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

enum DockerUpdateCheckError: Error, Equatable {
    case writePermissionRequired
    case unavailable
    case serverFailure
    case unconfirmed
}

enum DockerUpdateCheckStatus: Equatable {
    case checking
    case finished
    case reloadFailed
    case rejectedKey
    case failed(DockerUpdateCheckError)
}

enum DockerAction: String, Sendable {
    case start = "Start"
    case stop = "Stop"
    case update = "Update"

    var field: String {
        switch self {
        case .start: "start"
        case .stop: "stop"
        case .update: "updateContainer"
        }
    }

    var operation: String { "Funraid\(rawValue)DockerContainer" }

    var expectedState: DockerContainer.State? {
        switch self {
        case .start: .running
        case .stop: .stopped
        case .update: nil
        }
    }

    func isEligible(_ container: DockerContainer) -> Bool {
        switch self {
        case .start: container.state == .stopped
        case .stop: container.state == .running
        case .update:
            container.update == .available && container.isOrphaned == false &&
            container.imageID != nil && container.primaryName != nil &&
            (container.state == .running || container.state == .stopped)
        }
    }

    func canDispatch(to fresh: DockerContainer, confirmed: DockerContainer) -> Bool {
        isEligible(fresh) && fresh.id == confirmed.id && fresh.primaryName == confirmed.primaryName &&
        fresh.state == confirmed.state && (self != .update || fresh.imageID == confirmed.imageID)
    }
}

struct DockerAcknowledgment: Equatable, Sendable {
    let id: String
    let primaryName: String?
    let imageID: String?
    let isComplete: Bool
}

struct DockerUpdateRecovery {
    let ids: Set<String>
    let primaryName: String

    func matches(_ container: DockerContainer) -> Bool {
        ids.contains(container.id) || primaryName == container.primaryName
    }
}

enum DockerActionError: Error, Equatable {
    case writePermissionRequired
    case unconfirmed
}

struct DockerActionConfirmation: Equatable {
    let action: DockerAction
    let generation: UUID
    let snapshot: DockerReading
    let container: DockerContainer
}

struct DockerActionActivity: Equatable {
    enum Phase: Equatable {
        case checkingContainer
        case writing
        case checkingResult
        case result(Result)

        var isPending: Bool {
            if case .result = self { return false }
            return true
        }
    }

    enum Result: Equatable {
        case changedBeforeDispatch
        case preflightFailed
        case rejectedKey
        case readPermissionRequired
        case writePermissionRequired
        case confirmed(observedState: DockerContainer.State)
        case unconfirmed(Observation)
    }

    enum Observation: Equatable {
        case refreshFailed
        case refreshRejectedKey
        case refreshDenied
        case targetMissing
        case found(state: DockerContainer.State, update: DockerContainer.Update, replacement: Bool)
    }

    let action: DockerAction
    let container: DockerContainer
    var phase: Phase
}
