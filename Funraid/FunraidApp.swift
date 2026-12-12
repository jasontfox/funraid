import Foundation
import Observation
import SwiftUI

@main
struct FunraidApp: App {
    @State private var state = FunraidState()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Group {
                    if state.isLoadingProfile {
                        ProgressView("Loading connection")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.mochaBase)
                    } else if state.profile == nil {
                        ConnectionView(state: state)
                    } else {
                        DashboardView(state: state)
                    }
                }
                .navigationTitle("Funraid")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { FunraidTitle() }
                }
                .toolbarBackground(Color.mochaBase, for: .navigationBar)
            }
            .tint(Color.mochaAccent)
            .preferredColorScheme(.dark)
            .task { await state.start() }
        }
    }
}

@Observable
@MainActor
final class FunraidState {
    private let store = ServerProfileStore()
    private let client: UnraidClient
    private let docker: FeatureLoad<DockerReading>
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
    private let descriptionArrayCheck: @Sendable (ServerProfile) async throws -> Void
    private let descriptionWriter: @Sendable (String, String, ServerProfile) async throws -> Void
    private var descriptionSaveTask: Task<Void, Never>?
    private(set) var descriptionEdit: ServerDescriptionEdit?
    var isSavingDescription: Bool { descriptionSaveTask != nil }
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
        descriptionArrayCheck: (@Sendable (ServerProfile) async throws -> Void)? = nil,
        descriptionWriter: (@Sendable (String, String, ServerProfile) async throws -> Void)? = nil,
        remoteAccessReader: (@Sendable (ServerProfile) async throws -> RemoteAccessReading)? = nil
    ) {
        let client = UnraidClient()
        self.client = client
        self.descriptionArrayCheck = descriptionArrayCheck ?? { try await client.checkDescriptionArrayState(for: $0) }
        self.descriptionWriter = descriptionWriter ?? { try await client.updateServerDescription($0, name: $1, for: $2) }
        docker = FeatureLoad(read: dockerReader ?? { try await client.dockerContainers(for: $0) })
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
        let settingsReader: @Sendable (ServerSettingsGroup, ServerProfile) async throws -> ServerSettingsReading =
            serverSettingsReader ?? { try await client.readServerSettings($0, for: $1) }
        serverSettings = Dictionary(uniqueKeysWithValues: ServerSettingsGroup.allCases.map { group in
            (group, FeatureLoad { profile in try await settingsReader(group, profile) })
        })
    }

    func start() async {
        guard !started else { return }
        started = true
        do {
            profile = try store.load()
            isLoadingProfile = false
            await refresh()
        } catch {
            startupError = error.localizedDescription
            isLoadingProfile = false
        }
    }

    func connect(address: String, enteredKey: String) async throws {
        let origin = try ServerProfile.normalizedOrigin(address)
        let key = enteredKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = try ServerProfile(
            address: origin.absoluteString,
            apiKey: key.isEmpty && profile?.origin == origin ? profile?.apiKey ?? "" : key
        )
        let fresh = try await client.dashboard(for: candidate)
        guard fresh.version != nil else { throw UnraidError.unknownVersion }
        try Task.checkCancellation()
        try store.save(candidate)

        setProfile(candidate, reading: fresh)
        startupError = nil
    }

    func refresh() async {
        guard let profile, !isRefreshing else { return }
        let requestedGeneration = generation
        isRefreshing = true
        defer {
            if generation == requestedGeneration { isRefreshing = false }
        }

        do {
            let fresh = try await client.dashboard(for: profile)
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            reading = fresh
            refreshError = nil
        } catch is CancellationError {
            return
        } catch {
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            refreshError = error.localizedDescription
        }
    }

    func removeProfile() throws {
        try store.remove()
        setProfile(nil, reading: nil)
    }

    func refreshDocker() async {
        await docker.refresh(for: profile)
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

    func refreshServerSettings() async {
        let requestedGeneration = generation
        await withTaskGroup(of: Void.self) { tasks in
            for load in serverSettings.values {
                tasks.addTask { await self.refreshFeature(load, generation: requestedGeneration) }
            }
        }
    }

    var canEditDescription: Bool {
        profile != nil && descriptionEdit == nil && currentIdentity != nil
    }

    private var currentIdentity: ServerIdentity? {
        guard let load = serverSettings[.identity], load.error == nil, !load.isLoading,
              let reading = load.reading, !reading.isPartial,
              case .identity(let identity) = reading.content, identity.isComplete else { return nil }
        return identity
    }

    var canAcknowledgeDescriptionBaseline: Bool {
        !isSavingDescription && descriptionEdit?.requiresAcknowledgment == true && currentIdentity != nil
    }

    func beginDescriptionEdit() {
        guard canEditDescription, let identity = currentIdentity, let description = identity.description else { return }
        descriptionEdit = .init(baseline: identity, draft: description)
    }

    func changeDescriptionDraft(_ draft: String) {
        guard !isSavingDescription else { return }
        descriptionEdit?.draft = draft
    }

    func cancelDescriptionEdit() {
        guard !isSavingDescription else { return }
        descriptionEdit = nil
    }

    func acknowledgeDescriptionBaseline() {
        guard canAcknowledgeDescriptionBaseline, let identity = currentIdentity else { return }
        descriptionEdit?.baseline = identity
        descriptionEdit?.requiresAcknowledgment = false
        descriptionEdit?.error = nil
    }

    func reloadDescriptionIdentity() async {
        guard !isSavingDescription else { return }
        await serverSettings[.identity]?.refresh(for: profile)
    }

    @discardableResult
    func saveDescription() -> Task<Void, Never>? {
        guard let profile, let load = serverSettings[.identity], let edit = descriptionEdit,
              !isSavingDescription, edit.canSave else { return nil }
        let requestedGeneration = generation
        descriptionEdit?.error = nil
        let task = Task {
            defer {
                if generation == requestedGeneration { descriptionSaveTask = nil }
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }

            do {
                try await descriptionArrayCheck(profile)
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                descriptionEdit?.error = descriptionFailure(error, fallback: .arrayUnavailable)
                return
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            await load.refresh(for: profile, superseding: true)
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            guard let fresh = currentIdentity, let name = fresh.name else {
                descriptionEdit?.error = identityReadFailure(load)
                return
            }
            guard fresh == edit.baseline else {
                descriptionEdit?.requiresAcknowledgment = true
                descriptionEdit?.error = .conflict
                return
            }

            do {
                try await descriptionWriter(edit.draft, name, profile)
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                let failure = descriptionFailure(error, fallback: .unconfirmed)
                if failure != .unconfirmed {
                    descriptionEdit?.error = failure
                    return
                }
            }
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            await load.refresh(for: profile, superseding: true)
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            let expected = ServerIdentity(name: name, description: edit.draft, model: fresh.model)
            if currentIdentity == expected {
                descriptionEdit = nil
                return
            }
            descriptionEdit?.requiresAcknowledgment = true
            descriptionEdit?.error = descriptionReadbackFailure(load, expected: expected)
        }
        descriptionSaveTask = task
        return task
    }

    private func descriptionFailure(_ error: any Error, fallback: ServerDescriptionError) -> ServerDescriptionError {
        if error as? UnraidError == .rejectedKey { return .rejectedKey }
        return error as? ServerDescriptionError ?? fallback
    }

    private func identityReadFailure(_ load: FeatureLoad<ServerSettingsReading>) -> ServerDescriptionError {
        if load.error as? UnraidError == .rejectedKey { return .rejectedKey }
        if load.error as? ServerSettingsReadError == .permissionRequired(.identity)
            || (load.error == nil && load.reading?.requiresPermission == true) {
            return .permissionRequired(ServerSettingsGroup.identity.permission)
        }
        return .identityUnavailable
    }

    private func descriptionReadbackFailure(
        _ load: FeatureLoad<ServerSettingsReading>, expected: ServerIdentity
    ) -> ServerDescriptionError {
        guard load.error == nil, let reading = load.reading, case .identity(let reported) = reading.content else {
            return .unconfirmed
        }
        let nameChanged = reported.name.map { !ServerIdentity.exactlyMatches($0, expected.name) } ?? false
        let modelChanged = reported.model.map { !ServerIdentity.exactlyMatches($0, expected.model) } ?? false
        return nameChanged || modelChanged ? .identityChanged(name: nameChanged, model: modelChanged) : .unconfirmed
    }

    private func refreshFeature<Reading: Sendable>(_ load: FeatureLoad<Reading>, generation requestedGeneration: UUID) async {
        guard generation == requestedGeneration else { return }
        await load.refresh(for: profile)
    }

    func setProfile(_ profile: ServerProfile?, reading: DashboardReading?) {
        generation = UUID()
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
        descriptionSaveTask?.cancel()
        descriptionSaveTask = nil
        descriptionEdit = nil
        serverSettings.values.forEach { $0.reset() }
        remoteAccess.reset()
        dockerIcons.reset()
        self.profile = profile
        self.reading = reading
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
