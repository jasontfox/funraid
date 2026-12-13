import Foundation
import Observation

@Observable
@MainActor
final class FeatureLoad<Reading: Sendable> {
    private let read: @Sendable (ServerProfile) async throws -> Reading
    private var revision = UUID()
    private var task: Task<Reading?, Never>?

    private(set) var reading: Reading?
    private(set) var error: (any Error)?
    var isLoading: Bool { task != nil }

    init(read: @escaping @Sendable (ServerProfile) async throws -> Reading) {
        self.read = read
    }

    @discardableResult
    func refresh(for profile: ServerProfile?, superseding: Bool = false) async -> Reading? {
        if let task, !superseding {
            return await task.value
        }
        guard let profile, !Task.isCancelled else { return nil }
        if superseding {
            revision = UUID()
            task?.cancel()
        }
        let requestedRevision = revision
        let load = Task { () -> Reading? in
            defer {
                if revision == requestedRevision { task = nil }
            }
            do {
                let fresh = try await read(profile)
                guard revision == requestedRevision, !Task.isCancelled else { return nil }
                reading = fresh
                error = nil
                return fresh
            } catch {
                guard revision == requestedRevision, !Task.isCancelled else { return nil }
                if error is CancellationError, !superseding { return nil }
                self.error = error
                return nil
            }
        }
        task = load
        return await load.value
    }

    func reset() {
        revision = UUID()
        task?.cancel()
        task = nil
        reading = nil
        error = nil
    }
}
