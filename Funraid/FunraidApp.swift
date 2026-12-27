import Foundation
import Observation
import SwiftUI

@main
struct FunraidApp: App {
    @State private var state = FunraidState()

    var body: some Scene {
        WindowGroup {
            DiagnosticsRoot(state: state)
        }
    }
}

@Observable
@MainActor
final class FunraidState {
    private let loadProfile: @MainActor () throws -> ServerProfile?
    private let saveProfile: @MainActor (ServerProfile) throws -> Void
    private let deleteProfile: @MainActor () throws -> Void
    private let verifyConnection: @MainActor (ServerProfile) async throws -> DashboardReading
    private let diagnosticNow: @MainActor () -> ContinuousClock.Instant
    private var diagnosticHistory = DiagnosticHistory()
    private let arrayDependencies: ArrayManagementDependencies
    private var dashboardRead: Task<DashboardReading, Error>?
    private var dashboardRevision = UUID()
    private(set) var arrayObservedAt: TimeInterval?
    private var arrayWriteTask: Task<Void, Never>?
    private var arrayWriter: UUID?
    private var arrayHasDispatched = false
    private var pendingArrayConfirmation: UUID?
    private(set) var arrayActivity: ArrayActionActivity?
    private var arrayRecovery: ArrayRecovery?
    private let docker: FeatureLoad<DockerReading>
    private let dockerWriter: @Sendable (DockerAction, String, ServerProfile) async throws -> DockerAcknowledgment
    private var dockerActionTask: Task<Void, Never>?
    private let dockerChecker: @Sendable (ServerProfile) async throws -> Void
    private var dockerUpdateCheckTask: Task<Void, Never>?
    private var dockerUpdateCheckSuccessTask: Task<Void, Never>?
    private(set) var dockerUpdateCheckStatus: DockerUpdateCheckStatus?
    private var uncheckedDockerUpdates: [DockerUpdateRecovery] = []
    private var dockerReplacementName: String?
    private(set) var selectedDockerID: String?
    private(set) var dockerActivity: DockerActionActivity?
    private(set) var dockerBatch: DockerBatch?
    private let overview: FeatureLoad<ServerOverviewReading>
    private let shares: FeatureLoad<SharesReading>
    private let plugins: FeatureLoad<PluginsReading>
    let virtualMachines: FeatureLoad<VirtualMachinesReading>
    let storageDetail: FeatureLoad<StorageDetailReading>
    let parityHistory: FeatureLoad<ParityHistoryReading>
    let notifications: FeatureLoad<NotificationsReading>
    private let notificationsWriter: @Sendable (NotificationMove, String, ServerProfile) async throws -> Void
    private var notificationActionTask: Task<Void, Never>?
    private(set) var pendingNotificationAction: PendingNotificationAction?
    private(set) var notificationActionError: NotificationActionError?
    let networkInterfaces: FeatureLoad<NetworkServicesReading>
    let reportedServices: FeatureLoad<NetworkServicesReading>
    let power: FeatureLoad<PowerReading>
    let systemLog: FeatureLoad<SystemLogReading>
    let bootDevices: FeatureLoad<BootDevicesReading>
    let serverSettings: [ServerSettingsGroup: FeatureLoad<ServerSettingsReading>]
    private let webGUIThemeWriter: @Sendable (WebGUITheme, ServerProfile) async throws -> Void
    private var webGUIThemeTask: Task<Void, Never>?
    private var webGUIThemeRecovery: UUID?
    private(set) var webGUIThemeDraft: WebGUITheme?
    private(set) var webGUIThemeSaveIssue: WebGUIThemeSaveIssue?
    private(set) var savedWebGUIThemeNeedsReload = false
    let remoteAccess: FeatureLoad<RemoteAccessReading>
    let dockerIcons = DockerIconLoader()
    private var started = false
    private(set) var generation = UUID()

    private(set) var profile: ServerProfile?
    private(set) var reading: DashboardReading?
    private(set) var startupError: String?
    private(set) var refreshError: String?
    private(set) var isLoadingProfile = true
    private(set) var isRefreshing = false

    var dockerReading: DockerReading? { docker.reading }
    var dockerError: (any Error)? { docker.error }
    var isLoadingDocker: Bool { docker.isLoading }

    var overviewReading: ServerOverviewReading? { overview.reading }
    var overviewError: (any Error)? { overview.error }
    var isLoadingOverview: Bool { overview.isLoading }

    var sharesReading: SharesReading? { shares.reading }
    var sharesError: (any Error)? { shares.error }
    var isLoadingShares: Bool { shares.isLoading }

    var pluginsReading: PluginsReading? { plugins.reading }
    var pluginsError: (any Error)? { plugins.error }
    var isLoadingPlugins: Bool { plugins.isLoading }

    init(
        sharesReader: (@Sendable (ServerProfile) async throws -> SharesReading)? = nil,
        overviewReader: (@Sendable (ServerProfile) async throws -> ServerOverviewReading)? = nil,
        pluginsReader: (@Sendable (ServerProfile) async throws -> PluginsReading)? = nil,
        virtualMachinesReader: (@Sendable (ServerProfile) async throws -> VirtualMachinesReading)? = nil,
        dockerReader: (@Sendable (ServerProfile) async throws -> DockerReading)? = nil,
        dockerWriter: (@Sendable (DockerAction, String, ServerProfile) async throws -> DockerAcknowledgment)? = nil,
        dockerChecker: (@Sendable (ServerProfile) async throws -> Void)? = nil,
        storageDetailReader: (@Sendable (ServerProfile) async throws -> StorageDetailReading)? = nil,
        parityHistoryReader: (@Sendable (ServerProfile) async throws -> ParityHistoryReading)? = nil,
        notificationsReader: (@Sendable (ServerProfile) async throws -> NotificationsReading)? = nil,
        notificationsWriter: (@Sendable (NotificationMove, String, ServerProfile) async throws -> Void)? = nil,
        networkInterfacesReader: (@Sendable (ServerProfile) async throws -> NetworkServicesReading)? = nil,
        reportedServicesReader: (@Sendable (ServerProfile) async throws -> NetworkServicesReading)? = nil,
        powerReader: (@Sendable (ServerProfile) async throws -> PowerReading)? = nil,
        systemLogReader: (@Sendable (ServerProfile) async throws -> SystemLogReading)? = nil,
        bootDevicesReader: (@Sendable (ServerProfile) async throws -> BootDevicesReading)? = nil,
        serverSettingsReader: (@Sendable (ServerSettingsGroup, ServerProfile) async throws -> ServerSettingsReading)? = nil,
        webGUIThemeWriter: (@Sendable (WebGUITheme, ServerProfile) async throws -> Void)? = nil,
        remoteAccessReader: (@Sendable (ServerProfile) async throws -> RemoteAccessReading)? = nil,
        arrayDependencies: ArrayManagementDependencies? = nil,
        diagnosticNow: @escaping @MainActor () -> ContinuousClock.Instant = { .now },
        loadProfile: (@MainActor () throws -> ServerProfile?)? = nil,
        saveProfile: (@MainActor (ServerProfile) throws -> Void)? = nil,
        deleteProfile: (@MainActor () throws -> Void)? = nil,
        verifyConnection: (@MainActor (ServerProfile) async throws -> DashboardReading)? = nil
    ) {
        let client = UnraidClient()
        let store = ServerProfileStore()
        self.loadProfile = loadProfile ?? { try store.load() }
        self.saveProfile = saveProfile ?? { try store.save($0) }
        self.deleteProfile = deleteProfile ?? { try store.remove() }
        self.verifyConnection = verifyConnection ?? { try await client.dashboard(for: $0) }
        self.diagnosticNow = diagnosticNow
        self.arrayDependencies = arrayDependencies ?? ArrayManagementDependencies(client: client)
        docker = FeatureLoad(read: dockerReader ?? { try await client.dockerContainers(for: $0) })
        self.dockerWriter = dockerWriter ?? { try await client.performDockerAction($0, id: $1, for: $2) }
        self.dockerChecker = dockerChecker ?? { try await client.checkDockerUpdates(for: $0) }
        overview = FeatureLoad(read: overviewReader ?? { try await client.serverOverview(for: $0) })
        shares = FeatureLoad(read: sharesReader ?? { try await client.shares(for: $0) })
        plugins = FeatureLoad(read: pluginsReader ?? { try await client.installedPlugins(for: $0) })
        virtualMachines = FeatureLoad(read: virtualMachinesReader ?? { try await client.virtualMachines(for: $0) })
        storageDetail = FeatureLoad(read: storageDetailReader ?? { try await client.storageDetail(for: $0) })
        parityHistory = FeatureLoad(read: parityHistoryReader ?? { try await client.parityHistory(for: $0) })
        notifications = FeatureLoad(read: notificationsReader ?? { try await client.notifications(for: $0) })
        self.notificationsWriter = notificationsWriter ?? { try await client.moveNotification($0, id: $1, for: $2) }
        networkInterfaces = FeatureLoad(read: networkInterfacesReader ?? { try await client.readNetworkInterfaces(for: $0) })
        reportedServices = FeatureLoad(read: reportedServicesReader ?? { try await client.readReportedServices(for: $0) })
        power = FeatureLoad(read: powerReader ?? { try await client.fetchPower(for: $0) })
        systemLog = FeatureLoad(read: systemLogReader ?? { try await client.fetchSystemLog(for: $0) })
        bootDevices = FeatureLoad(read: bootDevicesReader ?? { try await client.fetchBootDevices(for: $0) })
        remoteAccess = FeatureLoad(read: remoteAccessReader ?? { try await client.readRemoteAccess(for: $0) })
        self.webGUIThemeWriter = webGUIThemeWriter ?? { try await client.setWebGUITheme($0, for: $1) }
        let settingsReader: @Sendable (ServerSettingsGroup, ServerProfile) async throws -> ServerSettingsReading =
            serverSettingsReader ?? { try await client.readServerSettings($0, for: $1) }
        serverSettings = Dictionary(uniqueKeysWithValues: ServerSettingsGroup.allCases.map { group in
            (group, FeatureLoad { profile in try await settingsReader(group, profile) })
        })
        observeDiagnosticFailures(overview, as: .readOverview)
        observeDiagnosticFailures(shares, as: .readShares)
        observeDiagnosticFailures(plugins, as: .readPlugins)
        observeDiagnosticFailures(virtualMachines, as: .readVirtualMachines)
        observeDiagnosticFailures(docker, as: .readDocker)
        observeDiagnosticFailures(storageDetail, as: .readStorage)
        observeDiagnosticFailures(parityHistory, as: .readParityHistory)
        observeDiagnosticFailures(notifications, as: .readNotifications)
        observeDiagnosticFailures(networkInterfaces, as: .readNetworkInterfaces)
        observeDiagnosticFailures(reportedServices, as: .readReportedServices)
        observeDiagnosticFailures(power, as: .readPower)
        observeDiagnosticFailures(systemLog, as: .readSystemLog)
        observeDiagnosticFailures(bootDevices, as: .readBootDevices)
        observeDiagnosticFailures(remoteAccess, as: .readRemoteAccess)
        observeDiagnosticFailures(serverSettings[.identity], as: .readSettingsIdentity)
        observeDiagnosticFailures(serverSettings[.license], as: .readSettingsLicense)
        observeDiagnosticFailures(serverSettings[.time], as: .readSettingsTime)
        observeDiagnosticFailures(serverSettings[.roles], as: .readSettingsRoles)
        observeDiagnosticFailures(serverSettings[.webGUI], as: .readSettingsWebGUI)
    }

    var hasDiagnosticFailures: Bool { !diagnosticHistory.isEmpty }

    func makeDiagnosticReport() -> DiagnosticReport {
        diagnosticHistory.makeReport(environment: .current(), at: diagnosticNow())
    }

    private func observeDiagnosticFailures<Reading: Sendable>(
        _ load: FeatureLoad<Reading>?, as operation: DiagnosticOperation
    ) {
        load?.onCommittedFailure = { [weak self] error in
            guard let self else { return }
            self.recordDiagnostic(operation, category: .classify(error), generation: self.generation)
        }
    }

    private func recordDiagnostic(
        _ operation: DiagnosticOperation, category: DiagnosticCategory?, generation requestedGeneration: UUID
    ) {
        guard generation == requestedGeneration, let category, !Task.isCancelled else { return }
        diagnosticHistory.record(operation, category: category, at: diagnosticNow())
    }

    func start() async {
        guard !started else { return }
        started = true
        let requestedGeneration = generation
        do {
            profile = try loadProfile()
            isLoadingProfile = false
            await refresh()
        } catch {
            startupError = error.localizedDescription
            recordDiagnostic(.loadConnection, category: .classify(error), generation: requestedGeneration)
            isLoadingProfile = false
        }
    }

    func connect(address: String, enteredKey: String) async throws {
        let requestedGeneration = generation
        var operation = DiagnosticOperation.validateConnection
        do {
            let origin = try ServerProfile.normalizedOrigin(address)
            let key = enteredKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = try ServerProfile(
                address: origin.absoluteString,
                apiKey: key.isEmpty && profile?.origin == origin ? profile?.apiKey ?? "" : key
            )
            operation = .verifyConnection
            let fresh = try await verifyConnection(candidate)
            guard fresh.version != nil else { throw UnraidError.unknownVersion }
            guard generation == requestedGeneration, !Task.isCancelled else { throw CancellationError() }
            operation = .saveConnection
            try saveProfile(candidate)

            setProfile(candidate, reading: fresh)
            startupError = nil
        } catch {
            guard generation == requestedGeneration, !Task.isCancelled else { throw CancellationError() }
            recordDiagnostic(operation, category: .classify(error), generation: requestedGeneration)
            throw error
        }
    }

    func refresh() async {
        guard let profile else { return }
        if let dashboardRead {
            _ = await dashboardRead.result
            return
        }
        guard arrayActivity?.phase.isPending != true else { return }
        let requestedGeneration = generation
        let deadline = ArrayOperationDeadline(seconds: arrayRecovery == nil ? 15 : 5)
        let result = await readDashboard(
            for: profile, generation: requestedGeneration, deadline: deadline, allowsFallback: true
        )
        guard generation == requestedGeneration, !Task.isCancelled else { return }
        await reconcileArray(after: result, for: profile, generation: requestedGeneration, deadline: deadline)
    }

    func arrayEligibility(_ action: ArrayManagementAction) -> Result<ArrayActionFingerprint, ArrayUnavailableReason> {
        guard arrayWriter == nil else { return .failure(.pending) }
        guard arrayRecovery?.awaitsStableState != true else { return .failure(.reconciliation) }
        guard let reading, let evidence = reading.array.management else { return .failure(.unavailable) }
        guard arrayEvidenceIsFresh, reading.name != nil else { return .failure(.stale) }
        return arrayEligibility(action, in: reading, evidence: evidence)
    }

    var arrayEvidenceIsFresh: Bool {
        guard let arrayObservedAt else { return false }
        return (0..<10).contains(arrayDependencies.monotonicNow() - arrayObservedAt)
    }

    var arrayExpiryDelay: TimeInterval? {
        arrayObservedAt.map { max(0, 10 - (arrayDependencies.monotonicNow() - $0)) }
    }

    private func arrayEligibility(
        _ action: ArrayManagementAction, in reading: DashboardReading, evidence: ArrayManagementEvidence
    ) -> Result<ArrayActionFingerprint, ArrayUnavailableReason> {
        evidence.eligibility(action, version: reading.version, at: arrayDependencies.wallNow(),
                             capabilities: arrayDependencies.capabilities)
    }

    func arrayConfirmation(for action: ArrayManagementAction) -> ArrayActionConfirmation? {
        guard let profile, let name = reading?.name, let version = reading?.version, let arrayObservedAt,
              case let .success(fingerprint) = arrayEligibility(action) else { return nil }
        let id = UUID()
        pendingArrayConfirmation = id
        return ArrayActionConfirmation(id: id, origin: profile.origin, generation: generation, serverName: name,
                                       serverVersion: version, action: action, fingerprint: fingerprint, observedAt: arrayObservedAt)
    }

    func dismissArrayConfirmation(_ confirmation: ArrayActionConfirmation) {
        if pendingArrayConfirmation == confirmation.id { pendingArrayConfirmation = nil }
    }

    @discardableResult
    func beginArrayAction(_ confirmation: ArrayActionConfirmation, correct: Bool = false) -> Task<Void, Never>? {
        guard pendingArrayConfirmation == confirmation.id else { return nil }
        pendingArrayConfirmation = nil
        guard !correct || confirmation.action == .startParity,
              let profile, generation == confirmation.generation, profile.origin == confirmation.origin,
              reading?.name == confirmation.serverName, reading?.version == confirmation.serverVersion,
              arrayEligibility(confirmation.action) == .success(confirmation.fingerprint),
              (0..<10).contains(arrayDependencies.monotonicNow() - confirmation.observedAt) else { return nil }
        let writer = UUID()
        arrayWriter = writer
        arrayRecovery = nil
        arrayActivity = .init(action: confirmation.action, phase: .preflight)
        supersedeDashboardRead()
        let task = Task {
            defer {
                if self.arrayWriter == writer {
                    self.arrayWriter = nil
                    self.arrayWriteTask = nil
                    self.arrayHasDispatched = false
                }
            }
            let outcome = await self.runArrayAction(confirmation, for: profile, writer: writer, correct: correct)
            if self.generation == confirmation.generation, self.arrayWriter == writer,
               self.arrayActivity?.phase.isPending == true {
                self.arrayObservedAt = nil
                self.arrayActivity = .init(action: confirmation.action, phase: self.arrayHasDispatched
                    ? .unconfirmed(.readbackUnavailable, lastObserved: nil) : .evidenceChanged)
            }
            guard self.generation == confirmation.generation, self.arrayWriter == writer, !Task.isCancelled,
                  !outcome.transportCancelled,
                  let phase = self.arrayActivity?.phase else { return }
            self.recordArrayResult(confirmation.action, phase: phase, preflightFailure: outcome.preflightFailure,
                                   generation: confirmation.generation)
        }
        arrayWriteTask = task
        return task
    }

    private func recordArrayResult(
        _ action: ArrayManagementAction, phase: ArrayActionActivity.Phase,
        preflightFailure: DiagnosticCategory?, generation: UUID
    ) {
        let operation: DiagnosticOperation
        switch action {
        case .startArray: return
        case .stopArray: operation = .stopArray
        case .startParity: operation = .startParity
        case .pauseParity: operation = .pauseParity
        case .resumeParity: operation = .resumeParity
        case .cancelParity: operation = .cancelParity
        }
        let category: DiagnosticCategory?
        switch phase {
        case .rejectedKey: category = .authentication
        case .readPermission, .writePermission: category = .permissions
        case .unconfirmed: category = .actionUnconfirmed
        case .evidenceChanged: category = preflightFailure
        default: return
        }
        recordDiagnostic(operation, category: category, generation: generation)
    }

    private func supersedeDashboardRead() {
        dashboardRead?.cancel()
        dashboardRead = nil
        dashboardRevision = UUID()
        arrayObservedAt = nil
        isRefreshing = false
    }

    private struct DashboardObservation {
        let revision: UUID
        let startedAt: TimeInterval
        let result: Result<DashboardReading, Error>
        var reading: DashboardReading? { try? result.get() }
    }

    private func readDashboard(
        for profile: ServerProfile, generation requestedGeneration: UUID, deadline: ArrayOperationDeadline,
        allowsFallback: Bool, recordsDiagnosticRead: Bool = true
    ) async -> DashboardObservation? {
        guard generation == requestedGeneration, !Task.isCancelled else { return nil }
        let revision = UUID()
        dashboardRevision = revision
        isRefreshing = true
        let read = arrayDependencies.read
        let startedAt = arrayDependencies.monotonicNow()
        let task = Task {
            try await deadline.run { try await read(profile, deadline, allowsFallback) }
        }
        dashboardRead = task
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        guard generation == requestedGeneration, revision == dashboardRevision else { return nil }
        dashboardRead = nil
        isRefreshing = false
        guard !Task.isCancelled else {
            arrayObservedAt = nil
            return nil
        }
        switch result {
        case let .success(fresh):
            reading = fresh
            refreshError = nil
            arrayObservedAt = fresh.array.management == nil ? nil : arrayDependencies.monotonicNow()
        case let .failure(error):
            arrayObservedAt = nil
            if !(error is CancellationError) {
                refreshError = error.localizedDescription
                if recordsDiagnosticRead {
                    recordDiagnostic(.readDashboard, category: .classify(error), generation: requestedGeneration)
                }
            }
        }
        return DashboardObservation(revision: revision, startedAt: startedAt, result: result)
    }

    private func runArrayAction(
        _ confirmation: ArrayActionConfirmation, for profile: ServerProfile, writer: UUID, correct: Bool
    ) async -> (preflightFailure: DiagnosticCategory?, transportCancelled: Bool) {
        let action = confirmation.action
        let requestedGeneration = confirmation.generation
        let deadline = ArrayOperationDeadline(seconds: 10)
        func inScope() -> Bool {
            generation == requestedGeneration && arrayWriter == writer && !Task.isCancelled
        }

        var preflight = await readDashboard(for: profile, generation: requestedGeneration, deadline: deadline,
                                            allowsFallback: true, recordsDiagnosticRead: false)
        guard inScope() else { return (nil, false) }
        var problem = arrayPreflightProblem(preflight, confirmation: confirmation)
        if problem == nil, action.requiresActiveRun, let first = preflight,
           first.startedAt - confirmation.observedAt <= 1 {
            let delay = 1.01 - (arrayDependencies.monotonicNow() - confirmation.observedAt)
            if delay > 0 {
                do {
                    let sleep = arrayDependencies.sleep
                    try await deadline.run { try await sleep(delay) }
                } catch {
                    if inScope() { arrayActivity = .init(action: action, phase: .evidenceChanged) }
                    return (nil, false)
                }
            }
            preflight = await readDashboard(for: profile, generation: requestedGeneration, deadline: deadline,
                                            allowsFallback: false, recordsDiagnosticRead: false)
            guard inScope() else { return (nil, false) }
            problem = arrayPreflightProblem(preflight, confirmation: confirmation)
            if let preflight, preflight.startedAt - confirmation.observedAt <= 1 { problem = .evidenceChanged }
        }

        guard inScope(), dashboardRevision == preflight?.revision,
              (try? deadline.remaining()) != nil, problem == nil else {
            guard inScope() else { return (nil, false) }
            arrayActivity = .init(action: action, phase: problem ?? .evidenceChanged)
            guard let preflight, dashboardRevision == preflight.revision,
                  case let .failure(error) = preflight.result else { return (nil, false) }
            return (.classify(error), false)
        }

        let dispatchedAt = arrayDependencies.wallNow()
        arrayObservedAt = nil
        arrayHasDispatched = true
        arrayActivity = .init(action: action, phase: .submitting)
        let delivery = await arrayDependencies.write(action, profile, correct)
        guard inScope() else { return (nil, false) }
        switch delivery {
        case .rejectedKey, .writePermission:
            arrayActivity = .init(action: action, phase: delivery == .rejectedKey ? .rejectedKey : .writePermission)
        case .acknowledged, .ambiguous, .transportCancelled:
            arrayActivity = .init(action: action, phase: .checking)
            await verifyArray(confirmation, for: profile, writer: writer, dispatchedAt: dispatchedAt,
                              delivery: delivery, correct: correct)
        }
        return (nil, delivery == .transportCancelled)
    }

    private func arrayPreflightProblem(
        _ observation: DashboardObservation?, confirmation: ArrayActionConfirmation
    ) -> ArrayActionActivity.Phase? {
        if let observation, case let .failure(error) = observation.result {
            if error as? UnraidError == .rejectedKey { return .rejectedKey }
            if error as? UnraidError == .insufficientPermissions { return .readPermission([.array, .variables]) }
        }
        guard let reading = observation?.reading, reading.name == confirmation.serverName,
              reading.version == confirmation.serverVersion,
              let evidence = reading.array.management else { return .evidenceChanged }
        let eligibility = arrayEligibility(confirmation.action, in: reading, evidence: evidence)
        switch eligibility {
        case let .success(fingerprint) where fingerprint == confirmation.fingerprint: return nil
        case let .failure(.readGrant(grants)): return .readPermission(grants)
        default: return .evidenceChanged
        }
    }

    private struct ArrayRecovery {
        var readback: ArrayReadback
        let ambiguousDelivery: Bool
        var awaitsStableState = true
        var lastStable: StableArrayReading?
    }

    private struct StableArrayReading: Equatable {
        let mode: ArrayOperatingMode
        let work: ArrayDiskWork
        let run: ParityRunIdentity?
    }

    private func verifyArray(
        _ confirmation: ArrayActionConfirmation, for profile: ServerProfile, writer: UUID,
        dispatchedAt: Date, delivery: ArraySubmission, correct: Bool
    ) async {
        let action = confirmation.action
        let requestedGeneration = confirmation.generation
        let end = ArrayOperationDeadline(seconds: action.verificationBudget)
        var readback = ArrayReadback(confirmation: confirmation, dispatchedAt: dispatchedAt, correct: correct,
                                     lastVerificationTime: arrayDependencies.wallNow().addingTimeInterval(action.verificationBudget))
        var lastObserved: String?
        var reason: ArrayUnconfirmedReason = .budgetExhausted
        for attempt in 0..<action.verificationAttempts {
            guard generation == requestedGeneration, arrayWriter == writer, !Task.isCancelled,
                  let remaining = try? end.remaining(), remaining > 0 else { break }
            let observationDeadline = ArrayOperationDeadline(seconds: min(remaining, 5))
            let observation = await readDashboard(for: profile, generation: requestedGeneration,
                                                  deadline: observationDeadline, allowsFallback: action.isArrayTransition,
                                                  recordsDiagnosticRead: false)
            guard generation == requestedGeneration, arrayWriter == writer, !Task.isCancelled,
                  dashboardRevision == observation?.revision else { return }
            if let observation, case let .failure(error) = observation.result {
                let failure = error as? UnraidError
                if failure == .rejectedKey {
                    arrayActivity = .init(action: action, phase: .rejectedKey)
                    reason = .readbackUnavailable
                    break
                }
                if failure == .insufficientPermissions {
                    arrayActivity = .init(action: action, phase: .readPermission([.array, .variables]))
                    reason = .readbackUnavailable
                    break
                }
            }
            if let evidence = observation?.reading?.array.management {
                lastObserved = "\(evidence.mode.rawValue) · \(evidence.work.title)"
                if !evidence.grants.isEmpty, evidence.mode == .unknown || evidence.work == .unknown
                    || (!action.isArrayTransition && evidence.reconciledMembers == nil) {
                    arrayActivity = .init(action: action, phase: .readPermission(evidence.grants))
                    reason = .readbackUnavailable
                    break
                }
            }
            let result = await arrayResult(&readback, observation: observation, for: profile, deadline: observationDeadline)
            guard generation == requestedGeneration, arrayWriter == writer, !Task.isCancelled,
                  dashboardRevision == observation?.revision else { return }
            if let result {
                arrayActivity = .init(action: action, phase: .verified(result, ambiguousDelivery: delivery.isAmbiguous))
                return
            }
            guard attempt + 1 < action.verificationAttempts, let remaining = try? end.remaining() else { break }
            do {
                let delay = min(action.verificationDelay(after: attempt), remaining)
                try await arrayDependencies.sleep(delay)
            } catch {
                break
            }
        }
        guard generation == requestedGeneration, arrayWriter == writer else { return }
        readback.resetTransitions()
        arrayRecovery = ArrayRecovery(readback: readback, ambiguousDelivery: delivery.isAmbiguous)
        arrayObservedAt = nil
        if arrayActivity?.phase.isPending == true {
            arrayActivity = .init(action: action, phase: .unconfirmed(reason, lastObserved: lastObserved))
        }
    }

    private func arrayResult(
        _ readback: inout ArrayReadback, observation: DashboardObservation?, for profile: ServerProfile,
        deadline: ArrayOperationDeadline
    ) async -> ArrayVerifiedResult? {
        guard let result = readback.observe(observation?.reading, at: arrayDependencies.wallNow()) else { return nil }
        // An immediately terminal Start needs corroboration when no running sample was observed.
        guard result == .parityFinished, readback.confirmation.action == .startParity else { return result }
        guard let start = observation?.reading?.array.management?.parity.started,
              let end = observation?.reading?.array.management?.parity.ended else { return nil }
        let load = arrayDependencies.history
        guard let history = try? await deadline.run({ try await load(profile, deadline) }),
              !history.isPartial else { return nil }
        let matching = history.rows.filter { $0.date.timeIntervalSince1970 == TimeInterval(start) }
        guard matching.count == 1, let row = matching.first, row.status == .completed,
              row.durationSeconds == end - start else { return nil }
        return result
    }

    private func reconcileArray(after observation: DashboardObservation?, for profile: ServerProfile,
                                generation requestedGeneration: UUID, deadline: ArrayOperationDeadline) async {
        guard var recovery = arrayRecovery, arrayWriter == nil,
              let observation, dashboardRevision == observation.revision else { return }
        let result = await arrayResult(&recovery.readback, observation: observation, for: profile, deadline: deadline)
        guard generation == requestedGeneration, dashboardRevision == observation.revision, arrayWriter == nil,
              !Task.isCancelled else { return }
        if let result {
            arrayActivity = .init(action: recovery.readback.confirmation.action,
                                  phase: .verified(result, ambiguousDelivery: recovery.ambiguousDelivery))
            arrayRecovery = nil
            return
        }
        guard let fresh = observation.reading,
              fresh.name == recovery.readback.confirmation.serverName,
              fresh.version == recovery.readback.confirmation.serverVersion,
              let evidence = fresh.array.management else {
            recovery.lastStable = nil
            recovery.awaitsStableState = true
            arrayRecovery = recovery
            return
        }
        let run = evidence.activeRun(observedAt: arrayDependencies.wallNow())
        let stable = StableArrayReading(mode: evidence.mode, work: evidence.work, run: run)
        let hasEligibleAction = ArrayManagementAction.allCases.contains {
            if case .success = arrayEligibility($0, in: fresh, evidence: evidence) { true } else { false }
        }
        recovery.awaitsStableState = !hasEligibleAction || recovery.lastStable != stable
        recovery.lastStable = hasEligibleAction ? stable : nil
        arrayRecovery = recovery
    }

    func removeProfile() throws {
        let requestedGeneration = generation
        do {
            try deleteProfile()
        } catch {
            recordDiagnostic(.removeConnection, category: .classify(error), generation: requestedGeneration)
            throw error
        }
        setProfile(nil, reading: nil)
    }

    func refreshDocker() async {
        guard dockerBatch?.phase.isRunning != true else { return }
        let requestedGeneration = generation
        let fresh = await docker.refresh(for: profile)
        if generation == requestedGeneration, let fresh, fresh == dockerReading, dockerError == nil,
           dockerUpdateCheckStatus == .reloadFailed {
            dockerUpdateCheckStatus = .finished
        }
    }

    var dockerBatchPreview: DockerBatch? {
        guard let reading = dockerReading else { return nil }
        return DockerBatch(generation: generation, snapshot: reading, needsCheck: dockerUpdateNeedsCheck)
    }

    var canReviewDockerBatch: Bool {
        dockerReadingIsUsable && selectedDockerID == nil && dockerActivity?.action != .update
            && dockerBatchPreview?.targets.isEmpty == false
    }

    func reviewDockerBatch() {
        guard canReviewDockerBatch else { return }
        dockerActivity = nil
        dockerBatch = dockerBatchPreview
    }

    @discardableResult
    func beginDockerBatch() -> Task<Void, Never>? {
        guard let batch = dockerBatch, batch.phase == .review else { return nil }
        guard let profile, selectedDockerID == nil, dockerIsIdle, dockerBatchPreview == batch else {
            dockerBatch?.phase = .staleReview
            return nil
        }

        dockerBatch?.phase = .running(index: 0)
        let task = Task {
            defer { if generation == batch.generation { dockerActionTask = nil } }
            await runDockerBatch(batch, profile: profile)
        }
        dockerActionTask = task
        return Task { await task.value }
    }

    func dismissDockerBatch() {
        guard dockerBatch?.phase.isRunning != true else { return }
        dockerBatch = nil
    }

    private func runDockerBatch(_ batch: DockerBatch, profile: ServerProfile) async {
        for (index, target) in batch.targets.enumerated() {
            guard generation == batch.generation else { return }
            dockerBatch?.phase = .running(index: index)
            dockerActivity = DockerActionActivity(action: .update, container: target, phase: .checkingContainer)
            let confirmation = DockerActionConfirmation(action: .update, generation: batch.generation,
                                                        snapshot: batch.snapshot, container: target)
            await runDockerAction(confirmation, profile: profile, isBatch: true)
            guard generation == batch.generation else { return }
            let outcome = DockerBatch.terminalOutcome(for: target, phase: dockerActivity?.phase)
            if let recovery = outcome.recovery {
                uncheckedDockerUpdates.append(recovery)
                recordDockerResult(.update, result: outcome.result, generation: batch.generation)
            }
            dockerBatch?.outcomes.append(outcome.result)
            dockerActivity = nil
            switch outcome.result {
            case .confirmed, .changedBeforeDispatch:
                continue
            default:
                dockerBatch?.phase = .finished
                return
            }
        }
        dockerBatch?.phase = .finished
    }

    var canCheckDockerUpdates: Bool {
        dockerReadingIsUsable && dockerReading?.containers.isEmpty == false
    }

    var showsDockerUpdateCheckSuccess: Bool {
        dockerUpdateCheckSuccessTask != nil
    }

    @discardableResult
    func beginDockerUpdateCheck() -> Task<Void, Never>? {
        guard canCheckDockerUpdates, !showsDockerUpdateCheckSuccess, let profile else { return nil }
        let requestedGeneration = generation
        dockerUpdateCheckStatus = .checking
        let task = Task {
            await runDockerUpdateCheck(for: profile, generation: requestedGeneration)
        }
        dockerUpdateCheckTask = task
        return task
    }

    private func runDockerUpdateCheck(for profile: ServerProfile, generation requestedGeneration: UUID) async {
        defer { if generation == requestedGeneration { dockerUpdateCheckTask = nil } }
        guard generation == requestedGeneration else { return }
        do {
            try await dockerChecker(profile)
        } catch {
            guard generation == requestedGeneration else { return }
            if error as? UnraidError == .rejectedKey {
                dockerUpdateCheckStatus = .rejectedKey
            } else {
                dockerUpdateCheckStatus = .failed(error as? DockerUpdateCheckError ?? .unconfirmed)
            }
            recordDiagnostic(.dockerCheckUpdates, category: DiagnosticCategory.classify(error), generation: requestedGeneration)
            return
        }
        guard generation == requestedGeneration else { return }
        let fresh = await docker.refresh(for: profile, superseding: true)
        guard generation == requestedGeneration else { return }
        dockerUpdateCheckStatus = fresh != nil ? .finished : .reloadFailed
        if fresh != nil {
            dockerUpdateCheckSuccessTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                self?.dockerUpdateCheckSuccessTask = nil
            }
        }
    }

    var selectedDockerContainer: DockerContainer? {
        dockerReading?.containers.first {
            $0.id == selectedDockerID && (dockerReplacementName == nil || $0.primaryName == dockerReplacementName)
        }
    }

    func selectDockerContainer(_ id: String?) {
        selectedDockerID = id
        dockerReplacementName = nil
        if dockerActivity?.phase.isPending == false, dockerActivity?.action != .update {
            dockerActivity = nil
        }
    }

    func dockerUpdateNeedsCheck(_ container: DockerContainer) -> Bool {
        uncheckedDockerUpdates.contains { $0.matches(container) }
    }

    func acknowledgeDockerUpdateCheck(_ container: DockerContainer) {
        guard dockerReadingIsUsable, selectedDockerContainer == container else { return }
        uncheckedDockerUpdates.removeAll { $0.matches(container) }
    }

    private var dockerReadingIsUsable: Bool {
        dockerBatch == nil && dockerIsIdle
    }

    private var dockerIsIdle: Bool {
        profile != nil && dockerError == nil && !isLoadingDocker &&
            dockerUpdateCheckStatus != .checking && dockerActivity?.phase.isPending != true
    }

    func dockerConfirmation(for action: DockerAction, container: DockerContainer) -> DockerActionConfirmation? {
        guard dockerReadingIsUsable, let reading = dockerReading, selectedDockerContainer == container,
              action.isEligible(container), action != .update || !dockerUpdateNeedsCheck(container) else { return nil }
        return DockerActionConfirmation(action: action, generation: generation, snapshot: reading, container: container)
    }

    @discardableResult
    func beginDockerAction(_ confirmation: DockerActionConfirmation) -> Task<Void, Never>? {
        guard confirmation.generation == generation, dockerBatch == nil,
              dockerUpdateCheckStatus != .checking,
              dockerActivity?.phase.isPending != true, let profile else { return nil }
        let action = confirmation.action
        let container = confirmation.container
        // Validate before starting the profile-owned task. No view task owns a dispatched write.
        guard dockerConfirmation(for: action, container: container) == confirmation else {
            dockerActivity = DockerActionActivity(action: action, container: container, phase: .result(.changedBeforeDispatch))
            return nil
        }
        dockerActivity = DockerActionActivity(action: action, container: container, phase: .checkingContainer)
        let task = Task {
            defer { if generation == confirmation.generation { dockerActionTask = nil } }
            await runDockerAction(confirmation, profile: profile)
        }
        dockerActionTask = task
        return task
    }

    func dismissDockerActivity() {
        if dockerActivity?.phase.isPending == false { dockerActivity = nil }
    }

    private func runDockerAction(
        _ confirmation: DockerActionConfirmation, profile: ServerProfile, isBatch: Bool = false
    ) async {
        let action = confirmation.action
        let container = confirmation.container
        let requestedGeneration = confirmation.generation
        guard generation == requestedGeneration else { return }

        var preflightFailure: DiagnosticCategory?
        let preflight = await docker.refresh(for: profile, superseding: true, recordDiagnosticRead: false) {
            preflightFailure = .classify($0)
        }
        guard generation == requestedGeneration else { return }
        guard let preflight else {
            let issue: DockerActionActivity.Result
            switch (dockerError as? UnraidError, dockerError as? DockerReadError) {
            case (.rejectedKey, _): issue = .rejectedKey
            case (_, .permissionRequired): issue = .readPermissionRequired
            default: issue = .preflightFailed
            }
            dockerActivity?.phase = .result(issue)
            if let preflightFailure {
                recordDockerResult(action, result: issue, preflightFailure: preflightFailure, generation: requestedGeneration)
            }
            return
        }
        guard let target = preflight.containers.first(where: { $0.id == container.id }),
              action.canDispatch(to: target, confirmed: container),
              action != .update || !dockerUpdateNeedsCheck(target),
              !isBatch || DockerBatch.exclusionReason(for: target, needsCheck: false) == nil else {
            dockerActivity?.phase = .result(.changedBeforeDispatch)
            return
        }

        dockerActivity?.phase = .writing
        let receipt: DockerAcknowledgment?
        var writeCancelled = false
        do {
            receipt = try await dockerWriter(action, target.id, profile)
        } catch {
            guard generation == requestedGeneration else { return }
            switch (error as? UnraidError, error as? DockerActionError) {
            case (.rejectedKey, _):
                dockerActivity?.phase = .result(.rejectedKey)
                recordDockerResult(action, result: .rejectedKey, generation: requestedGeneration)
                return
            case (_, .writePermissionRequired):
                dockerActivity?.phase = .result(.writePermissionRequired)
                recordDockerResult(action, result: .writePermissionRequired, generation: requestedGeneration)
                return
            default:
                receipt = nil
                writeCancelled = isDiagnosticCancellation(error)
            }
        }
        guard generation == requestedGeneration else { return }
        dockerActivity?.phase = .checkingResult
        let fresh = await docker.refresh(for: profile, superseding: true, recordDiagnosticRead: false)
        guard generation == requestedGeneration else { return }
        let result = dockerActionResult(action, target: target, receipt: receipt, fresh: fresh)
        dockerActivity?.phase = .result(result)
        guard !writeCancelled, dockerError.map(isDiagnosticCancellation) != true else { return }
        recordDockerResult(action, result: result, generation: requestedGeneration)
    }

    private func recordDockerResult(
        _ action: DockerAction, result: DockerActionActivity.Result,
        preflightFailure: DiagnosticCategory? = nil, generation: UUID
    ) {
        let operation: DiagnosticOperation = switch action {
        case .start: .dockerStart
        case .stop: .dockerStop
        case .update: .dockerUpdate
        }
        let category: DiagnosticCategory?
        switch result {
        case .rejectedKey, .unconfirmed(.refreshRejectedKey): category = .authentication
        case .readPermissionRequired, .writePermissionRequired, .unconfirmed(.refreshDenied): category = .permissions
        case .preflightFailed: category = preflightFailure
        case .unconfirmed: category = .actionUnconfirmed
        case .confirmed, .changedBeforeDispatch: return
        }
        recordDiagnostic(operation, category: category, generation: generation)
    }

    private func dockerActionResult(
        _ action: DockerAction, target: DockerContainer, receipt: DockerAcknowledgment?, fresh: DockerReading?
    ) -> DockerActionActivity.Result {
        var acknowledged: DockerAcknowledgment?
        var replacement: DockerContainer?
        if action == .update, let receipt, let name = target.primaryName, receipt.primaryName == name {
            acknowledged = receipt
            replacement = fresh?.containers.first { $0.id == receipt.id && $0.primaryName == name }
            if receipt.id != target.id, selectedDockerID == target.id {
                selectedDockerID = receipt.id
                dockerReplacementName = name
            }
            if let replacement, receipt.isComplete, let imageID = receipt.imageID,
               imageID != target.imageID, replacement.imageID == imageID {
                return .confirmed(observedState: replacement.state)
            }
        }
        let original = fresh?.containers.first { $0.id == target.id }
        if let expectedState = action.expectedState, let receipt, receipt.isComplete, receipt.id == target.id,
           original?.state == expectedState {
            return .confirmed(observedState: expectedState)
        }

        if action == .update, let name = target.primaryName {
            var ids = Set([target.id])
            if let acknowledged { ids.insert(acknowledged.id) }
            uncheckedDockerUpdates.append(DockerUpdateRecovery(ids: ids, primaryName: name))
        }
        guard let fresh else {
            if dockerError as? UnraidError == .rejectedKey { return .unconfirmed(.refreshRejectedKey) }
            if dockerError as? DockerReadError == .permissionRequired { return .unconfirmed(.refreshDenied) }
            return .unconfirmed(.refreshFailed)
        }
        let sameName = fresh.containers.filter { target.primaryName != nil && $0.primaryName == target.primaryName }
        guard let observed = replacement ?? original ?? (sameName.count == 1 ? sameName.first : nil) else {
            return .unconfirmed(.targetMissing)
        }
        return .unconfirmed(.found(state: observed.state, update: observed.update, replacement: observed.id != target.id))
    }

    func refreshServerOverview() async {
        await overview.refresh(for: profile)
    }

    func refreshShares() async {
        await shares.refresh(for: profile)
    }

    func refreshPlugins() async {
        await plugins.refresh(for: profile)
    }

    struct PendingNotificationAction: Equatable {
        let move: NotificationMove
        let id: String
    }

    func canMoveNotification(_ move: NotificationMove, id: String) -> Bool {
        profile != nil && pendingNotificationAction == nil && notifications.error == nil && !notifications.isLoading
            && notifications.reading?.source(for: move)?.rows.contains(where: { $0.id == id }) == true
    }

    @discardableResult
    func moveNotification(_ move: NotificationMove, id: String) -> Task<Void, Never>? {
        guard let profile, canMoveNotification(move, id: id) else { return nil }
        let requestedGeneration = generation
        pendingNotificationAction = .init(move: move, id: id)
        notificationActionError = nil

        let task = Task {
            defer {
                if generation == requestedGeneration {
                    pendingNotificationAction = nil
                    notificationActionTask = nil
                }
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            do {
                try await notificationsWriter(move, id, profile)
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                let failure: NotificationActionError = error as? UnraidError == .rejectedKey
                    ? .rejectedKey
                    : (error as? NotificationActionError ?? .unconfirmed)
                notificationActionError = failure
                if failure != .staleSource, !isDiagnosticCancellation(error) {
                    let operation: DiagnosticOperation = move == .archive ? .archiveNotification : .markNotificationUnread
                    recordDiagnostic(operation, category: .classify(failure), generation: requestedGeneration)
                }
                if failure == .permissionRequired || failure == .rejectedKey { return }
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            await notifications.refresh(for: profile, superseding: true)
        }
        notificationActionTask = task
        return task
    }

    func refreshNetworkAndServices() async {
        let requestedGeneration = generation
        async let interfaces: Void = refreshFeature(networkInterfaces, generation: requestedGeneration)
        async let services: Void = refreshFeature(reportedServices, generation: requestedGeneration)
        _ = await (interfaces, services)
    }

    var confirmedWebGUITheme: WebGUITheme? {
        guard case .webGUI(let theme) = serverSettings[.webGUI]?.reading?.content else { return nil }
        return theme
    }

    var isSavingWebGUITheme: Bool { webGUIThemeTask != nil }

    var canSaveWebGUITheme: Bool {
        guard profile != nil, !isSavingWebGUITheme, let load = serverSettings[.webGUI],
              !load.isLoading, load.error == nil,
              let confirmedWebGUITheme, let webGUIThemeDraft, webGUIThemeDraft != confirmedWebGUITheme else {
            return false
        }
        switch webGUIThemeSaveIssue {
        case nil, .changedOnServer: return true
        case .permissionRequired, .rejectedKey, .unconfirmed: return false
        }
    }

    func selectWebGUITheme(_ theme: WebGUITheme) {
        guard !isSavingWebGUITheme else { return }
        webGUIThemeDraft = theme == confirmedWebGUITheme ? nil : theme
        savedWebGUIThemeNeedsReload = false
    }

    @discardableResult
    func saveWebGUITheme() -> Task<Void, Never>? {
        guard canSaveWebGUITheme, let profile, let load = serverSettings[.webGUI],
              let baseline = confirmedWebGUITheme, let selectedTheme = webGUIThemeDraft else { return nil }
        let requestedGeneration = generation
        webGUIThemeSaveIssue = nil
        savedWebGUIThemeNeedsReload = false
        let task = Task {
            defer {
                if generation == requestedGeneration { webGUIThemeTask = nil }
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            var preflightFailure: DiagnosticCategory?
            let preflight = await load.refresh(for: profile, superseding: true, recordDiagnosticRead: false) {
                preflightFailure = .classify($0)
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            guard case .webGUI(let currentTheme?) = preflight?.content else {
                recordDiagnostic(.saveWebGUITheme, category: preflightFailure, generation: requestedGeneration)
                return
            }
            guard currentTheme == baseline else {
                webGUIThemeSaveIssue = .changedOnServer
                return
            }

            var writeCancelled = false
            do {
                try await webGUIThemeWriter(selectedTheme, profile)
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                if error as? WebGUIThemeSaveIssue == .permissionRequired {
                    webGUIThemeSaveIssue = .permissionRequired
                    recordDiagnostic(.saveWebGUITheme, category: .permissions, generation: requestedGeneration)
                    return
                }
                if error as? UnraidError == .rejectedKey {
                    webGUIThemeSaveIssue = .rejectedKey
                    recordDiagnostic(.saveWebGUITheme, category: .authentication, generation: requestedGeneration)
                    return
                }
                writeCancelled = isDiagnosticCancellation(error)
            }

            guard generation == requestedGeneration, !Task.isCancelled else { return }
            let readback = await load.refresh(for: profile, superseding: true, recordDiagnosticRead: false)
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            if readback?.content == .webGUI(selectedTheme) {
                webGUIThemeDraft = nil
                savedWebGUIThemeNeedsReload = true
            } else {
                webGUIThemeSaveIssue = .unconfirmed
                if !writeCancelled, load.error.map(isDiagnosticCancellation) != true {
                    recordDiagnostic(.saveWebGUITheme, category: .actionUnconfirmed, generation: requestedGeneration)
                }
            }
        }
        webGUIThemeTask = task
        return task
    }

    func refreshServerSettings(manual: Bool = false) async {
        let requestedGeneration = generation
        await withTaskGroup(of: Void.self) { tasks in
            for (group, load) in serverSettings {
                tasks.addTask {
                    if group == .webGUI {
                        await self.refreshWebGUITheme(generation: requestedGeneration, manual: manual)
                    } else {
                        await self.refreshFeature(load, generation: requestedGeneration)
                    }
                }
            }
        }
    }

    func refreshWebGUITheme() async {
        await refreshWebGUITheme(generation: generation, manual: true)
    }

    private func refreshWebGUITheme(generation requestedGeneration: UUID, manual: Bool) async {
        guard generation == requestedGeneration, !Task.isCancelled, let load = serverSettings[.webGUI] else { return }
        guard manual, !isSavingWebGUITheme, webGUIThemeSaveIssue == .unconfirmed else {
            await load.refresh(for: profile)
            return
        }
        let recovery = UUID()
        webGUIThemeRecovery = recovery
        let fresh = await load.refresh(for: profile, superseding: true)
        guard generation == requestedGeneration, webGUIThemeRecovery == recovery else { return }
        webGUIThemeRecovery = nil
        if !Task.isCancelled, case .webGUI(_?) = fresh?.content {
            webGUIThemeSaveIssue = nil
        }
    }

    private func refreshFeature<Reading: Sendable>(_ load: FeatureLoad<Reading>, generation requestedGeneration: UUID) async {
        guard generation == requestedGeneration else { return }
        await load.refresh(for: profile)
    }

    func setProfile(_ profile: ServerProfile?, reading: DashboardReading?) {
        generation = UUID()
        diagnosticHistory = DiagnosticHistory()
        supersedeDashboardRead()
        if !arrayHasDispatched { arrayWriteTask?.cancel() }
        pendingArrayConfirmation = nil
        arrayActivity = nil
        arrayRecovery = nil
        dockerActionTask?.cancel()
        dockerActionTask = nil
        dockerUpdateCheckTask?.cancel()
        dockerUpdateCheckTask = nil
        dockerUpdateCheckSuccessTask?.cancel()
        dockerUpdateCheckSuccessTask = nil
        dockerUpdateCheckStatus = nil
        dockerBatch = nil
        dockerActivity = nil
        selectedDockerID = nil
        dockerReplacementName = nil
        uncheckedDockerUpdates.removeAll()
        docker.reset()
        overview.reset()
        shares.reset()
        plugins.reset()
        virtualMachines.reset()
        storageDetail.reset()
        parityHistory.reset()
        notificationActionTask?.cancel()
        notificationActionTask = nil
        pendingNotificationAction = nil
        notificationActionError = nil
        notifications.reset()
        networkInterfaces.reset()
        reportedServices.reset()
        power.reset()
        systemLog.reset()
        bootDevices.reset()
        webGUIThemeTask?.cancel()
        webGUIThemeTask = nil
        webGUIThemeRecovery = nil
        webGUIThemeDraft = nil
        webGUIThemeSaveIssue = nil
        savedWebGUIThemeNeedsReload = false
        serverSettings.values.forEach { $0.reset() }
        remoteAccess.reset()
        dockerIcons.reset()
        self.profile = profile
        self.reading = reading
        arrayObservedAt = reading?.array.management == nil ? nil : arrayDependencies.monotonicNow()
        refreshError = nil
        isRefreshing = false
    }
}

extension Color {
    static let mochaBase = Color("MochaBase")
    static let mochaSurface = Color("MochaSurface")
    static let mochaText = Color("MochaText")
    static let mochaAccent = Color("MochaAccent")
    static let mochaWarning = Color("MochaWarning")
    static let mochaGreen = Color("MochaGreen")
    static let mochaRed = Color("MochaRed")
}
