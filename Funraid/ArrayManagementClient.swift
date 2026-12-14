import Foundation

struct ArrayOperationDeadline: Sendable {
    let instant: ContinuousClock.Instant

    init(seconds: TimeInterval) {
        instant = ContinuousClock.now.advanced(by: .seconds(seconds))
    }

    func remaining() throws -> TimeInterval {
        try Task.checkCancellation()
        let duration = ContinuousClock.now.duration(to: instant)
        guard duration > .zero else { throw UnraidError.timedOut }
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    func run<Value: Sendable>(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        _ = try remaining()
        return try await withThrowingTaskGroup(of: Value.self) { children in
            children.addTask(operation: operation)
            children.addTask {
                try await ContinuousClock().sleep(until: instant)
                throw UnraidError.timedOut
            }
            defer { children.cancelAll() }
            guard let result = try await children.next() else { throw CancellationError() }
            _ = try remaining()
            return result
        }
    }
}

enum ArraySubmission: Equatable, Sendable {
    case acknowledged, ambiguous, transportCancelled, rejectedKey, writePermission

    var isAmbiguous: Bool { self == .ambiguous || self == .transportCancelled }
}

extension ArrayManagementAction {
    func mutation(correct: Bool) -> String {
        switch self {
        case .startArray:
            "mutation FunraidArrayStart { array { setState(input: {desiredState: START}) { state } } }"
        case .stopArray:
            "mutation FunraidArrayStop { array { setState(input: {desiredState: STOP}) { state } } }"
        case .startParity:
            "mutation FunraidParityStart { parityCheck { start(correct: \(correct)) } }"
        case .pauseParity:
            "mutation FunraidParityPause { parityCheck { pause } }"
        case .resumeParity:
            "mutation FunraidParityResume { parityCheck { resume } }"
        case .cancelParity:
            "mutation FunraidParityCancel { parityCheck { cancel } }"
        }
    }

    var mutationPath: [UnraidClient.GraphQLPath] {
        switch self {
        case .startArray, .stopArray: ["array", "setState"]
        case .startParity: ["parityCheck", "start"]
        case .pauseParity: ["parityCheck", "pause"]
        case .resumeParity: ["parityCheck", "resume"]
        case .cancelParity: ["parityCheck", "cancel"]
        }
    }

    var verificationBudget: TimeInterval { isArrayTransition ? 60 : 25 }
    var verificationAttempts: Int { isArrayTransition ? 10 : 8 }

    func verificationDelay(after attempt: Int) -> TimeInterval {
        switch attempt {
        case 0: 1
        case 1: 2
        case 2: 4
        default: isArrayTransition ? 5 : 3
        }
    }
}

extension UnraidClient {
    func performArrayAction(
        _ action: ArrayManagementAction, for profile: ServerProfile, correct: Bool = false
    ) async -> ArraySubmission {
        let deadline = ArrayOperationDeadline(seconds: action.isArrayTransition ? 30 : 10)
        do {
            let (response, acceptsData) = try await featureResponse(
                ArrayMutationResponse.self, for: profile, query: action.mutation(correct: correct),
                permission: ArraySubmissionError.writePermission, unavailable: ArraySubmissionError.ambiguous,
                arrayAction: action, deadline: deadline
            )
            return response.submission(for: action, acceptsData: acceptsData)
        } catch UnraidError.rejectedKey {
            return .rejectedKey
        } catch ArraySubmissionError.writePermission {
            return .writePermission
        } catch is CancellationError {
            return .transportCancelled
        } catch {
            return .ambiguous
        }
    }
}

private enum ArraySubmissionError: Error {
    case writePermission, ambiguous
}

private struct ArrayMutationResponse: Decodable {
    let data: [String: Field<Group>]?
    let errors: [UnraidClient.GraphQLFailure]?

    func submission(for action: ArrayManagementAction, acceptsData: Bool) -> ArraySubmission {
        let path = action.mutationPath
        let failures = (errors ?? []).filter { $0.affects(path) || $0.path?.starts(with: path) == true }
        let group = action.isArrayTransition ? "array" : "parityCheck"
        guard case let .field(field) = path.last else { return .ambiguous }
        let groupField = data?[group]
        let operationField = groupField?.value?[field]
        let payload = operationField?.value
        if payload == nil, groupField?.isMalformed != true, operationField?.isMalformed != true,
           failures.count == 1, let denial = failures.first {
            let expectedPath = denial.path == path || denial.path == Array(path.prefix(1))
            if denial.code == "UNAUTHENTICATED", expectedPath || (denial.path == nil && data == nil) {
                return .rejectedKey
            }
            if expectedPath, denial.deniesAccess { return .writePermission }
        }
        guard acceptsData, failures.isEmpty, let payload else { return .ambiguous }
        switch payload {
        case let .state(state) where action.isArrayTransition && !state.isEmpty: return .acknowledged
        case .history where !action.isArrayTransition: return .acknowledged
        default: return .ambiguous
        }
    }

    typealias Group = [String: Field<Payload>]

    struct Field<Value: Decodable>: Decodable {
        let value: Value?
        let isMalformed: Bool

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            value = try? container.decode(Value.self)
            isMalformed = value == nil && !container.decodeNil()
        }
    }

    enum Payload: Decodable {
        case state(String), history

        init(from decoder: any Decoder) throws {
            // The tagged parity fields return a JSON scalar containing a list of history objects.
            let container = try decoder.singleValueContainer()
            if let object = try? container.decode(StateValue.self) {
                self = .state(object.state)
            } else if (try? container.decode([HistoryEntry].self)) != nil {
                self = .history
            } else {
                throw UnraidError.unexpectedResponse
            }
        }

        struct StateValue: Decodable { let state: String }
        struct HistoryEntry: Decodable {
            let status: String
        }
    }
}

struct ArrayActionConfirmation: Identifiable, Equatable, Sendable {
    let id: UUID
    let origin: URL
    let generation: UUID
    let serverName: String
    let serverVersion: String
    let action: ArrayManagementAction
    let fingerprint: ArrayActionFingerprint
    let observedAt: TimeInterval
}

struct ArrayActionActivity: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case preflight
        case submitting
        case checking
        case evidenceChanged
        case rejectedKey
        case readPermission(Set<ArrayEvidenceGrant>)
        case writePermission
        case verified(ArrayVerifiedResult, ambiguousDelivery: Bool)
        case unconfirmed(ArrayUnconfirmedReason, lastObserved: String?)

        var isPending: Bool {
            switch self {
            case .preflight, .submitting, .checking: true
            default: false
            }
        }
    }

    let action: ArrayManagementAction
    let phase: Phase
}

enum ArrayVerifiedResult: Equatable, Sendable {
    case transitioned
    case parityFinished
    case parityCancelled
}

enum ArrayUnconfirmedReason: Equatable, Sendable {
    case budgetExhausted
    case readbackUnavailable
}

struct ArrayReadback {
    let confirmation: ArrayActionConfirmation
    let dispatchedAt: Date
    let correct: Bool
    let lastVerificationTime: Date
    private(set) var consecutiveTransitions = 0

    mutating func observe(_ reading: DashboardReading?, at observedAt: Date) -> ArrayVerifiedResult? {
        guard let reading, reading.name == confirmation.serverName, reading.version == confirmation.serverVersion,
              let evidence = reading.array.management, evidence.mode != .unknown else {
            consecutiveTransitions = 0
            return nil
        }
        let action = confirmation.action
        let baseline = confirmation.fingerprint
        if action.isArrayTransition {
            let destination: ArrayOperatingMode = action == .startArray ? .normal : .stopped
            if evidence.mode == destination, case .idle = evidence.work {
                consecutiveTransitions += 1
            } else {
                consecutiveTransitions = 0
            }
            return consecutiveTransitions >= 2 ? .transitioned : nil
        }
        guard evidence.mode == .normal, evidence.reconciledMembers == baseline.members,
              let prior = baseline.parity else { return nil }

        let active = evidence.activeRun(observedAt: observedAt)
        let sameActiveRun = active != nil && active == baseline.run
        switch action {
        case .pauseParity:
            guard case .active(.parity, .paused) = evidence.work, sameActiveRun,
                  let correcting = prior.correcting, evidence.parity.correcting == correcting,
                  let priorEnd = prior.ended, let end = evidence.parity.ended, end > priorEnd,
                  let start = active?.started, end >= start, evidence.parity.exit == -4,
                  withinDispatchWindow(end, at: observedAt) else { return nil }
            return .transitioned
        case .resumeParity:
            guard observedAt >= dispatchedAt, observedAt <= lastVerificationTime,
                  let run = baseline.run, let active, active.slots == run.slots,
                  case .active(.parity, .running) = evidence.work, evidence.parity.exit == 0,
                  let pausedProgress = baseline.resumeProgress, let progress = evidence.resyncProgress,
                  progress.size == pausedProgress.size, progress.position >= pausedProgress.position,
                  let correcting = prior.correcting, evidence.parity.correcting == correcting else { return nil }
            if sameActiveRun && evidence.parity.ended == prior.ended { return .transitioned }
            // Unraid can record Resume as a new start while retaining the saved position.
            guard prior.hasPauseMarker, let priorEnd = prior.ended,
                  active.started > priorEnd, evidence.parity.ended == 0,
                  withinDispatchWindow(active.started, at: observedAt) else { return nil }
            return .transitioned
        case .startParity:
            guard case let .idle(.parity(slots)) = baseline.work,
                  let start = evidence.parity.started, let previous = prior.started, start > previous,
                  withinDispatchWindow(start, at: observedAt), evidence.parity.correcting == correct else { return nil }
            if active == ParityRunIdentity(started: start, slots: slots),
               case .active(.parity, .running) = evidence.work { return .transitioned }
            guard evidence.supportsSlots(slots), case .idle(.parity(slots)) = evidence.work,
                  terminal(evidence.parity, start: start, priorEnd: prior.ended, observedAt: observedAt) == .parityFinished else {
                return nil
            }
            return .parityFinished
        case .cancelParity:
            guard let run = baseline.run, case .idle(.parity(run.slots)) = evidence.work else { return nil }
            if case .active(.parity, .paused) = baseline.work {
                // Cancelling paused work can preserve the marker written when the check was paused.
                guard observedAt <= lastVerificationTime, prior.hasPauseMarker, let end = prior.ended,
                      TimeInterval(end) < floor(dispatchedAt.timeIntervalSince1970),
                      evidence.parity.status == "CANCELLED", evidence.parity.exit == -4,
                      evidence.parity.started == run.started, evidence.parity.hasMatchingStart(observedAt: observedAt),
                      evidence.parity.ended == end, let correcting = prior.correcting,
                      evidence.parity.correcting == correcting else { return nil }
                return .parityCancelled
            }
            return terminal(evidence.parity, start: run.started, priorEnd: prior.ended, observedAt: observedAt)
        case .startArray, .stopArray:
            return nil
        }
    }

    mutating func resetTransitions() {
        consecutiveTransitions = 0
    }

    private func withinDispatchWindow(_ marker: Int, at observedAt: Date) -> Bool {
        let timestamp = TimeInterval(marker)
        return marker > 0 && timestamp >= floor(dispatchedAt.timeIntervalSince1970)
            && timestamp <= min(observedAt, lastVerificationTime).timeIntervalSince1970
    }

    private func terminal(
        _ parity: ArrayParityEvidence, start: Int, priorEnd: Int?, observedAt: Date
    ) -> ArrayVerifiedResult? {
        guard parity.started == start, parity.hasMatchingStart(observedAt: observedAt),
              let ended = parity.ended, let priorEnd, ended > priorEnd, ended >= start,
              withinDispatchWindow(ended, at: observedAt) else { return nil }
        switch (parity.status, parity.exit) {
        case ("COMPLETED", 0): return .parityFinished
        case ("CANCELLED", -4): return .parityCancelled
        default: return nil
        }
    }
}

struct ArrayManagementDependencies: Sendable {
    let read: @Sendable (ServerProfile, ArrayOperationDeadline, Bool) async throws -> DashboardReading
    let write: @Sendable (ArrayManagementAction, ServerProfile, Bool) async -> ArraySubmission
    let history: @Sendable (ServerProfile, ArrayOperationDeadline) async throws -> ParityHistoryReading
    var capabilities = ArrayManagementCapabilities.release
    var monotonicNow: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var wallNow: @Sendable () -> Date = { .now }
    var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }

    init(client: UnraidClient) {
        read = { try await client.dashboard(for: $0, deadline: $1, allowsFallback: $2) }
        write = { await client.performArrayAction($0, for: $1, correct: $2) }
        history = { try await client.parityHistory(for: $0, deadline: $1) }
    }

    init(
        read: @escaping @Sendable (ServerProfile, ArrayOperationDeadline, Bool) async throws -> DashboardReading,
        write: @escaping @Sendable (ArrayManagementAction, ServerProfile, Bool) async -> ArraySubmission,
        history: @escaping @Sendable (ServerProfile, ArrayOperationDeadline) async throws -> ParityHistoryReading = { _, _ in
            throw ParityHistoryError.unavailable
        }
    ) {
        self.read = read
        self.write = write
        self.history = history
    }
}
