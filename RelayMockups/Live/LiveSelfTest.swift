import Foundation

/// Explicit launch arguments only, including Release. No automatic test writes during ordinary use.
@MainActor
enum LiveSelfTest {
    private static var started = false
    private static let key = "lifeproto.live-selftest.write"

    static func runAfterRefresh(_ store: AppStore) {
        guard !started, let mode = LaunchArgs.value("--live-selftest"), store.live != nil else { return }
        started = true
        Task { await run(mode, store: store) }
    }

    private static func run(_ mode: String, store: AppStore) async {
        guard let live = store.live, let writer = store.liveWriter else { return }
        do {
            if mode == "write" {
                guard let food = LiveCatalog.foods.first else { throw Failure("No live catalog food after refresh") }
                let applied = try ActionRegistry(store: store).perform(.log(LogPayload(heard: "TEST live write self-test", meal: .snack,
                    foods: [FoodItem(food, qty: 1 / food.grams)])))
                guard let write = applied.writes.first else { throw Failure("No write from ActionRegistry") }
                guard let id = try await saved(write.requestID, live: live) else { throw Failure("No saved entry") }
                writer.settle(); store.save()
                guard let settled = store.liveWrites.first(where: { $0.requestID == write.requestID }) else { throw Failure("No settled write") }
                UserDefaults.standard.set(try JSONEncoder.proto.encode(settled), forKey: key)
                UserDefaults.standard.set(id, forKey: key + ".entry")
                UserDefaults.standard.set(write.requestID, forKey: key + ".request")
                report("write OK entry=\(id) request=\(write.requestID)")
            } else if mode == "check" {
                guard let data = UserDefaults.standard.data(forKey: key) else { throw Failure("Run write before check") }
                let write = try JSONDecoder.proto.decode(LiveWrite.self, from: data)
                guard let id = write.serverID, store.food.entries.contains(where: { $0.serverID == id }) else {
                    throw Failure("Saved entry missing after relaunch refresh")
                }
                // Same durable reversal that the Applied wrapper calls; the old closure cannot survive relaunch.
                writer.revert([write])
                let deadline = ContinuousClock.now.advanced(by: .seconds(20))
                var undoID: String?
                while ContinuousClock.now < deadline {
                    undoID = store.liveWrites.first(where: { $0.requestID == write.requestID })?.undoCommands.last?.id
                    if undoID != nil { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard let undoID else { throw Failure(writer.issue ?? "Undo did not enqueue") }
                _ = try await saved(undoID, live: live)
                await store.refreshLive()
                // Check the raw refreshed record as well: an optimistic overlay must never fake success.
                guard let record = live.records("intakes").first(where: { $0["id"].string == id }), record["state"].string == "void",
                      !store.food.entries.contains(where: { $0.serverID == id }) else { throw Failure("Entry was not void after Undo") }
                report("check OK")
            } else { throw Failure("Expected --live-selftest write or check") }
        } catch { report("FAIL " + error.localizedDescription) }
    }

    private static func saved(_ request: String, live: LiveStore) async throws -> String? {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while ContinuousClock.now < deadline {
            switch live.requestState(for: request) {
            case .saved(let id): return id
            case .needsAnswer(_, let questions): throw Failure(questions.joined(separator: "; "))
            case .failed(let message, _): throw Failure(message)
            default: break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure("Timed out waiting for \(request): \(live.issue ?? "no receipt")")
    }
    private static func report(_ text: String) {
        let line = "LiveSelfTest " + text
        print(line); NSLog("%@", line)
    }
    private struct Failure: LocalizedError {
        var message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
