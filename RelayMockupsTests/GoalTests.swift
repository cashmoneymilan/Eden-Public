import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct GoalTests {
    private let monday = "2026-10-12"
    private func date(_ day: String) -> Date { LiveMapper.date(day)! }
    private func store(live: Bool = false, hour: Int = 21) -> AppStore {
        let now = date(monday).addingTimeInterval(Double(hour) * 3600)
        let s = AppStore(usesLiveData: live, persists: false, clock: Clock(realNow: { now }))
        s.clock.pretend = .now; s.care.goals = []; s.care.goalValues = []; s.care.commandments = []; s.care.planItemIDs = []
        s.care.done = [:]; s.food.entries = []; s.training.history = []; s.body.setDays([]); s.body.weighIns = []
        return s
    }
    private func goal(_ metric: GoalTarget.Metric = .manual, period: GoalTarget.Period = .day, value: Double = 3) -> Goal {
        Goal(id: "water", title: "Water", kind: .number, target: .init(value: value, unit: "L", period: period, metric: metric), startsOn: "2026-08-01")
    }
    private func install(_ goal: Goal, _ s: AppStore) {
        s.care.goals = [goal]; s.care.commandments = [goal.title]; s.care.planItemIDs = [goal.id]
    }
    private func body(_ day: String, steps: Int = 1000, sleep: Double = 8, weight: Double? = nil) -> BodyDay {
        .init(day: day, date: date(day), weight: weight, sleepHours: sleep, bedtime: date(day), wake: date(day),
              deep: 1, rem: 2, light: 5, awake: 0, hrv: 50, rhr: 60, recovery: 70, strain: 5, steps: steps)
    }
    @Test func mappingKeepsPlanOrderAndSumsValueChecks() throws {
        let json = #"""
        {"planItems":[
          {"id":"read","kind":"habit","title":"Read","state":"confirmed","starts_on":"2026-10-01","schedule":{"days":[1,3,5]}},
          {"id":"water","kind":"target","title":"Water","state":"confirmed","starts_on":"2026-10-01","target":{"value":3,"unit":"L","direction":"at_least","period":"day","metric":"manual"}},
          {"id":"weight","kind":"target","title":"175 lb","state":"confirmed","starts_on":"2026-10-01","ends_on":"2026-12-01","target":{"value":175,"unit":"lb","direction":"at_most","period":"by_date","start_value":190,"metric":"weight_lb"}}
        ],"habitChecks":[
          {"id":"r","plan_item_id":"read","date":"2026-10-12","status":"done","state":"confirmed"},
          {"id":"a","plan_item_id":"water","date":"2026-10-12","status":"done","state":"confirmed","value":1},
          {"id":"b","plan_item_id":"water","date":"2026-10-12","status":"done","state":"confirmed","value":0.5},
          {"id":"c","plan_item_id":"water","date":"2026-10-12","status":"done","state":"void","value":9}
        ]}
        """#
        let care = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)), s = store()
        LiveMapper.applyCare(care, context: .object([:]), to: s.care)
        #expect(s.care.commandments == ["Read", "Water", "175 lb"])
        #expect(s.care.planItemIDs == ["read", "water", "weight"])
        #expect(s.care.goals.map(\.kind) == [.doIt, .number, .byDate])
        #expect(s.care.goals[0].schedule == [1, 3, 5])
        #expect(s.care.isDone(0, on: monday))
        #expect(GoalProgress.today(s.care.goals[1], s).current == 1.5)
        #expect(!s.lbPlanStatus(1).met) // A partial value must not tick a number goal.
        #expect(s.care.goalValues.count == 2)
        let saved = try JSONDecoder().decode(CareModel.Data.self, from: JSONEncoder().encode(s.care.data))
        let restored = CareModel(); restored.load(saved)
        #expect(restored.goals == s.care.goals && restored.goalValues == s.care.goalValues)
    }

    @Test func everyNumberMetricUsesDayAndMondayWeek() throws {
        let s = store()
        s.body.setDays([body("2026-10-11", steps: 9999), body(monday), body("2026-10-13", steps: 2000, sleep: 7)])
        s.body.weighIns = [WeighIn(day: monday, time: date(monday), weight: 180), WeighIn(day: "2026-10-13", time: date("2026-10-13"), weight: 179)]
        for day in [monday, "2026-10-13"] {
            s.food.entries.append(FoodEntry(day: day, meal: .lunch, time: date(day), items: [.init(name: "Lunch", amount: "1", kcal: 500, protein: 40, carbs: 30, fat: 10, source: .library)]))
            s.training.history.append(.init(name: "Upper A", start: date(day), end: date(day).addingTimeInterval(3600), exercises: []))
            s.care.goalValues.append(.init(goalID: "water", day: day, time: date(day), value: 2))
        }
        s.care.goalValues.append(.init(goalID: "water", day: monday, time: date(monday).addingTimeInterval(60), value: 0.5))
        let expectations: [(GoalTarget.Metric, Double, Double)] = [(.manual, 2.5, 4.5), (.steps, 1000, 3000), (.protein_g, 40, 80), (.kcal, 500, 1000), (.sleep_h, 8, 15), (.workouts, 1, 2), (.weigh_ins, 1, 2)]
        for (metric, daily, weekly) in expectations {
            var g = goal(metric, value: daily)
            let day = GoalProgress.amount(g, s, on: monday)
            #expect(day.current == daily && day.met)
            g.target?.period = .week; g.target?.value = weekly
            let week = GoalProgress.amount(g, s, on: "2026-10-13")
            #expect(week.current == weekly && week.met)
            g.target?.direction = .at_most
            #expect(GoalProgress.amount(g, s, on: "2026-10-13").met)
            g.target?.value = weekly - 0.1
            #expect(!GoalProgress.amount(g, s, on: "2026-10-13").met)
            g.target?.direction = .at_least; g.target?.value = weekly + 0.1
            #expect(!GoalProgress.amount(g, s, on: "2026-10-13").met)
        }
        var missing = goal(.sleep_h); missing.target?.direction = .at_most
        #expect(GoalProgress.amount(missing, s, on: "2026-10-10").current == nil)
        #expect(!GoalProgress.amount(missing, s, on: "2026-10-10").met)
    }

    @Test func byDatePaceWeightAndEpley() {
        let s = store()
        let g = Goal(id: "weight", title: "Weight", kind: .byDate, target: .init(value: 180, unit: "lb", direction: .at_most, period: .by_date, startValue: 200, metric: .weight_lb), startsOn: "2026-10-02", endsOn: "2026-10-22")
        s.body.weighIns = [.init(day: monday, time: date(monday), weight: 190)]
        let on = GoalProgress.byDate(g, s, monday)
        #expect(on.start == 200 && on.current == 190 && on.target == 180 && on.fraction == 0.5 && on.daysLeft == 10 && on.status == .on)
        s.body.weighIns[0].weight = 188
        #expect(GoalProgress.byDate(g, s, monday).status == .ahead)
        s.body.weighIns[0].weight = 194
        #expect(GoalProgress.byDate(g, s, monday).status == .behind)
        #expect(GoalProgress.byDate(g, s, "2026-10-25").daysLeft == 0)
        var lift = g; lift.target = .init(value: 240, unit: "lb", period: .by_date, startValue: 200, metric: .exercise_1rm, exercise: "Bench press")
        s.training.history = [.init(name: "Upper A", start: date(monday), end: date(monday), exercises: [.init(name: "Bench press", sets: [.init(weight: 180, reps: 10, done: true), .init(weight: 300, reps: 10, done: false), .init(weight: 400, reps: 10, done: true, warmup: true)])])]
        #expect(GoalProgress.byDate(lift, s, monday).current == 240)
        var manual = lift; manual.id = "manual"; manual.target?.metric = .manual
        s.care.goalValues = [.init(goalID: "manual", day: monday, time: date(monday), value: 210), .init(goalID: "manual", day: monday, time: date(monday).addingTimeInterval(10), value: 220)]
        #expect(GoalProgress.byDate(manual, s, monday).current == 220)
    }

    @Test func actionsPayloadsUndoAndNonnegativeCorrections() throws {
        let s = store(live: true), registry = ActionRegistry(store: s)
        let add = try registry.perform(.goal(.init(action: .add, goal: goal())))
        let saved = try #require(s.care.goals.first)
        #expect(saved.id.hasPrefix("pending:"))
        let write = try #require(add.writes.first)
        if case .record(let resource, let payload) = write.content {
            #expect(resource == "plan-items" && payload["kind"].string == "target")
            #expect(payload["target"]["value"].number == 3 && payload["target"]["period"].string == "day")
        } else { Issue.record("Expected a plan-items payload") }
        let log = try registry.perform(.logGoalValue(saved.id, 1.5))
        let valueWrite = try #require(log.writes.first)
        if case .record(let resource, let payload) = valueWrite.content {
            #expect(resource == "checkins" && payload["value"].number == 1.5 && payload["plan_item_id"].string == saved.id)
        }
        let minus = try registry.perform(.logGoalValue(saved.id, -0.25))
        #expect(GoalProgress.today(saved, s).current == 1.25)
        if case .record(_, let payload) = minus.writes[0].content { #expect(payload["value"].number == 1.25) }
        minus.undo(); #expect(GoalProgress.today(saved, s).current == 1.5)
        log.undo(); #expect(s.care.goalValues.isEmpty)
        var edited = saved; edited.target?.value = 4
        let edit = try registry.perform(.goal(.init(action: .edit, goal: edited, previous: saved)))
        #expect(s.care.goals[0].target?.value == 4)
        edit.undo(); #expect(s.care.goals[0].target?.value == 3)
        let remove = try registry.perform(.goal(.init(action: .remove, goal: saved, previous: saved)))
        #expect(s.care.goals.isEmpty && remove.writes[0].removal)
        remove.undo(); #expect(s.care.commandments == [saved.title])
        add.undo(); #expect(s.care.goals.isEmpty && s.care.commandments.isEmpty)
        #expect(AppAction.goal(.init(action: .add, goal: goal())).grAlwaysAsks)
        #expect(AppAction.goal(.init(action: .remove, goal: goal())).grAreas == [.plan])
    }

    @Test func toolProposalsValidateAndNeverApplyThemselves() throws {
        let s = store(), runner = ToolRunner(store: s)
        let args: [String: Any] = ["action": "add", "kind": "number", "title": "Water", "value": 3.0, "unit": "L"]
        let outcome = try runner.proposeGoal(args)
        let p = try #require(outcome.blocks.first?.proposal)
        #expect(p.status == .pending && s.care.goals.isEmpty)
        _ = try s.chat.registry.perform(p.payload)
        let update = try runner.proposeGoalValue(["goal": "Water", "value": 1.0])
        #expect(update.blocks.first?.proposal?.status == .pending && s.care.goalValues.isEmpty)
        #expect(throws: (any Error).self) { try runner.proposeGoal(["action": "add", "kind": "by_date", "title": "Weight", "value": 175.0, "unit": "lb", "start_value": 190.0]) }
        #expect(throws: (any Error).self) { try runner.proposeGoal(["action": "add", "kind": "by_date", "title": "Bench", "value": 225.0, "unit": "lb", "start_value": 200.0, "deadline": "2026-12-01", "metric": "exercise_1rm"]) }
        #expect(throws: (any Error).self) { try runner.proposeGoal(["action": "remove", "goal": "unknown"]) }
        #expect(throws: (any Error).self) { try runner.proposeGoalValue(["goal": "Water", "value": -1.0]) }
        #expect(runner.care()["goals"] != nil)
        #expect(EngineTools.allNames.contains("propose_goal") && AppCapabilities.all.contains(.goals))
    }

    @Test func suggestionsUseSixFullWeeksFourMissesAndMondayOnly() throws {
        let s = store(), g = goal(); install(g, s)
        for offset in 1...42 {
            let day = GoalProgress.adding(-offset, to: monday)
            s.care.goalValues.append(.init(goalID: g.id, day: day, time: date(day), value: 3))
        }
        let raise = try #require(GoalSuggestions.suggest(s, monday))
        #expect(raise.change.goal.target?.value == 3.75)
        #expect(GoalSuggestions.suggest(s, "2026-10-13") == nil)
        for i in s.care.goalValues.indices { s.care.goalValues[i].value = 1 }
        #expect(GoalSuggestions.suggest(s, monday)?.change.goal.target?.value == 2.25)
        s.goalSuggestionPrefs.dismissed[g.id] = date(monday)
        #expect(GoalSuggestions.suggest(s, monday) == nil)
        #expect(s.goalSuggestionPrefs.hidden(g.id, on: date("2026-11-08")))
        #expect(!s.goalSuggestionPrefs.hidden(g.id, on: date("2026-11-09")))
        s.goalSuggestionPrefs.dismissed = [:]; s.care.goalValues = []
        #expect(GoalSuggestions.suggest(s, monday) == nil)
        var weekly = g; weekly.target?.period = .week; weekly.target?.value = 21
        install(weekly, s)
        for week in 1...6 {
            let day = GoalProgress.adding(-7 * week, to: monday)
            s.care.goalValues.append(.init(goalID: g.id, day: day, time: date(day), value: 21))
        }
        #expect(GoalSuggestions.suggest(s, monday)?.change.goal.target?.value == 26)
    }

    @Test func behindPaceSuggestsAProjectedDate() throws {
        let s = store()
        let g = Goal(id: "w", title: "Weight", kind: .byDate, target: .init(value: 180, unit: "lb", period: .by_date, startValue: 200, metric: .weight_lb), startsOn: "2026-09-22", endsOn: "2026-11-01")
        install(g, s); s.body.weighIns = [.init(day: monday, time: date(monday), weight: 196)]
        let suggestion = try #require(GoalSuggestions.suggest(s, monday))
        #expect(suggestion.change.goal.endsOn == GoalProgress.adding(100, to: "2026-09-22"))
    }

    @Test func recreatedGoalKeepsOrderAndHistoricalChecksAfterReadback() throws {
        let s = store(live: true), g = goal()
        let read = Goal(id: "read", title: "Read", kind: .doIt, startsOn: monday)
        s.care.goals = [g, read]; s.care.commandments = [g.title, read.title]; s.care.planItemIDs = [g.id, read.id]
        let removal = LiveWrite(target: "goal:" + g.id, content: .record(resource: "plan-items", payload: g.payload), serverID: g.id, previous: .record(resource: "plan-items", payload: g.payload), removal: true)
        let inverse = LiveWrite(requestID: "replacement", target: removal.target, content: .record(resource: "plan-items", payload: g.payload))
        #expect(s.care.recreateGoal(removal, as: inverse))
        s.care.restoreGoalWrite(inverse); s.care.stampGoal(inverse, serverID: "new-water", revision: 1)
        var replacement = g.payload.object
        replacement["id"] = .string("new-water"); replacement["state"] = .string("confirmed"); replacement["request_id"] = .string("replacement")
        var habit = read.payload.object; habit["id"] = .string(read.id); habit["state"] = .string("confirmed")
        let check: JSONValue = .object(["id": .string("past-check"), "plan_item_id": .string(g.id), "date": .string(monday), "value": .number(1), "state": .string("confirmed"), "status": .string("done")])
        LiveMapper.applyCare(.object(["planItems": .array([.object(habit), .object(replacement)]), "habitChecks": .array([check])]), context: .object([:]), to: s.care)
        #expect(s.care.commandments == [g.title, read.title])
        #expect(s.care.goal(g.id)?.id == "new-water")
        #expect(GoalProgress.today(s.care.goals[0], s).current == 1)
    }

    @Test func answeringTheMondaySuggestionDoesNotOfferAnotherGoal() throws {
        let s = store(), g = goal(); install(g, s)
        var other = g; other.id = "other"; other.title = "Other goal"
        s.care.goals.append(other); s.care.commandments.append(other.title); s.care.planItemIDs.append(other.id)
        for goal in [g, other] {
            for offset in 1...42 {
                let day = GoalProgress.adding(-offset, to: monday)
                s.care.goalValues.append(.init(goalID: goal.id, day: day, time: date(day), value: 3))
            }
        }
        let item = try #require(OpenItems.compute(store: s, now: s.now).first { $0.kind == .goalSuggestion })
        let answer = try s.chat.registry.perform(.resolveOpenItems([.init(id: item.id, effect: item.actions[1].effect)]))
        #expect(GoalSuggestions.suggest(s, monday) == nil)
        answer.undo()
        #expect(GoalSuggestions.suggest(s, monday) != nil)
    }

    @Test func manualOpenItemAfterEightDisappearsWithALogAndUndoRestoresIt() throws {
        let s = store(), g = goal(); install(g, s)
        let before = OpenItems.compute(store: s, now: date(monday).addingTimeInterval(19 * 3600))
        #expect(!before.contains { $0.kind == .goalLog })
        let item = try #require(OpenItems.compute(store: s, now: s.now).first { $0.kind == .goalLog })
        #expect(item.title == "Water today?" && item.actions[0].label == "+ 1 L")
        let applied = try s.chat.registry.perform(.resolveOpenItems([.init(id: item.id, effect: item.actions[0].effect)]))
        #expect(!OpenItems.compute(store: s, now: s.now).contains { $0.kind == .goalLog })
        applied.undo()
        #expect(OpenItems.compute(store: s, now: s.now).contains { $0.kind == .goalLog })
    }
}

@MainActor
struct GoalLiveTests {
    private func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<300 { if predicate() { return }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(predicate(), "Goal write did not settle")
    }
    private func remap(_ store: AppStore) async throws {
        let live = try #require(store.live)
        await live.refresh(); store.liveExtras.care = try await live.foodRead("/api/care")
        store.liveWriter?.settle(); LiveMapper.apply(live.cache, to: store); store.liveWriter?.overlay()
    }
    @Test func queuedGoalValuesResolveServerIDsAndUndoVoidsOnlyThatCheck() async throws {
        let transport = GoalTransport()
        let live = LiveStore(transport: transport, vault: GoalVault(), credentials: GoalCredentials(), connectivity: nil,
            cacheDirectory: FileManager.default.temporaryDirectory.appending(path: "goal-tests-" + UUID().uuidString),
            legacyCacheFile: nil, persistenceDebounce: .zero, observeLifecycle: false)
        await live.refresh()
        let store = AppStore(usesLiveData: true, persists: false, liveStore: live), registry = ActionRegistry(store: store)
        let goal = Goal(title: "Water", kind: .number, target: .init(value: 3, unit: "L"), startsOn: store.todayKey)
        _ = try registry.perform(.goal(.init(action: .add, goal: goal)))
        let pending = try #require(store.care.goals.first?.id)
        _ = try registry.perform(.logGoalValue(pending, 1))
        let second = try registry.perform(.logGoalValue(pending, 0.5))
        try await waitUntil { store.liveWrites.count == 3 && store.liveWrites.allSatisfy(\.settled) }
        try await remap(store)
        let saved = try #require(store.care.goal(pending))
        #expect(!saved.id.hasPrefix("pending:"))
        #expect(GoalProgress.today(saved, store).current == 1.5)
        let commands = await transport.commands
        #expect(commands.filter { $0.resource == "checkins" }.allSatisfy { $0.payload["plan_item_id"].string == saved.id })
        #expect(second.canUndo()); second.undo()
        let request = try #require(second.writes.first?.requestID)
        try await waitUntil { store.liveWrites.first { $0.requestID == request }?.undoFinished == true }
        try await remap(store)
        #expect(GoalProgress.today(saved, store).current == 1)
        let finalCommands = await transport.commands
        #expect(finalCommands.contains { $0.resource == "checkins" && $0.payload["void"].bool })
    }
}

private actor GoalTransport: HTTPTransport {
    var commands: [ServiceCommand] = []
    private var records: [String: [String: JSONValue]] = [:]
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        var value: JSONValue = .object([:])
        let environment: JSONValue = .object(["name": .string("PRODUCTION"), "workbook": .string(LiveStore.workbook), "writesEnabled": .bool(true)])
        if path == "/api/commands" {
            let command = try JSONDecoder().decode(ServiceCommand.self, from: request.httpBody!)
            commands.append(command)
            let id = command.correction?["id"].string ?? "goal-record-\(commands.count)"
            let revision = command.correction?["expected_revision"].number ?? 0
            if command.correction != nil && records[command.resource]?[id]?["revision"].number != revision {
                return (Data(#"{"error":"revision conflict"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!)
            }
            var row = records[command.resource]?[id]?.object ?? [:]
            row.merge(command.payload.object) { _, new in new }
            row["id"] = .string(id); row["revision"] = .number(revision + 1); row["request_id"] = .string(command.id)
            row["state"] = .string(command.payload["void"].bool ? "void" : "confirmed")
            records[command.resource, default: [:]][id] = .object(row)
            value = .object(["entryId": .string(id), "revision": .number(revision + 1), "status": .string("saved"), "record": .object(row)])
        } else if path.hasPrefix("/api/records/") {
            let parts = path.split(separator: "/")
            value = .object(["record": records[String(parts[2])]?[String(parts[3])] ?? .null])
        } else if path == "/api/workspace" {
            value = .object(["environment": environment, "records": .object(records.mapValues { .array(Array($0.values)) })])
        } else if path == "/api/care" {
            value = .object(["planItems": .array(Array((records["plan-items"] ?? [:]).values)), "habitChecks": .array(Array((records["checkins"] ?? [:]).values))])
        } else if path == "/api/native/training" { value = .object(["environment": environment, "records": .array([])]) }
        return (try JSONEncoder().encode(value), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct GoalVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "goal-test-cookie", csrf: "goal-test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct GoalCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}
