import Foundation
import os

/// Submit immutable snapshots in main-actor mutation order. A newer snapshot
/// can replace one waiting to encode, but cannot overtake a write in progress.
nonisolated final class SnapshotWriter: Sendable {
    private static let queue = DispatchQueue(label: "eden.snapshots", qos: .utility)
    private typealias Write = @Sendable () throws -> Void
    private let pending = OSAllocatedUnfairLock<Write?>(initialState: nil)
    private let outcome = OSAllocatedUnfairLock<Result<Void, Error>>(initialState: .success(()))

    @MainActor func schedule(_ write: @escaping @Sendable () throws -> Void) {
        let needsWorker = pending.withLock { pending in
            let empty = pending == nil
            pending = write
            return empty
        }
        guard needsWorker else { return }
        Self.queue.async { [self] in
            let write = pending.withLock { work in
                defer { work = nil }
                return work
            }
            guard let write else { return }
            let result = Result { try write() }
            outcome.withLock { $0 = result }
        }
    }

    func flush() async throws {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async { [self] in continuation.resume(with: outcome.withLock { $0 }) }
        }
    }
}
