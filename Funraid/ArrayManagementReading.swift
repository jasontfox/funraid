import Foundation

enum ArrayManagementAction: String, CaseIterable, Sendable {
    case startArray = "Start Array"
    case stopArray = "Stop Array"
    case startParity = "Start Parity Check"
    case pauseParity = "Pause Parity Check"
    case resumeParity = "Resume Parity Check"
    case cancelParity = "Cancel Parity Check"

    var isArrayTransition: Bool { self == .startArray || self == .stopArray }
    var requiresActiveRun: Bool { self == .pauseParity || self == .resumeParity || self == .cancelParity }
}

enum ArrayOperatingMode: String, Sendable {
    case normal = "Normal"
    case maintenance = "Maintenance Mode"
    case stopped = "Stopped"
    case transition = "Transition or special state"
    case unknown = "Unavailable"

    init(arrayState: String?, mdState: String?, fileSystem: String?, startMode: String?) {
        let specialMD = ["NEW_ARRAY", "RECON_DISK", "DISABLE_DISK", "SWAP_DSBL", "INVALID"]
        let specialFS = ["Starting", "Stopping", "Formatting", "Copying", "Clearing", "Mounting", "Unmounting"]
        if [arrayState, mdState].compactMap({ $0 }).contains(where: specialMD.contains)
            || fileSystem.map(specialFS.contains) == true {
            self = .transition
        } else if arrayState == "STOPPED", mdState == "STOPPED", fileSystem == "Stopped" {
            self = .stopped
        } else if arrayState == "STARTED", mdState == "STARTED", fileSystem == "Started" {
            switch startMode {
            case "Normal": self = .normal
            case "Maintenance": self = .maintenance
            default: self = .unknown
            }
        } else {
            self = .unknown
        }
    }
}

enum ArrayParitySlot: String, Equatable, Sendable {
    case p, q

    var diskSlot: DiskSlot { self == .p ? .parity(0) : .parity(29) }
}

enum ArrayDiskOperation: Equatable, Sendable {
    case none, parity([ArrayParitySlot]), readCheck, rebuild, clear

    init?(raw: String?) {
        guard let raw else { return nil }
        let tokens = raw.lowercased().split(whereSeparator: \.isWhitespace)
        switch tokens.first {
        case nil: self = .none
        case "check":
            switch Array(tokens.dropFirst()) {
            case []: self = .readCheck
            case ["p"]: self = .parity([.p])
            case ["q"]: self = .parity([.q])
            case ["pq"], ["p", "q"], ["q", "p"]: self = .parity([.p, .q])
            default: return nil
            }
        case "recon": self = .rebuild
        case "clear": self = .clear
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .none: "Disk work"
        case .parity: "Parity check"
        case .readCheck: "Read check"
        case .rebuild: "Sync or rebuild"
        case .clear: "Clear"
        }
    }
}

enum ArrayDiskWork: Equatable, Sendable {
    enum Phase: String, Equatable, Sendable { case running = "Running", paused = "Paused" }

    case idle(ArrayDiskOperation)
    case active(ArrayDiskOperation, Phase)
    case pending(ArrayDiskOperation)
    case unknown

    init(resync: Int?, position: Int64?, interval: Int64?, operation: ArrayDiskOperation?, parityStatus: String?) {
        guard let resync, resync >= 0, let position, position >= 0,
              let interval, interval >= 0, let operation else {
            self = .unknown
            return
        }
        if position == 0, resync == 0, interval == 0,
           ["NEVER_RUN", "COMPLETED", "CANCELLED", "FAILED"].contains(parityStatus ?? "") {
            self = operation == .rebuild || operation == .clear ? .pending(operation) : .idle(operation)
        } else if position > 0, operation != .none, resync > 0, interval > 0, parityStatus == "RUNNING" {
            self = .active(operation, .running)
        } else if position > 0, operation != .none, resync == 0, interval == 0, parityStatus == "PAUSED" {
            self = .active(operation, .paused)
        } else {
            self = .unknown
        }
    }

    var title: String {
        switch self {
        case .idle: "Idle"
        case let .active(operation, phase): "\(operation.title) · \(phase.rawValue)"
        case let .pending(operation): "\(operation.title) · Pending"
        case .unknown: "Unavailable"
        }
    }
}

struct ArrayMember: Equatable, Sendable {
    let slot: DiskSlot
    let identity: String
    let status: String
}

struct ArrayConfigurationEvidence: Equatable, Sendable {
    var valid: Bool?
    var reportsNoError = false
    var clean: Bool?
    var memberCount: Int?
    var missing: Int?
    var disabled: Int?
    var invalid: Int?
    var new: Int?
    var erased: Int?

    var healthy: Bool {
        validWithoutOtherDiskIssues && disabled == 0 && invalid == 0
    }

    var validWithoutOtherDiskIssues: Bool {
        valid == true && reportsNoError && missing == 0 && new == 0 && erased == 0
    }
}

struct ParityRunIdentity: Equatable, Sendable {
    let started: Int
    let slots: [ArrayParitySlot]
}

struct ArrayParityEvidence: Equatable, Sendable {
    var status: String?
    var date: Date?
    var dateIsExplicitlyNull = false
    var started: Int?
    var ended: Int?
    var exit: Int64?
    var correcting: Bool?

    var hasPauseMarker: Bool {
        guard let started, started > 0, let ended else { return false }
        return ended >= started && exit == -4
    }

    func hasMatchingStart(observedAt: Date) -> Bool {
        guard let started, started > 0, let date else { return false }
        let timestamp = TimeInterval(started)
        return date.timeIntervalSince1970 == timestamp && timestamp <= observedAt.timeIntervalSince1970
    }

    func baseline(observedAt: Date) -> Int? {
        if status == "NEVER_RUN", started == 0, ended == 0, exit == 0, dateIsExplicitlyNull { return 0 }
        guard hasMatchingStart(observedAt: observedAt), let started, let ended, ended >= started,
              TimeInterval(ended) <= observedAt.timeIntervalSince1970, let exit else { return nil }
        switch status {
        case "COMPLETED" where exit == 0, "CANCELLED" where exit == -4, "FAILED" where exit != 0 && exit != -4:
            return started
        default: return nil
        }
    }
}

enum ArrayEvidenceGrant: String, Hashable, Sendable {
    case array = "ARRAY:READ_ANY"
    case variables = "VARS:READ_ANY"
}

struct ArrayManagementEvidence: Equatable, Sendable {
    let mode: ArrayOperatingMode
    let work: ArrayDiskWork
    var position: Int64?
    var size: Int64?
    var parity = ArrayParityEvidence()
    var configuration = ArrayConfigurationEvidence()
    var members: [ArrayMember]?
    var arrayColor: String?
    var grants: Set<ArrayEvidenceGrant> = []
    // These predicates have no verified mapping in the public Array and Vars selections.
    var normalStartPath: NormalStartPath?

    struct NormalStartPath: Equatable, Sendable {
        let expectedPoolsPresent: Bool
        let unlockNotRequired: Bool
        let ordinaryStartSelected: Bool
    }

    struct ResyncProgress: Equatable, Sendable {
        let position: Int64
        let size: Int64
    }

    var resyncProgress: ResyncProgress? {
        guard let size, let position, position > 0, position <= size else { return nil }
        return ResyncProgress(position: position, size: size)
    }

    var parityProgress: Double? {
        guard case .active(.parity, _) = work, let size, size > 0,
              let position, (0...size).contains(position) else { return nil }
        return Double(position) / Double(size)
    }

    func activeRun(observedAt: Date) -> ParityRunIdentity? {
        guard case let .active(.parity(slots), phase) = work, parity.hasMatchingStart(observedAt: observedAt),
              let started = parity.started, let ended = parity.ended, ended >= 0,
              supportsSlots(slots) else { return nil }
        if ended >= started {
            // Pausing can stamp an end marker while the check still retains its position.
            guard phase == .paused, parity.hasPauseMarker,
                  TimeInterval(ended) <= observedAt.timeIntervalSince1970 else { return nil }
        }
        return ParityRunIdentity(started: started, slots: slots)
    }

    func supportsSlots(_ slots: [ArrayParitySlot]) -> Bool {
        guard let members = reconciledMembers else { return false }
        return slots.allSatisfy { slot in members.contains { $0.slot == slot.diskSlot && $0.status == "DISK_OK" } }
    }

    var reconciledMembers: [ArrayMember]? {
        guard let members, let count = configuration.memberCount, members.count == count,
              members.contains(where: { if case .data = $0.slot { return true }; return false }),
              Set(members.map(\.slot)).count == members.count,
              Set(members.map(\.identity)).count == members.count else { return nil }
        return members
    }

    func eligibility(
        _ action: ArrayManagementAction, version: String?, at observedAt: Date,
        capabilities: ArrayManagementCapabilities
    ) -> Result<ArrayActionFingerprint, ArrayUnavailableReason> {
        if mode == .maintenance { return .failure(.maintenance) }
        let expectedMode: ArrayOperatingMode = action == .startArray ? .stopped : .normal
        guard mode == expectedMode else {
            return .failure(mode == .unknown && !grants.isEmpty ? .readGrant(grants) : .mode(expectedMode))
        }
        if !action.requiresActiveRun, case .idle = work {} else if !action.requiresActiveRun {
            return .failure(grants.isEmpty ? .diskWork : .readGrant(grants))
        }

        var fingerprint = ArrayActionFingerprint(mode: mode, work: work)
        switch action {
        case .stopArray:
            break
        case .startArray, .startParity:
            guard let members = reconciledMembers, members.allSatisfy({ $0.status == "DISK_OK" }) else {
                return .failure(grants.isEmpty ? .configuration : .readGrant(grants))
            }
            if !configuration.healthy {
                // The unassigned second parity slot can increment both counters.
                guard action == .startParity, work == .idle(.parity([.p])),
                      arrayColor == "green-on",
                      configuration.validWithoutOtherDiskIssues, configuration.disabled == 1,
                      configuration.invalid == 1,
                      members.contains(where: { $0.slot == .parity(0) }),
                      !members.contains(where: { $0.slot == .parity(29) }) else {
                    return .failure(grants.isEmpty ? .configuration : .readGrant(grants))
                }
                fingerprint.singleParityColor = arrayColor
            }
            fingerprint.configuration = configuration
            fingerprint.members = members
            if action == .startArray {
                guard configuration.clean == true, let normalStartPath, normalStartPath.expectedPoolsPresent,
                      normalStartPath.unlockNotRequired, normalStartPath.ordinaryStartSelected else {
                    return .failure(.ordinaryStart)
                }
                fingerprint.normalStartPath = normalStartPath
            } else {
                guard case let .idle(.parity(slots)) = work, supportsSlots(slots),
                      parity.baseline(observedAt: observedAt) != nil else {
                    return .failure(grants.isEmpty ? .parityEvidence : .readGrant(grants))
                }
                fingerprint.parity = parity
            }
        case .pauseParity, .resumeParity, .cancelParity:
            guard case let .active(.parity, phase) = work,
                  action != .pauseParity || phase == .running,
                  action != .resumeParity || phase == .paused,
                  let run = activeRun(observedAt: observedAt) else {
                return .failure(grants.isEmpty ? .parityEvidence : .readGrant(grants))
            }
            if action == .resumeParity {
                guard parity.correcting == false else { return .failure(.correctionMode) }
                guard let resyncProgress else {
                    return .failure(grants.isEmpty ? .parityEvidence : .readGrant(grants))
                }
                fingerprint.resumeProgress = resyncProgress
            }
            if action == .pauseParity, parity.correcting == nil {
                return .failure(grants.isEmpty ? .parityEvidence : .readGrant(grants))
            }
            if action == .cancelParity, phase == .paused,
               !parity.hasPauseMarker || parity.correcting == nil || position.map({ $0 > 0 }) != true {
                return .failure(grants.isEmpty ? .parityEvidence : .readGrant(grants))
            }
            fingerprint.run = run
            fingerprint.parity = parity
            fingerprint.members = reconciledMembers
        }

        guard capabilities.supports(action, version: version) else { return .failure(.unsupported) }
        return .success(fingerprint)
    }
}

struct ArrayManagementCapabilities: Sendable {
    // Exact versions only. A version belongs here once its action-specific field mappings,
    // effective API pairing, and transition have been verified.
    static let release = Self(actionsByVersion: [
        "7.4.1": [.stopArray, .startParity, .pauseParity, .resumeParity, .cancelParity]
    ])
    let actionsByVersion: [String: Set<ArrayManagementAction>]

    func supports(_ action: ArrayManagementAction, version: String?) -> Bool {
        guard let version else { return false }
        return actionsByVersion[version]?.contains(action) == true
    }
}

struct ArrayActionFingerprint: Equatable, Sendable {
    let mode: ArrayOperatingMode
    let work: ArrayDiskWork
    var configuration: ArrayConfigurationEvidence?
    var singleParityColor: String?
    var members: [ArrayMember]?
    var normalStartPath: ArrayManagementEvidence.NormalStartPath?
    var parity: ArrayParityEvidence?
    var run: ParityRunIdentity?
    var resumeProgress: ArrayManagementEvidence.ResyncProgress?
}

enum ArrayUnavailableReason: Error, Equatable, Sendable {
    case unavailable, stale, pending, reconciliation, maintenance, unsupported
    case mode(ArrayOperatingMode), diskWork, configuration, ordinaryStart, parityEvidence, correctionMode
    case readGrant(Set<ArrayEvidenceGrant>)

    var message: String {
        switch self {
        case .unavailable: "Array Management evidence is unavailable."
        case .stale: "Refresh to check the current array state."
        case .pending: "An array action is in progress."
        case .reconciliation: "Refresh to reconcile the last action with the server."
        case .maintenance: "Array controls are unavailable in Maintenance Mode."
        case .unsupported: "This action has no verified support for the saved server."
        case .mode(.normal): "The array must be running normally."
        case .mode(.stopped): "The array must be fully stopped."
        case .mode: "The array is changing state or its mode is unavailable."
        case .diskWork: "Disk work must be confirmed idle."
        case .configuration: "Healthy assigned disks and a valid configuration are required."
        case .ordinaryStart: "The server has not provided evidence that it can start normally."
        case .parityEvidence: "The required parity work or run identity could not be confirmed."
        case .correctionMode: "Only a verified non-correcting check can be resumed."
        case let .readGrant(grants):
            "Required access: \(grants.map(\.rawValue).sorted().joined(separator: ", "))."
        }
    }
}
