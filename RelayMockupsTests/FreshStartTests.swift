import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct FreshStartTests {
    private final class FixtureBundle {}
    private func date(_ day: String = "2026-10-11", _ hour: Int = 12, _ minute: Int = 30) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Clock.date(fromKey: day)!)!
    }
    private var plan: PeptidePlan { .init(id: "reta", product: "Retatrutide", doseMg: 2, weekdays: [7], timing: "evening") }
    private func store(hour: Int = 12, minute: Int = 30, live: LiveStore? = nil) -> AppStore {
        let now = date("2026-10-11", hour, minute)
        let store = AppStore(usesLiveData: true, persists: false, liveStore: live, clock: Clock(realNow: { now }))
        store.clock.pretend = .now
        store.care.peptides = [plan]
        store.care.supplements = []; store.care.doses = []; store.food.entries = []; store.groceries = .init()
        store.body.weighIns = []; store.body.importedWeights = [:]; store.care.checkIns = []
        return store
    }
    private func live(receipts: [SaveReceipt] = []) throws -> LiveStore {
        let directory = FileManager.default.temporaryDirectory.appending(path: "fresh-start-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(QueueFile(receipts: receipts)).write(to: directory.appending(path: "queue.json"))
        let live = LiveStore(transport: FreshStartOfflineTransport(), vault: FreshStartEmptyVault(), connectivity: nil,
                             cacheDirectory: directory, legacyCacheFile: nil, observeLifecycle: false)
        let fixture = try #require(Bundle(for: FixtureBundle.self).url(forResource: "fresh-start-workspace", withExtension: "json"))
        live.cache.workspace = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: fixture))
        return live
    }
    private func lunchHabit(_ store: AppStore) {
        for offset in 1...4 {
            store.food.entries.append(.init(day: store.clock.key(-offset), meal: .lunch,
                                            time: store.clock.at(hour: 12, minute: 30, dayOffset: -offset), items: [FoodItem(FoodLibrary.food("egg")!, qty: 2)]))
        }
    }
    private func items(_ store: AppStore) -> [OpenItem] { OpenItems.compute(store: store, now: store.now) }

    @Test func nothingOpenAndSetupOnlyInFreshStart() {
        let s = store()
        #expect(items(s).isEmpty)
        s.care.peptides = []
        let setup = items(s)
        #expect(setup.count == 1 && setup[0].kind == .peptideSetup && setup[0].backlog)
        #expect(setup[0].actions.first?.effect == .open(.peptideSetup))
    }

    @Test func pendingWorkspaceQuestionsBacklogOrderAndLeftExclusion() throws {
        let live = try live(), s = store(live: live)
        let open = items(s)
        #expect(open.map(\.id) == ["fs-food-old", "fs-food-today", "fs-workout"])
        #expect(open.map(\.backlog) == [true, false, true])
        #expect(open[0].title == "Oreo Minis")
        #expect(open[0].detail == "What does the nutrition label say?")
        #expect(open[1].detail == "How big is a serving?")
        #expect(open[2].title == "Upper A · 2026-10-08")
        #expect(open[0].actions.map(\.label) == ["Snap label", "Not needed"])
        #expect(open[2].actions.map(\.label) == ["Remove", "Keep it"])
        s.openItemPrefs.left.insert("fs-food-old")
        #expect(!items(s).contains { $0.id == "fs-food-old" })
        #expect(items(s) == items(s))
    }

    @Test func receiptsFillMissingRecordsButDoNotResurrectConfirmedRecords() throws {
        let receipts = [
            SaveReceipt(requestID: "missing", resource: "intakes", state: .needsAnswer(recordID: "fs-intake", questions: ["How much did you eat?"]), payload: .object(["name": .string("Lunch"), "date": .string("2026-10-10")]), settledAt: date()),
            SaveReceipt(requestID: "covered", resource: "foods", state: .needsAnswer(recordID: "fs-food-old", questions: ["Old question?"]), payload: .null),
            SaveReceipt(requestID: "confirmed", resource: "foods", state: .needsAnswer(recordID: "fs-food-saved", questions: ["Stale question?"]), payload: .null)
        ]
        let s = store(live: try live(receipts: receipts))
        #expect(items(s).filter { $0.id == "fs-food-old" }.count == 1)
        #expect(!items(s).contains { $0.id == "fs-food-saved" })
        let intake = try #require(items(s).first { $0.id == "fs-intake" })
        #expect(intake.detail == "How much did you eat?" && intake.backlog)
        #expect(throws: ActionRegistry.Failure.self) { try s.chat.registry.perform(.resolveHalfSaved(ids: [intake.id], void: true)) }
    }

    @Test func everyPendingResourceBecomesAnOpenItemAndPreferencesSurviveRelaunch() throws {
        let live = try live(), s = store(live: live)
        var records = live.cache.workspace["records"].object
        for kind in ["intakes", "supplements", "peptides", "weigh-ins"] {
            records[kind] = .array([.object(["id": .string("pending-" + kind), "state": .string("pending"),
                                            "revision": .number(2), "name": .string(kind), "date": .string(s.todayKey)])])
        }
        live.cache.workspace = .object(["records": .object(records)])
        for kind in ["intakes", "supplements", "peptides", "weigh-ins"] {
            #expect(items(s).contains { $0.id == "pending-" + kind && $0.kind == .halfSaved && !$0.backlog })
        }
        let defaults = UserDefaults(suiteName: "fresh-start-prefs-" + UUID().uuidString)!
        let preferences = OpenItemPrefs(defaults: defaults)
        preferences.left = ["kept"]
        preferences.markShown(.midday, day: "2026-10-11")
        let restored = OpenItemPrefs(defaults: defaults)
        #expect(restored.left == ["kept"] && restored.shown == ["2026-10-11.midday"])
        restored.markShown(.evening, day: "2026-10-12")
        #expect(restored.shown == ["2026-10-12.evening"])
        #expect(OpenItems.firstQuestion(.array([.string("What amount (e.g. 100 g)? More internal detail.")])) == "What amount (e.g. 100 g)?")
    }

    @Test func groceriesHaveSafeRecentAndOlderAnswers() throws {
        let s = store()
        s.groceries.pantry = [
            .init(id: "recent", name: "Eggs", remaining: 6, unit: "each", purchased: .string("2026-10-05"), toCheck: true),
            .init(id: "older", name: "Pasta", remaining: 1, unit: "bag", purchased: .string("2026-10-01"), toCheck: true),
            .init(id: "unknown", name: "Milk", purchased: .string("2026-09-30"), toCheck: true)]
        let item = try #require(items(s).first)
        #expect(item.kind == .groceries && item.title == "3 groceries to check")
        let actions = OpenItems.groceryActions(store: s, now: s.now)
        #expect(actions.map(\.effect) == [.perform(.checkPantry(["recent"], stillHave: true)), .perform(.checkPantry(["older"], stillHave: false))])
    }

    @Test func missedLunchUsesHabitWindowAndSkippedMark() throws {
        let s = store(hour: 15), key = "lb.skippedMeals"
        let old = UserDefaults.standard.object(forKey: key)
        defer { if let old { UserDefaults.standard.set(old, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        UserDefaults.standard.set("", forKey: key)
        lunchHabit(s)
        #expect(!OpenItems.compute(store: s, now: date("2026-10-11", 13, 59)).contains { $0.kind == .meal(.lunch) })
        #expect(items(s).contains { $0.kind == .meal(.lunch) })
        let applied = try s.chat.registry.perform(.skipMeal(.lunch, s.todayKey))
        #expect(!items(s).contains { $0.kind == .meal(.lunch) })
        applied.undo()
        #expect(items(s).contains { $0.kind == .meal(.lunch) })
        s.food.entries.removeLast()
        #expect(!items(s).contains { $0.kind == .meal(.lunch) })
    }

    @Test func supplementsRespectTimingAndGroupIntoOneUndo() throws {
        let s = store(hour: 15)
        s.care.supplements = [.init(id: "creatine", name: "Creatine", dose: "5 g", timing: "Morning", aliases: []),
                              .init(id: "d3", name: "D3", dose: "1 tablet", timing: "Midday", aliases: []),
                              .init(id: "evening", name: "Evening", dose: "1 tablet", timing: "With dinner", aliases: [])]
        // No meal history: Morning = 8:00, so it's "not ticked" from 10:00; Midday = 12:45 → 14:45; dinner = 19:30 → 21:30.
        #expect(!OpenItems.compute(store: s, now: date("2026-10-11", 9, 59)).contains { $0.kind == .supplements })
        #expect(OpenItems.compute(store: s, now: date("2026-10-11", 10, 0)).first { $0.kind == .supplements }?.title == "Supplements not ticked: Creatine")
        let item = try #require(items(s).first { $0.kind == .supplements })
        #expect(item.title == "Supplements not ticked: Creatine, D3")
        let applied = try s.chat.registry.perform(.resolveOpenItems([.init(id: item.id, effect: item.actions[0].effect)]))
        #expect(s.care.doses.count == 2 && s.activity.entries.count == 1)
        applied.undo()
        #expect(s.care.doses.isEmpty)
        #expect(SupplementClock.slot("With dinner") == .evening && SupplementClock.slot("unknown") == .anytime)
    }

    @Test func peptideWeighInHabitAndEveningCheckIn() throws {
        let s = store(hour: 20)
        #expect(!OpenItems.compute(store: s, now: date("2026-10-11", 17)).contains { $0.kind == .peptideDue })
        #expect(items(s).contains { $0.kind == .peptideDue && $0.title == "Retatrutide due tonight" })
        for offset in 1...4 { s.body.weighIns.append(.init(day: s.clock.key(-offset), time: s.clock.at(hour: 9, minute: 0, dayOffset: -offset), weight: 180)) }
        #expect(items(s).contains { $0.kind == .weighIn })
        #expect(!OpenItems.compute(store: s, now: date("2026-10-11", 9)).contains { $0.kind == .weighIn })
        #expect(items(s).contains { $0.kind == .eveningCheckIn })
        _ = try s.chat.registry.perform(.weighIn(180.4))
        #expect(!items(s).contains { $0.kind == .weighIn })
        s.care.checkIns = [.init(day: s.todayKey, time: s.now, scores: [])]
        #expect(!items(s).contains { $0.kind == .eveningCheckIn })
        #expect(items(s).map(\.priority) == items(s).map(\.priority).sorted())
    }

    @Test func halfSavedVoidCommandsLeaveAndUndo() throws {
        let live = try live(), s = store(live: live)
        let kept = try s.chat.registry.perform(.resolveHalfSaved(ids: ["fs-workout"], void: false))
        #expect(kept.writes.isEmpty && s.openItemPrefs.left.contains("fs-workout"))
        kept.undo()
        #expect(!s.openItemPrefs.left.contains("fs-workout"))
        let applied = try s.chat.registry.perform(.resolveHalfSaved(ids: ["fs-food-old"], void: true))
        let write = try #require(applied.writes.first), command = try #require(write.commands.first)
        #expect(command.resource == "foods" && command.correction?["id"] == .string("fs-food-old"))
        #expect(command.correction?["expected_revision"] == .number(3))
        #expect(command.payload["void"] == .bool(true) && command.payload["reason"] == .string("Cleared in Fresh start"))
        #expect(write.cancelOnlyUndo == true && !items(s).contains { $0.id == "fs-food-old" })
        live.cache.outbox.append(PendingCommand(command: command))
        applied.undo()
        #expect(!live.cache.outbox.contains { $0.id == write.requestID })
        #expect(items(s).contains { $0.id == "fs-food-old" })
        #expect(s.liveWrites.first { $0.requestID == write.requestID }?.reverted == true)
        let second = try s.chat.registry.perform(.resolveHalfSaved(ids: ["fs-food-today"], void: true))
        var sending = PendingCommand(command: try #require(second.writes.first?.commands.first))
        sending.state = .sending; sending.attempts = 1; live.cache.outbox.append(sending)
        #expect(!second.canUndo())
        second.undo()
        #expect(s.openItemPrefs.left.contains("fs-food-today"))
    }

    @Test func voidHidesMappedRowsAndUndoKeepsUnrelatedLogs() throws {
        let live = try live(), s = store(live: live)
        let workout = Workout(name: "Upper A", start: s.clock.at(hour: 9, minute: 0), exercises: [])
        var draft = workout; draft.serverID = "fs-workout"; draft.revision = 4
        s.training.history = [draft]
        s.liveExtras.foods = live.records("foods")
        let original = s.liveExtras.foods
        let applied = try s.chat.registry.perform(.resolveHalfSaved(ids: ["fs-food-old", "fs-workout"], void: true))
        #expect(s.training.history.isEmpty && !s.liveExtras.foods!.contains { $0["id"].string == "fs-food-old" })
        var unrelated = workout; unrelated.id = UUID(); unrelated.name = "Legs"
        s.training.history.append(unrelated)
        applied.undo()
        #expect(s.training.history.map(\.id) == [draft.id, unrelated.id])
        #expect(s.liveExtras.foods == original)
    }

    @Test func replacementLabelMustBeConfirmedBeforeClearingDraft() throws {
        let receipt = SaveReceipt(requestID: "new-label", resource: "foods", state: .saved(recordID: "new-food"), payload: .object([:]))
        let s = store(live: try live(receipts: [receipt]))
        s.pendingLabelResolutions = ["new-label": "fs-food-old", "still-saving": "fs-food-today"]
        s.resolveSavedLabels()
        #expect(s.openItemPrefs.left.contains("fs-food-old"))
        #expect(!s.openItemPrefs.left.contains("fs-food-today"))
        #expect(s.pendingLabelResolutions == ["still-saving": "fs-food-today"])
        let snapshot = try JSONDecoder.proto.decode(AppStore.Snapshot.self, from: JSONEncoder.proto.encode(s.snapshot))
        #expect(snapshot.pendingLabelResolutions == s.pendingLabelResolutions)
    }

    @Test func checkInStreamOnlyTodayAfterSlotAndRemembersCaughtUp() throws {
        let s = store(hour: 12, minute: 29)
        s.groceries.pantry = [.init(id: "egg", name: "Eggs", remaining: 1, unit: "each", toCheck: true)]
        func slots(_ store: AppStore, day: String? = nil, live: Bool = true) -> [String] {
            store.ltItems(day: day ?? store.todayKey, live: live).compactMap { if case .checkIn = $0.kind { return $0.id }; return nil }
        }
        #expect(slots(s).isEmpty)
        let after = store()
        after.groceries = s.groceries
        #expect(slots(after) == ["ci-midday"])
        after.openItemPrefs.markShown(.midday, day: after.todayKey)
        _ = try after.chat.registry.perform(.checkPantry(["egg"], stillHave: true))
        #expect(items(after).filter { !$0.backlog }.isEmpty)
        #expect(slots(after) == ["ci-midday"])
        #expect(slots(after, day: "2026-10-10").isEmpty && slots(after, live: false).isEmpty)
    }

    @Test func checkInNotificationsRespectOpenItemsActivityToggleAndFutureSlots() {
        // The scheduler uses Toronto's calendar even when the device travels.
        let now = PeptideSchedule.calendar.date(bySettingHour: 10, minute: 0, second: 0, of: PeptideSchedule.date("2026-10-11")!)!
        let snapshot = CheckInReminderSnapshot(enabled: true, titles: ["Lunch?", "No weigh-in yet", "3 groceries to check"])
        let reminders = CheckInReminders.plan(snapshot, now: now)
        #expect(reminders.count == 4 && reminders[0].id == "ci.2026-10-11.midday")
        #expect(reminders[0].fireDate == CheckInSlot.midday.time(on: now))
        #expect(reminders[0].body == "Lunch? · No weigh-in yet and 1 more")
        var changed = snapshot; changed.enabled = false
        #expect(CheckInReminders.plan(changed, now: now).isEmpty)
        changed = snapshot; changed.titles = []
        #expect(CheckInReminders.plan(changed, now: now).isEmpty)
        changed = snapshot; changed.lastActive = now.addingTimeInterval(3600)
        #expect(!CheckInReminders.plan(changed, now: now.addingTimeInterval(5400)).contains { $0.id == "ci.2026-10-11.midday" })
        changed.lastActive = now.addingTimeInterval(1799)
        #expect(CheckInReminders.plan(changed, now: now.addingTimeInterval(5400)).contains { $0.id == "ci.2026-10-11.midday" })
        #expect(!CheckInReminders.plan(snapshot, now: CheckInSlot.midday.time(on: now)).contains { $0.id == "ci.2026-10-11.midday" })
    }

    @Test func toolsReturnJSONApprovalPayloadAndRejectUnknownOrScreenAnswers() throws {
        let s = store(live: try live()), runner = ToolRunner(store: s)
        let read = runner.run(name: "get_open_items", arguments: "{}")
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(read.output.utf8))
        #expect(read.ok && json["items"].array.count == 3 && json["backlog_count"] == .number(2))
        let outcome = runner.run(name: "propose_resolve_items", arguments: #"{"ids":["fs-food-old"],"answer":"clear"}"#)
        let proposal = try #require(outcome.blocks.first?.proposal)
        #expect(outcome.ok && proposal.status == .pending && proposal.rows.first?.new == "Not needed")
        #expect(proposal.payload == .resolveOpenItems([.init(id: "fs-food-old", effect: .resolveHalfSaved(ids: ["fs-food-old"], how: .void))]))
        #expect(s.openItemPrefs.left.isEmpty)
        let unknown = runner.run(name: "propose_resolve_items", arguments: #"{"ids":["missing"],"answer":"clear"}"#)
        #expect(!unknown.ok && unknown.output.contains("Current ids:") && unknown.output.contains("fs-workout"))
        let screen = runner.run(name: "propose_resolve_items", arguments: #"{"ids":["fs-food-old"],"answer":"primary"}"#)
        #expect(!screen.ok && screen.output.contains("open_screen"))
        s.openItemPrefs.left.insert("fs-food-old")
        #expect(throws: ActionRegistry.Failure.self) { try s.chat.registry.perform(proposal.payload) }
        #expect(try JSONDecoder.proto.decode(AppAction.self, from: JSONEncoder.proto.encode(proposal.payload)) == proposal.payload)
    }

    @Test func clearRestIsOneActivityAndUndoRestoresAllSafeBacklog() throws {
        let s = store(live: try live())
        s.groceries.pantry = [.init(id: "recent", name: "Eggs", remaining: 6, unit: "each", purchased: .string("2026-10-09"), toCheck: true),
                             .init(id: "old", name: "Pasta", remaining: 1, unit: "bag", purchased: .string("2026-09-30"), toCheck: true)]
        let before = s.groceries.pantry
        let applied = try s.chat.registry.perform(.resolveOpenItems(OpenItems.clearRest(store: s, now: s.now)))
        #expect(s.activity.entries.count == 1)
        #expect(!items(s).contains { $0.kind == .halfSaved || $0.kind == .groceries })
        #expect(applied.canUndo())
        applied.undo()
        #expect(s.groceries.pantry == before && s.openItemPrefs.left.isEmpty)
        #expect(items(s).filter { $0.kind == .halfSaved }.count == 3)
    }

    @Test func clearRestHandlesSeveralDeliveriesAndRejectsARepeatedTap() throws {
        let s = store()
        s.groceries.pantry = (0..<65).map { .init(id: "lot-\($0)", name: "Groceries \($0)", remaining: 1, unit: "each", purchased: .string("2026-10-09"), toCheck: true) }
        let choices = OpenItems.clearRest(store: s, now: s.now)
        let applied = try s.chat.registry.perform(.resolveOpenItems(choices))
        #expect(s.groceries.pantry.allSatisfy { !$0.toCheck } && s.activity.entries.count == 1)
        #expect(throws: ActionRegistry.Failure.self) { try s.chat.registry.perform(.resolveOpenItems(choices)) }
        applied.undo()
        #expect(s.groceries.pantry.allSatisfy { $0.toCheck })
    }

    @Test func hiddenMessagesDecodeOldChatsStayInHistoryAndNeverEnterStream() async throws {
        let s = store(), transport = FreshStartChatTransport()
        s.chat.newThread(); s.chat.demoTransport = transport; s.chat.mode = .freshStart
        s.chat.startHidden("Start my fresh start.")
        for _ in 0..<200 where s.chat.busy { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!s.chat.busy)
        let hidden = try #require(s.chat.current?.messages.first)
        #expect(hidden.hidden && hidden.role == .user)
        #expect(!s.ltItems(day: s.todayKey, live: true).contains { $0.id == "m-\(hidden.id)" })
        #expect(!s.chat.ltMessages(on: s.todayKey).contains { $0.hidden })
        let history = ChatEngine.historyInput([hidden])
        #expect(history.first?["role"] as? String == "user")
        #expect(ToolRunner.json(history).contains("Start my fresh start."))
        #expect(transport.bodies.first?["instructions"] as? String == ChatEngine.instructions(store: s, context: nil, mode: .freshStart))
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder.proto.encode(hidden)) as? [String: Any])
        old["hidden"] = nil
        let decoded = try JSONDecoder.proto.decode(ChatMessage.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(!decoded.hidden)
        s.chat.newThread()
        #expect(s.chat.mode == .normal)
    }

    @Test func doneHidesRecipeAndUndoRestoresEligibility() throws {
        let before = FreshStartPrefs.done
        defer { FreshStartPrefs.done = before }
        FreshStartPrefs.done = false
        let s = store(), recipe = LNRecipeStore(defaults: nil)
        recipe.roll(to: s.todayKey)
        recipe.freshStart(show: !FreshStartPrefs.done, time: s.now)
        #expect(recipe.current.blocks.first?.name == "fresh-start")
        let applied = try s.chat.registry.perform(.freshStartDone(true))
        recipe.freshStart(show: !FreshStartPrefs.done, time: s.now)
        #expect(!recipe.current.blocks.contains { $0.name == "fresh-start" })
        applied.undo()
        #expect(!FreshStartPrefs.done)
        recipe.freshStart(show: true, time: s.now)
        recipe.hide("fresh-start", label: "Fresh start", time: s.now)
        recipe.freshStart(show: true, time: s.now)
        #expect(!recipe.current.blocks.contains { $0.name == "fresh-start" })
        #expect(recipe.hiddenLabels.contains("Fresh start"))
    }
}

private nonisolated struct FreshStartEmptyVault: SessionStoring {
    func load() -> Data? { nil }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct FreshStartOfflineTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}
@MainActor private final class FreshStartChatTransport: ChatTransport {
    let label = "Fresh start fixture"
    let model: String? = "fixture"
    var bodies: [[String: Any]] = []
    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        bodies.append(try JSONSerialization.jsonObject(with: body) as? [String: Any] ?? [:])
        let text = "Let's clear the slate. Shall we look at the unfinished items?"
        onDelta(text)
        var turn = ResponseTurn(); turn.consume(.textDelta(text)); turn.consume(.completed(responseId: "fixture"))
        return turn
    }
}
