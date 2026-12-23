import Observation

/// Register readers even on a cache hit. The one-shot observation invalidates the
/// value synchronously when any of its main-actor model inputs is about to change.
@MainActor @Observable
final class DerivedValue<Value> {
    @ObservationIgnored private var cached: Value?
    private var generation = 0

    var isValid: Bool { cached != nil }

    func invalidate() { cached = nil; generation &+= 1 }

    func read(_ compute: () -> Value) -> Value {
        _ = generation
        if let cached { return cached }
        let value = withObservationTracking(compute) { [weak self] in
            MainActor.assumeIsolated { self?.invalidate() }
        }
        cached = value
        return value
    }
}

/// All callers wait for the complete pass, including model publication.
@MainActor
final class RefreshCoalescer {
    private var running: Task<Void, Never>?

    func run(_ operation: @escaping @MainActor () async -> Void) async {
        if let running { return await running.value }
        let task = Task {
            await operation()
            running = nil
        }
        running = task
        await task.value
    }
}
