import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct FlexibleGoalsGroceriesTests {
    private func store() -> AppStore {
        let now = LiveMapper.date("2026-10-12 12:00:00")!
        let s = AppStore(usesLiveData: true, persists: false, clock: Clock(realNow: { now }))
        s.clock.pretend = .now; s.food.targets = .init(); s.food.targetHistory = []
        s.food.entries = []; s.training.history = []; s.training.active = nil; s.groceries = .init()
        return s
    }
    private func targets(_ kcal: Double, protein: Double = 200) -> DayTargets {
        DayTargets(.init(kcal: kcal, protein: protein, proteinFloor: 180, carbs: 200, fat: 70))
    }
    private var schedule: TargetSchedule {
        .init(mode: .training_rest, variants: ["training": targets(2400), "rest": targets(2000)])
    }
    private func command(_ write: LiveWrite) throws -> ServiceCommand { try #require(LiveCommands.build(write).last) }

    @Test func targetModesResolveAndOldCodableTargetsStillLoad() throws {
        let food = FoodModel()
        food.targets.schedule = schedule
        #expect(food.targets(for: "2026-10-12", trained: true).kcal == 2400)
        #expect(food.targets(for: "2026-10-12", trained: false).kcal == 2000)
        food.targets.schedule = .init(mode: .weekday_weekend, variants: ["weekday": targets(2100), "weekend": targets(2300)])
        #expect(food.targets(for: "2026-10-16", trained: true).kcal == 2100)
        #expect(food.targets(for: "2026-10-17", trained: false).kcal == 2300)
        #expect(food.targets(for: "2026-10-18", trained: true).kcal == 2300)
        food.targets.schedule = .init(mode: .per_weekday, variants: Dictionary(uniqueKeysWithValues: (1...7).map { (String($0), targets(2000 + Double($0))) }))
        for offset in 0..<7 {
            #expect(food.targets(for: GoalProgress.adding(offset, to: "2026-10-12"), trained: false).kcal == 2001 + Double(offset))
        }
        food.targets.schedule = .init(mode: .same, variants: [:])
        #expect(food.targets(for: "2026-10-12", trained: true).kcal == food.targets.kcal)
        let legacy = Data(#"{"kcal":2100,"protein":190,"proteinFloor":180,"carbs":200,"fat":70}"#.utf8)
        #expect(try JSONDecoder().decode(FoodModel.Targets.self, from: legacy).schedule == nil)
    }

    @Test func todayUsesFinishedActiveAndPlannedTraining() {
        let s = store(); s.food.targets.schedule = schedule
        // With no recent sessions a workout is planned by the existing trainingDue helper.
        #expect(s.trainingDue && s.todayTargets.kcal == 2400)
        s.body.plan.movedWorkout[s.todayKey] = "Upper A"
        #expect(!s.trainingDue && s.todayTargets.kcal == 2000)
        var workout = Workout(name: "Upper A", start: s.now, exercises: [])
        s.training.active = workout
        #expect(s.todayTargets.kcal == 2400)
        s.training.active = nil; workout.end = s.now; s.training.history = [workout]
        #expect(s.todayTargets.kcal == 2400)
        workout.start = s.clock.day(-1); s.training.history = [workout]
        #expect(s.todayTargets.kcal == 2000)
    }

    @Test func targetScheduleMapsWritesAndUndoes() throws {
        let s = store(); let old = s.food.targets
        var new = old; new.schedule = schedule
        let result = try s.chat.registry.perform(.target(.init(old: old, new: new)), source: .you)
        let write = try #require(result.writes.first), payload = try command(write).payload
        #expect(payload["schedule"] == schedule.json)
        #expect(payload["schedule"]["variants"]["training"]["protein_g"].number == 200)
        #expect(s.food.targets.schedule == schedule)
        #expect(try JSONDecoder().decode(TargetsChange.self, from: JSONEncoder().encode(TargetsChange(old: old, new: new))).new.schedule == schedule)
        let mapped = store()
        LiveMapper.apply(ServiceCache(workspace: .object(["summary": .object(["targets": payload])])), to: mapped)
        #expect(mapped.food.targets.schedule == schedule)
        #expect(mapped.todayTargets.kcal == 2400)
        result.undo(); #expect(s.food.targets == old && s.food.targetHistory.isEmpty)
        let again = try s.chat.registry.perform(.target(.init(old: old, new: new)), source: .you)
        var same = new; same.schedule = nil
        let clear = try s.chat.registry.perform(.target(.init(old: new, new: same)), source: .you)
        #expect(try command(#require(clear.writes.first)).payload["schedule"] == .null)
        clear.undo(); #expect(s.food.targets.schedule == schedule)
        again.undo(); #expect(s.food.targets == old)
    }

    @Test func diaryMetricsAndWaterUseRealValuesAndUndo() throws {
        let s = store()
        var food = FoodItem(name: "Oats", amount: "100 g", kcal: 375, protein: 12.5, carbs: 67.5, fat: 7.5, source: .label)
        food.fibre = 10; food.sodium = 2
        s.food.entries = [.init(day: s.todayKey, meal: .breakfast, time: s.now, items: [food])]
        func goal(_ metric: GoalTarget.Metric, unit: String = "g") -> Goal {
            Goal(id: metric.rawValue, title: metric.title, kind: .number, target: .init(value: 30, unit: unit, metric: metric), startsOn: s.todayKey)
        }
        #expect(GoalProgress.daily(goal(.fibre_g), s, on: s.todayKey) == 10)
        #expect(GoalProgress.daily(goal(.carbs_g), s, on: s.todayKey) == 67.5)
        var weekly = goal(.fibre_g); weekly.target?.period = .week
        #expect(GoalProgress.today(weekly, s).current == 10)
        s.food.entries[0].items[0].fibre = nil
        #expect(GoalProgress.daily(goal(.fibre_g), s, on: s.todayKey) == nil)
        #expect(GoalPresentation.amount(GoalProgress.today(goal(.fibre_g), s), target: goal(.fibre_g).target!).hasPrefix("—"))
        let water = goal(.water_ml, unit: "mL"); s.care.goals = [water]
        let add = try s.chat.registry.perform(.logGoalValue(water.id, 250), source: .you)
        #expect(GoalProgress.today(water, s).current == 250)
        #expect(try command(#require(add.writes.first)).payload["value"].number == 250)
        add.undo(); #expect(GoalProgress.today(water, s).current == nil)
    }

    @Test func foodCatalogCarriesKnownMicronutrients() throws {
        let row: JSONValue = .object(["id": .string("oats"), "name": .string("Oats"), "basis_quantity": .number(100), "basis_unit": .string("g"),
            "nutrients": .object(["kcal": .number(375), "protein_g": .number(12.5), "carbs_g": .number(67.5), "fat_g": .number(7.5), "fibre_g": .number(10), "sodium_mg": .number(2)])])
        let item = FoodItem(try #require(LiveCatalog.food(row)), qty: 50)
        #expect(item.fibre == 5 && item.sodium == 1)
        let captured = try CapturedFood(requestID: "oats-request", payload: row, existingID: "oats")
        #expect(try captured.item(quantity: 50, source: .label).fibre == 5)
    }

    @Test func pantryRenameCountDeleteAndUndoProduceCorrectCommands() throws {
        let s = store(), original = GroceryModel.Pantry(id: "lot-1", name: "Rice", remaining: 2, unit: "kg", revision: 3, serverID: "lot-1")
        s.groceries.pantry = [original]
        let rename = try s.chat.registry.perform(.editPantry(original.id, name: "Brown rice", remaining: nil), source: .you)
        let renamed = try command(#require(rename.writes.first))
        #expect(renamed.resource == "grocery-lots" && renamed.payload["name"].string == "Brown rice")
        #expect(renamed.correction == LiveCommands.correction(id: "lot-1", revision: 3))
        rename.undo(); #expect(s.groceries.pantry == [original])
        let count = try s.chat.registry.perform(.editPantry(original.id, name: nil, remaining: 1.5), source: .you)
        let counted = try command(#require(count.writes.first))
        #expect(counted.resource == "grocery-events" && counted.payload["action"].string == "count")
        #expect(counted.payload["quantity"].number == 1.5 && counted.payload["decision_note"].string == "Counted by the user")
        #expect(counted.payload["actual"].bool && counted.payload["lot_id"].string == original.id)
        count.undo(); #expect(s.groceries.pantry == [original])
        let deletion = try s.chat.registry.perform(.deletePantry(original.id), source: .you)
        #expect(try command(#require(deletion.writes.first)).payload["void"].bool)
        #expect(s.groceries.pantry.isEmpty)
        deletion.undo(); #expect(s.groceries.pantry == [original])
        let used = try s.chat.registry.perform(.checkPantry([original.id], stillHave: false), source: .you)
        #expect(try command(#require(used.writes.first)).payload["quantity"].number == 2)
        used.undo(); #expect(s.groceries.pantry == [original])
    }

    @Test func pantryParserAddsThreeLotsAndCountsWithUndo() throws {
        let s = store(), inputs = try #require(GroceryParser.items("rice, 12 eggs, 2 kg chicken"))
        let result = try s.chat.registry.perform(.addPantry(inputs), source: .you)
        #expect(s.groceries.pantry.map(\.name) == ["rice", "eggs", "chicken"])
        #expect(s.groceries.pantry.map(\.remaining) == [1, 12, 2])
        #expect(s.groceries.pantry.map(\.unit) == ["each", "each", "kg"])
        let lots = result.writes.filter { $0.resource == "grocery-lots" }
        let counts = result.writes.filter { $0.resource == "grocery-events" }
        #expect(lots.count == 3 && counts.count == 3)
        for (lot, count) in zip(lots, counts) {
            #expect(try command(lot).payload["order_id"] == .null)
            #expect(try command(count).payload["lot_id"].string == "pending:" + lot.requestID)
        }
        result.undo(); #expect(s.groceries.pantry.isEmpty)
        let proposal = try ToolRunner(store: s).groceryProposal(["items": [["name": "rice"]]], "Pantry", pantry: true)
        guard case .addPantry = proposal.blocks.first?.proposal?.payload else { Issue.record("Expected pantry proposal"); return }
        #expect(EngineTools.allNames.contains("add_to_pantry"))
    }

    @Test func shoppingCorrectionPositionsAndOptionalPantryTransfer() throws {
        let s = store()
        s.groceries.shopping = ["Eggs", "Milk", "Rice"].enumerated().map {
            .init(id: "shop-\($0.offset)", revision: 2, item: .init(name: $0.element), serverID: "shop-\($0.offset)")
        }
        let original = s.groceries.shopping
        let edit = try s.chat.registry.perform(.editGrocery("shop-0", .init(name: "Large eggs", quantity: 12, unit: "each")), source: .you)
        let correction = try command(#require(edit.writes.first))
        #expect(correction.payload["name"].string == "Large eggs" && correction.payload["quantity"].number == 12)
        #expect(correction.correction == LiveCommands.correction(id: "shop-0", revision: 2))
        edit.undo(); #expect(s.groceries.shopping == original)
        let reorder = try s.chat.registry.perform(.reorderGroceries(["shop-2", "shop-0", "shop-1"]), source: .you)
        #expect(s.groceries.needed.map(\.id) == ["shop-2", "shop-0", "shop-1"])
        #expect(try reorder.writes.map { try command($0).payload["position"].number } == [0, 1, 2])
        reorder.undo(); #expect(s.groceries.needed.map(\.id) == original.map(\.id))
        let bought = try s.chat.registry.perform(.buyGrocery("shop-0"), source: .you)
        #expect(s.groceries.pantry.isEmpty)
        let transfer = try s.chat.registry.perform(.addPantry([s.groceries.shopping[0].item]), source: .you)
        #expect(s.groceries.pantry.first?.name == "Eggs" && transfer.writes.first?.resource == "grocery-lots")
        transfer.undo(); bought.undo(); #expect(s.groceries.shopping == original && s.groceries.pantry.isEmpty)
    }

    @Test func pantryLiveWritesResolveIDsAndUndoAcrossRefresh() async throws {
        let transport = FlexiblePantryTransport()
        let directory = FileManager.default.temporaryDirectory.appending(path: "flexible-pantry-" + UUID().uuidString)
        let live = LiveStore(transport: transport, vault: FlexiblePantryVault(), credentials: FlexiblePantryCredentials(), connectivity: nil,
                             cacheDirectory: directory, legacyCacheFile: nil, persistenceDebounce: .zero, observeLifecycle: false)
        await live.refresh()
        let s = AppStore(usesLiveData: true, persists: false, liveStore: live)
        func wait(_ predicate: () -> Bool) async throws {
            for _ in 0..<300 { if predicate() { return }; try await Task.sleep(for: .milliseconds(10)) }
            #expect(predicate(), "Pantry writes did not settle")
        }
        func refresh() async {
            await live.refresh(); s.liveWriter?.settle(); LiveMapper.apply(live.cache, to: s); s.liveWriter?.overlay()
        }
        let add = try s.chat.registry.perform(.addPantry([.init(name: "Rice", quantity: 2, unit: "kg")]), source: .you)
        try await wait { s.liveWrites.allSatisfy(\.settled) }
        await refresh()
        var commands = await transport.commands
        #expect(commands.map(\.resource) == ["grocery-lots", "grocery-events"])
        let lotID = try #require(s.groceries.pantry.first?.serverID)
        #expect(commands[1].payload["lot_id"].string == lotID)
        #expect(s.groceries.pantry.count == 1 && s.groceries.pantry[0].remaining == 2 && add.canUndo())
        let id = try #require(s.groceries.pantry.first?.id)
        let count = try s.chat.registry.perform(.editPantry(id, name: "Brown rice", remaining: 1.5), source: .you)
        try await wait { count.writes.allSatisfy { w in s.liveWrites.first { $0.requestID == w.requestID }?.settled == true } }
        await refresh()
        #expect(s.groceries.pantry.first?.name == "Brown rice" && s.groceries.pantry.first?.remaining == 1.5)
        #expect(count.canUndo()); count.undo()
        try await wait { count.writes.allSatisfy { w in s.liveWrites.first { $0.requestID == w.requestID }?.undoFinished == true } }
        await refresh()
        #expect(s.groceries.pantry.first?.name == "Rice" && s.groceries.pantry.first?.remaining == 2)
        let deletion = try s.chat.registry.perform(.deletePantry(try #require(s.groceries.pantry.first?.id)), source: .you)
        try await wait { s.liveWrites.first { $0.requestID == deletion.writes[0].requestID }?.settled == true }
        await refresh(); #expect(s.groceries.pantry.isEmpty)
        deletion.undo()
        try await wait { s.liveWrites.allSatisfy(\.finished) }
        await refresh()
        #expect(s.groceries.pantry.count == 1 && s.groceries.pantry.first?.remaining == 2)
        #expect(s.groceries.pantry.first?.serverID != lotID)
        commands = await transport.commands
        #expect(commands.last?.resource == "grocery-events" && commands.last?.payload["quantity"].number == 2)
    }

    @Test func freshStartRowsArePerItemAndGroupedByDelivery() throws {
        let s = store()
        s.groceries.pantry = [
            .init(id: "rice", name: "Rice", remaining: 1, unit: "kg", purchased: .string("2026-10-01"), orderID: "old", toCheck: true),
            .init(id: "eggs", name: "Eggs", remaining: 12, unit: "each", purchased: .string(s.todayKey), orderID: "new", toCheck: true),
            .init(id: "milk", name: "Milk", remaining: 1, unit: "L", purchased: .string(s.todayKey), orderID: "new", toCheck: true)]
        let snapshot = GroceriesToCheckSnapshot(s.groceries, today: s.todayKey)
        #expect(snapshot.deliveries.map { $0.items.map(\.id) } == [["eggs", "milk"], ["rice"]])
        #expect(snapshot.olderIDs == ["rice"])
        let checked = try s.chat.registry.perform(.checkPantry(["eggs"], stillHave: true), source: .you)
        #expect(GroceriesToCheckSnapshot(s.groceries, today: s.todayKey).deliveries.flatMap(\.items).map(\.id) == ["milk", "rice"])
        checked.undo(); #expect(GroceriesToCheckSnapshot(s.groceries, today: s.todayKey).deliveries.flatMap(\.items).count == 3)
    }
}

private actor FlexiblePantryTransport: HTTPTransport {
    var commands: [ServiceCommand] = []
    private var rows: [String: JSONValue] = [:]
    private var resources: [String: String] = [:]
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        var value: JSONValue = .object([:])
        let environment: JSONValue = .object(["name": .string("PRODUCTION"), "workbook": .string(LiveStore.workbook), "writesEnabled": .bool(true)])
        if path == "/api/commands" {
            let command = try JSONDecoder().decode(ServiceCommand.self, from: request.httpBody!)
            commands.append(command)
            let id = command.correction?["id"].string ?? "record-\(commands.count)"
            let revision = command.correction?["expected_revision"].number ?? 0
            if command.correction != nil && rows[id]?["revision"].number != revision {
                return (Data(#"{"error":"revision conflict"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!)
            }
            var row = rows[id]?.object ?? [:]; row.merge(command.payload.object) { _, new in new }
            row["id"] = .string(id); row["revision"] = .number(revision + 1); row["request_id"] = .string(command.id)
            row["state"] = .string(command.payload["void"].bool ? "void" : "confirmed")
            rows[id] = .object(row); resources[id] = command.resource
            value = .object(["entryId": .string(id), "revision": .number(revision + 1), "status": .string("saved"), "record": .object(row)])
        } else if path.hasPrefix("/api/records/") {
            value = .object(["record": rows[String(path.split(separator: "/").last!)] ?? .null])
        } else if path == "/api/workspace" {
            value = .object(["environment": environment])
        } else if path == "/api/native/training" {
            value = .object(["environment": environment, "records": .array([])])
        } else if path == "/api/native/groceries" {
            let pantry = rows.values.filter { resources[$0["id"].string] == "grocery-lots" && $0["state"].string != "void" }.compactMap { lot -> JSONValue? in
                let events = commands.filter { $0.resource == "grocery-events" && $0.correction == nil && $0.payload["lot_id"] == lot["id"] }
                let active = events.filter { event in rows.values.contains { $0["request_id"].string == event.id && $0["state"].string != "void" } }
                var row = lot.object
                if let count = active.last { row["remaining"] = count.payload["quantity"] }
                if row["remaining"]?.number == 0 { return nil }
                return .object(row)
            }
            value = .object(["pantry": .array(pantry), "shopping": .array([])])
        }
        return (try JSONEncoder().encode(value), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct FlexiblePantryVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "test-cookie", csrf: "test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct FlexiblePantryCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}
