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
    private let overviewReader: @Sendable (ServerProfile) async throws -> ServerOverviewReading
    private let sharesReader: @Sendable (ServerProfile) async throws -> SharesReading
    private let pluginsReader: @Sendable (ServerProfile) async throws -> PluginsReading
    let dockerIcons = DockerIconLoader()
    private var started = false
    private(set) var generation = UUID()
    private var dockerLoad: Task<Void, Never>?
    private var overviewLoad: Task<Void, Never>?
    private var sharesLoad: Task<Void, Never>?
    private var pluginsLoad: Task<Void, Never>?

    private(set) var profile: ServerProfile?
    private(set) var reading: DashboardReading?
    private(set) var startupError: String?
    private(set) var refreshError: String?
    private(set) var isLoadingProfile = true
    private(set) var isRefreshing = false
    private(set) var dockerReading: DockerReading?
    private(set) var dockerError: (any Error)?
    var isLoadingDocker: Bool { dockerLoad != nil }
    private(set) var overviewReading: ServerOverviewReading?
    private(set) var overviewError: (any Error)?
    var isLoadingOverview: Bool { overviewLoad != nil }
    private(set) var sharesReading: SharesReading?
    private(set) var sharesError: (any Error)?
    var isLoadingShares: Bool { sharesLoad != nil }
    private(set) var pluginsReading: PluginsReading?
    private(set) var pluginsError: (any Error)?
    var isLoadingPlugins: Bool { pluginsLoad != nil }

    init(
        sharesReader: (@Sendable (ServerProfile) async throws -> SharesReading)? = nil,
        overviewReader: (@Sendable (ServerProfile) async throws -> ServerOverviewReading)? = nil,
        pluginsReader: (@Sendable (ServerProfile) async throws -> PluginsReading)? = nil
    ) {
        let client = UnraidClient()
        self.client = client
        self.overviewReader = overviewReader ?? { try await client.serverOverview(for: $0) }
        self.sharesReader = sharesReader ?? { try await client.shares(for: $0) }
        self.pluginsReader = pluginsReader ?? { try await client.installedPlugins(for: $0) }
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
        if let dockerLoad {
            await dockerLoad.value
            return
        }
        guard let profile, !Task.isCancelled else { return }
        let requestedGeneration = generation
        // A pull to refresh and a screen entry can share a load even if one view task goes away.
        let load = Task {
            defer {
                if generation == requestedGeneration { dockerLoad = nil }
            }
            do {
                let fresh = try await client.dockerContainers(for: profile)
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                dockerReading = fresh
                dockerError = nil
            } catch is CancellationError {
                return
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                dockerError = error
            }
        }
        dockerLoad = load
        await load.value
    }

    func refreshServerOverview() async {
        if let overviewLoad {
            await overviewLoad.value
            return
        }
        guard let profile, !Task.isCancelled else { return }
        let requestedGeneration = generation
        let load = Task {
            defer {
                if generation == requestedGeneration { overviewLoad = nil }
            }
            do {
                let fresh = try await overviewReader(profile)
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                overviewReading = fresh
                overviewError = nil
            } catch is CancellationError {
                return
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                overviewError = error
            }
        }
        overviewLoad = load
        await load.value
    }

    func refreshShares() async {
        if let sharesLoad {
            await sharesLoad.value
            return
        }
        guard let profile, !Task.isCancelled else { return }
        let requestedGeneration = generation
        let load = Task {
            defer {
                if generation == requestedGeneration { sharesLoad = nil }
            }
            do {
                let fresh = try await sharesReader(profile)
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                sharesReading = fresh
                sharesError = nil
            } catch is CancellationError {
                return
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                sharesError = error
            }
        }
        sharesLoad = load
        await load.value
    }

    func refreshPlugins() async {
        if let pluginsLoad {
            await pluginsLoad.value
            return
        }
        guard let profile, !Task.isCancelled else { return }
        let requestedGeneration = generation
        let load = Task {
            defer {
                if generation == requestedGeneration { pluginsLoad = nil }
            }
            do {
                let fresh = try await pluginsReader(profile)
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                pluginsReading = fresh
                pluginsError = nil
            } catch is CancellationError {
                return
            } catch {
                guard generation == requestedGeneration, !Task.isCancelled else { return }
                pluginsError = error
            }
        }
        pluginsLoad = load
        await load.value
    }

    func setProfile(_ profile: ServerProfile?, reading: DashboardReading?) {
        generation = UUID()
        dockerLoad?.cancel()
        dockerLoad = nil
        dockerReading = nil
        dockerError = nil
        dockerIcons.reset()
        overviewLoad?.cancel()
        overviewLoad = nil
        overviewReading = nil
        overviewError = nil
        sharesLoad?.cancel()
        sharesLoad = nil
        sharesReading = nil
        sharesError = nil
        pluginsLoad?.cancel()
        pluginsLoad = nil
        pluginsReading = nil
        pluginsError = nil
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
}
