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
    private let dockerWriter: @Sendable (DockerAction, String, ServerProfile) async throws -> DockerAcknowledgment
    private var dockerActionTask: Task<Void, Never>?
    private var uncheckedDockerUpdates: [DockerUpdateRecovery] = []
    private var dockerReplacementName: String?
    private(set) var selectedDockerID: String?
    private(set) var dockerActivity: DockerActionActivity?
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
        remoteAccessReader: (@Sendable (ServerProfile) async throws -> RemoteAccessReading)? = nil
    ) {
        let client = UnraidClient()
        self.client = client
        docker = FeatureLoad(read: dockerReader ?? { try await client.dockerContainers(for: $0) })
        self.dockerWriter = dockerWriter ?? { try await client.performDockerAction($0, id: $1, for: $2) }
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
        profile != nil && dockerError == nil && !isLoadingDocker && dockerActivity?.phase.isPending != true
    }

    func dockerConfirmation(for action: DockerAction, container: DockerContainer) -> DockerActionConfirmation? {
        guard dockerReadingIsUsable, let reading = dockerReading, selectedDockerContainer == container,
              action.isEligible(container), action != .update || !dockerUpdateNeedsCheck(container) else { return nil }
        return DockerActionConfirmation(action: action, generation: generation, snapshot: reading, container: container)
    }

    @discardableResult
    func beginDockerAction(_ confirmation: DockerActionConfirmation) -> Task<Void, Never>? {
        guard confirmation.generation == generation,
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
            await runDockerAction(confirmation, profile: profile)
        }
        dockerActionTask = task
        return task
    }

    func dismissDockerActivity() {
        if dockerActivity?.phase.isPending == false { dockerActivity = nil }
    }

    private func runDockerAction(_ confirmation: DockerActionConfirmation, profile: ServerProfile) async {
        let action = confirmation.action
        let container = confirmation.container
        let requestedGeneration = confirmation.generation
        defer { if generation == requestedGeneration { dockerActionTask = nil } }

        let preflight = await docker.refresh(for: profile, superseding: true)
        guard generation == requestedGeneration else { return }
        guard let preflight else {
            let issue: DockerActionActivity.Result
            switch (dockerError as? UnraidError, dockerError as? DockerReadError) {
            case (.rejectedKey, _): issue = .rejectedKey
            case (_, .permissionRequired): issue = .readPermissionRequired
            default: issue = .preflightFailed
            }
            dockerActivity?.phase = .result(issue)
            return
        }
        guard let target = preflight.containers.first(where: { $0.id == container.id }),
              action.canDispatch(to: target, confirmed: container) else {
            dockerActivity?.phase = .result(.changedBeforeDispatch)
            return
        }

        dockerActivity?.phase = .writing
        let receipt: DockerAcknowledgment?
        do {
            receipt = try await dockerWriter(action, target.id, profile)
        } catch {
            guard generation == requestedGeneration else { return }
            switch (error as? UnraidError, error as? DockerActionError) {
            case (.rejectedKey, _):
                dockerActivity?.phase = .result(.rejectedKey)
                return
            case (_, .writePermissionRequired):
                dockerActivity?.phase = .result(.writePermissionRequired)
                return
            default: receipt = nil
            }
        }
        guard generation == requestedGeneration else { return }
        dockerActivity?.phase = .checkingResult
        let fresh = await docker.refresh(for: profile, superseding: true)
        guard generation == requestedGeneration else { return }
        dockerActivity?.phase = .result(dockerActionResult(action, target: target, receipt: receipt, fresh: fresh))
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
            let preflight = await load.refresh(for: profile, superseding: true)
            guard generation == requestedGeneration, !Task.isCancelled,
                  case .webGUI(let currentTheme?) = preflight?.content else { return }
            guard currentTheme == baseline else {
                webGUIThemeSaveIssue = .changedOnServer
                return
            }

            do {
                try await webGUIThemeWriter(selectedTheme, profile)
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                if error as? WebGUIThemeSaveIssue == .permissionRequired {
                    webGUIThemeSaveIssue = .permissionRequired
                    return
                }
                if error as? UnraidError == .rejectedKey {
                    webGUIThemeSaveIssue = .rejectedKey
                    return
                }
            }

            guard generation == requestedGeneration, !Task.isCancelled else { return }
            let readback = await load.refresh(for: profile, superseding: true)
            guard generation == requestedGeneration, !Task.isCancelled else { return }
            if readback?.content == .webGUI(selectedTheme) {
                webGUIThemeDraft = nil
                savedWebGUIThemeNeedsReload = true
            } else {
                webGUIThemeSaveIssue = .unconfirmed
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
        dockerActionTask?.cancel()
        dockerActionTask = nil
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
