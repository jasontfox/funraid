import Foundation
import Observation

@Observable
@MainActor
final class FeatureLoad<Reading: Sendable> {
    private let read: @Sendable (ServerProfile) async throws -> Reading
    private var revision = UUID()
    private var task: Task<Void, Never>?

    private(set) var reading: Reading?
    private(set) var error: (any Error)?
    var isLoading: Bool { task != nil }

    init(read: @escaping @Sendable (ServerProfile) async throws -> Reading) {
        self.read = read
    }

    func refresh(for profile: ServerProfile?, superseding: Bool = false) async {
        if let task, !superseding {
            await task.value
            return
        }
        guard let profile, !Task.isCancelled else { return }
        if superseding {
            revision = UUID()
            task?.cancel()
        }
        let requestedRevision = revision
        let load = Task {
            defer {
                if revision == requestedRevision { task = nil }
            }
            do {
                let fresh = try await read(profile)
                guard revision == requestedRevision, !Task.isCancelled else { return }
                reading = fresh
                error = nil
            } catch {
                guard revision == requestedRevision, !Task.isCancelled else { return }
                if error is CancellationError, !superseding { return }
                self.error = error
            }
        }
        task = load
        await load.value
    }

    func reset() {
        revision = UUID()
        task?.cancel()
        task = nil
        reading = nil
        error = nil
    }
}
