import Foundation
import Testing
@testable import RelayMockups

@MainActor struct ChatRetentionTests {
    private func file(_ threads: [ChatThread], at url: URL) throws {
        try JSONEncoder.proto.encode(ChatEngine.File(threads: threads, currentID: threads.first?.id, planBacking: [:])).write(to: url)
    }
    private func thread(_ date: Date) -> ChatThread {
        ChatThread(title: "Conversation", created: date, updated: date, messages: [ChatMessage(role: .user, text: "Hello")])
    }

    @Test func deleteDayRemovesEveryThreadForOnlyThatDayAndPersists() async throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let today = Calendar.current.startOfDay(for: Date())
        let yesterday = today.addingTimeInterval(-86_400)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let kept = thread(today)
        try file([thread(yesterday), thread(yesterday.addingTimeInterval(300)), kept], at: url)
        let engine = ChatEngine(store: store, fileURL: url)
        engine.deleteDay(Clock.key(yesterday))
        #expect(engine.threads.map(\.id) == [kept.id])
        try await engine.flushPersistence()
        #expect(ChatEngine(store: store, fileURL: url).threads.map(\.id) == [kept.id])
    }

    @Test func retentionKeepsBoundaryAndTodayForBothLimits() async throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let now = Calendar.current.startOfDay(for: Date())
        for policy in [KeepChats.days90, .year] {
            let boundary = Calendar.current.date(byAdding: .day, value: -policy.days!, to: now)!
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            let today = thread(now), retained = thread(boundary)
            try file([thread(boundary.addingTimeInterval(-1)), retained, today], at: url)
            let engine = ChatEngine(store: store, fileURL: url)
            engine.prune(keeping: policy, now: now)
            #expect(engine.threads.map(\.id) == [retained.id, today.id])
            try await engine.flushPersistence()
            #expect(ChatEngine(store: store, fileURL: url).threads.map(\.id) == [retained.id, today.id])
        }
    }

    @Test func launchPrunesAndDefaultIsForever() async throws {
        let suite = "chat-retention-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsModel(defaults: defaults)
        #expect(settings.keepChats == .forever)
        let store = AppStore(usesLiveData: false, persists: false, settings: settings)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let old = thread(Date().addingTimeInterval(-400 * 86_400))
        try file([old], at: url)
        #expect(ChatEngine(store: store, fileURL: url).threads.count == 1)
        _ = try ActionRegistry(store: store).performLocal(.keepChats(.days90))
        #expect(SettingsModel(defaults: defaults).keepChats == .days90)
        let pruned = ChatEngine(store: store, fileURL: url)
        #expect(pruned.threads.isEmpty)
        try await pruned.flushPersistence()
    }
}
