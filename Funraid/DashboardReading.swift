import Foundation

struct DashboardReading: Sendable {
    let name: String?
    let version: String?
    let array: ArrayReading
    let parityCheck: ParityCheckStatus
    let fetchedAt: Date
}

struct ArrayReading: Equatable, Sendable {
    enum Status: String, Sendable {
        case started = "Started"
        case degraded = "Running in degraded mode"
        case startedHealthUnconfirmed = "Started · Health unconfirmed"
        case stopped = "Stopped"
        case newArray = "New array"
        case unavailable = "Unavailable"
    }

    let status: Status
    let missingCount: Int?
    let disabledCount: Int?
    let attachedDrives: [AttachedDrive]
    let hasCompleteDriveList: Bool
    let diskIssues: [DiskIssue]
    let management: ArrayManagementEvidence?

    init(
        state: String?, arrayColor: String?, missingCount: Int?, disabledCount: Int?,
        dataDrives: [AttachedDrive]?, parityDrives: [AttachedDrive]?,
        management: ArrayManagementEvidence? = nil
    ) {
        self.management = management
        self.missingCount = missingCount.flatMap { $0 >= 0 ? $0 : nil }
        // Unraid can count the unassigned Parity 2 slot as disabled even when the array is healthy.
        let hasUnassignedParityWarning = state == "STARTED"
            && arrayColor == "green-on" && missingCount == 0 && disabledCount == 1
            && parityDrives == [AttachedDrive(slot: .parity(0), status: "DISK_OK")]
            && dataDrives?.isEmpty == false
            && dataDrives?.allSatisfy { $0.slot != nil && $0.status == "DISK_OK" } == true
        self.disabledCount = hasUnassignedParityWarning ? 0 : disabledCount.flatMap { $0 >= 0 ? $0 : nil }
        attachedDrives = (dataDrives ?? []) + (parityDrives ?? [])
        hasCompleteDriveList = dataDrives != nil && parityDrives != nil
        diskIssues = attachedDrives.compactMap { drive in
            guard let status = drive.status, let condition = DiskIssue.Condition(apiStatus: status) else { return nil }
            return DiskIssue(slot: drive.slot, condition: condition)
        }

        switch state {
        case "STARTED":
            if (self.missingCount ?? 0) > 0 || !diskIssues.isEmpty {
                status = .degraded
            } else if (self.disabledCount ?? 0) > 0 {
                status = .startedHealthUnconfirmed
            } else {
                status = .started
            }
        case "STOPPED": status = .stopped
        case "NEW_ARRAY": status = .newArray
        default: status = .unavailable
        }
    }

    var namedDiskIssues: [DiskIssue] {
        diskIssues.filter { $0.slot != nil }
    }

    var hasUnavailableSlotDetails: Bool {
        let identified = namedDiskIssues
        return identified.count < diskIssues.count
            || (missingCount ?? 0) > identified.filter { $0.condition != .disabled }.count
            || (disabledCount ?? 0) > identified.filter { $0.condition != .missing }.count
    }
}

struct AttachedDrive: Equatable, Sendable {
    let slot: DiskSlot?
    let status: String?
}

struct DiskIssue: Hashable, Sendable {
    let slot: DiskSlot?
    let condition: Condition

    enum Condition: String, Sendable {
        case missing = "Missing"
        case disabled = "Disabled"
        case missingAndDisabled = "Missing and disabled"

        init?(apiStatus: String) {
            switch apiStatus {
            case "DISK_NP_MISSING": self = .missing
            case "DISK_DSBL", "DISK_DSBL_NEW": self = .disabled
            case "DISK_NP_DSBL": self = .missingAndDisabled
            default: return nil
            }
        }
    }
}

enum DiskSlot: Hashable, Sendable {
    case data(Int)
    case parity(Int)

    var title: String {
        switch self {
        case let .data(index): "Disk \(index)"
        case .parity(0): "Parity 1"
        case .parity(29): "Parity 2"
        case let .parity(index): "Parity slot \(index)"
        }
    }
}

enum ParityCheckStatus: String, Sendable {
    case idle = "No check reported"
    case running = "Running"
    case paused = "Paused"
    case unavailable = "Unavailable"

    init(apiStatus: String?, resyncAction: String?, resyncPosition: String? = nil, resyncDeltaTime: String? = nil) {
        // Unraid's parity summary uses the resync position and measurement interval.
        let activity: String?
        if let position = resyncPosition.flatMap({ Int64($0) }), position > 0,
           let deltaTime = resyncDeltaTime.flatMap({ Int64($0) }), deltaTime >= 0 {
            activity = deltaTime > 0 ? "RUNNING" : "PAUSED"
        } else {
            activity = apiStatus
        }

        switch activity {
        case "NEVER_RUN", "COMPLETED", "CANCELLED", "FAILED":
            self = .idle
        case "RUNNING", "PAUSED":
            let parts = resyncAction?.lowercased().split(whereSeparator: { $0.isWhitespace }) ?? []
            switch parts.first {
            case "recon", "clear":
                self = .idle
            case "check" where parts.count == 1:
                // Unraid uses "check" without parity slots for a read check.
                self = .idle
            case "check" where parts.dropFirst().allSatisfy({ ["p", "q", "pq"].contains($0) }):
                self = activity == "RUNNING" ? .running : .paused
            default:
                self = .unavailable
            }
        default:
            self = .unavailable
        }
    }
}
