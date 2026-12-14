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
    var onCommittedFailure: (@MainActor (any Error) -> Void)?
    var isLoading: Bool { task != nil }

    init(read: @escaping @Sendable (ServerProfile) async throws -> Reading) {
        self.read = read
    }

    @discardableResult
    func refresh(
        for profile: ServerProfile?, superseding: Bool = false,
        recordDiagnosticRead: Bool = true,
        onSuppressedFailure: (@MainActor (any Error) -> Void)? = nil
    ) async -> Reading? {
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
                if !isDiagnosticCancellation(error) {
                    let callback = recordDiagnosticRead ? onCommittedFailure : onSuppressedFailure
                    callback?(error)
                }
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

func isDiagnosticCancellation(_ error: any Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled
}
