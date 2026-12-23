import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct LiveWriterTests {
    private var time: Date { LiveMapper.date("2026-10-08 23:42:09")! }
    private var oats: FoodDef {
        FoodDef(id: "srv:oats", name: "Oats", aliases: [], unit: "g", plural: "g", grams: 1,
                kcal: 4, protein: 0.1, carbs: 0.6, fat: 0.08, defaultQty: 100)
    }
    private func food(_ item: FoodItem) -> FoodEntry {
        FoodEntry(day: "2026-10-08", meal: .dinner, time: time, items: [item], heard: "oats")
    }

    @Test func intakeUsesRecordTorontoDateAndComponentGrams() throws {
        let write = LiveWrite.food(food(FoodItem(oats, qty: 150)))
        let command = try #require(LiveCommands.build(write, foods: [oats], test: true).last)
        // Round-trip through the wire encoder, not source-text assertions.
        let json = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(command))
        #expect(json["resource"] == .string("intakes"))
        #expect(json["payload"]["date"] == .string("2026-10-08"))
        #expect(json["payload"]["time"] == .string("23:42"))
        #expect(json["payload"]["components"].array == [.object(["kind": .string("foods"), "id": .string("oats"), "quantity": .number(150), "unit": .string("g")])])
        #expect(json["payload"]["evidence"].string.hasPrefix("TEST "))
        #expect(json["payload"]["meal"] == .null)
        #expect(command.id.hasPrefix("lifeproto-") && command.id == command.id.lowercased())
    }

    @Test func estimateFoodPrecedesIntakeAndHasDeterministicReference() throws {
        let item = FoodItem(name: "Meal estimate", amount: "one bowl", kcal: 350, protein: 20, carbs: 40, fat: 12, source: .photo)
        let commands = LiveCommands.build(.food(food(item)), test: true)
        let catalog = try #require(commands.first), intake = try #require(commands.last)
        #expect(commands.count == 2 && catalog.resource == "foods" && intake.resource == "intakes")
        #expect(catalog.payload["basis_quantity"] == .number(100))
        #expect(catalog.payload["basis_unit"] == .string("g"))
        #expect(catalog.payload["preparation"] == .string("as eaten"))
        #expect(catalog.payload["verification_status"] == .string("estimate"))
        #expect(catalog.payload["provider"] == .string("ai"))
        #expect(catalog.payload["estimate_confidence"] == .string("low"))
        #expect(catalog.payload["nutrients"]["protein_g"] == .number(20))
        #expect(catalog.payload["evidence"].string.contains("portion weight not measured"))
        #expect(catalog.payload["evidence"].string.hasPrefix("TEST "))
        #expect(intake.payload["estimate_confirmed"] == .bool(true))
        #expect(intake.payload["components"].array.first?["id"] == .string(LiveCommands.uuid5(catalog.id + ":foods")))
        #expect(LiveCommands.uuid5("lifeproto-test:foods") == "ce828b7b-77cd-5e4b-88ed-844987ce594e")
    }

    @Test func exactNameMatchKeepsLibraryPortionWeight() throws {
        let egg = FoodDef(id: "sample-egg", name: "OATS", aliases: [], unit: "piece", plural: "pieces", grams: 50,
                          kcal: 200, protein: 5, carbs: 30, fat: 4, defaultQty: 1)
        let commands = LiveCommands.build(.food(food(FoodItem(egg, qty: 2))), foods: [oats], library: [egg])
        #expect(commands.count == 1)
        #expect(commands[0].payload["components"].array.first?["quantity"] == .number(100))
        #expect(commands[0].payload["components"].array.first?["id"] == .string("oats"))
    }

    @Test func undoVoidCarriesRevisionAndReason() {
        let command = LiveCommands.void(requestID: "lifeproto-undo", resource: "intakes", id: "saved-meal", revision: 4,
                                        reason: "Undone in Life Thread", test: false)
        #expect(command.payload == .object(["void": .bool(true), "reason": .string("Undone in Life Thread")]))
        #expect(command.correction == .object(["id": .string("saved-meal"), "expected_revision": .number(4)]))
    }

    @Test func workoutUsesPoundsStringOrdersAndDoneWorkingSets() throws {
        let workout = Workout(name: "Single sets", start: time, end: time.addingTimeInterval(120), exercises: [
            WorkoutExercise(name: "Push up", sets: [.init(weight: 10, reps: 5, done: true, warmup: true),
                .init(weight: nil, reps: 12, done: true), .init(weight: 25, reps: 8, done: true), .init(weight: 25, reps: 8)])])
        let command = try #require(LiveCommands.build(.workout(workout)).last)
        let sets = try #require(command.payload["exercises"].array.first?["sets"].array)
        #expect(sets.count == 2 && sets[0]["weight"] == .number(0) && sets[1]["weight"] == .number(25))
        #expect(sets.map { $0["order"] } == [.string("1"), .string("2")])
        #expect(command.payload["weight_unit"] == .string("lb"))
        #expect(command.payload["duration_seconds"] == .number(120))
        #expect(command.payload["started_local"] == .string("2026-10-08 23:42:09"))
        #expect(command.payload["origin"] == .string("native"))
    }

    @Test func doseParsingAndUnmeasuredDose() throws {
        for (text, quantity, unit) in [("5 g", 5.0, "g"), ("2 caps", 2.0, "caps"), ("2,000 IU", 2000.0, "IU")] {
            let d = SupplementDose(supplementID: "creatine", day: "2026-10-08", time: time, dose: text)
            let p = try #require(LiveCommands.build(.dose(d)).last?.payload)
            #expect(p["quantity"] == .number(quantity) && p["unit"] == .string(unit))
            #expect(p["product_id"] == .string("creatine") && p["consumed"] == .bool(true))
        }
        let d = SupplementDose(supplementID: "creatine", day: "2026-10-08", time: time, dose: "usual dose")
        #expect(LiveCommands.build(.dose(d)).last?.payload["quantity"] == .null)
    }

    @Test func dailyCheckInCorrectionKeepsSleepStressAndQuotesInNote() throws {
        var before = CheckIn(day: "2026-10-08", time: time, scores: [])
        before.serverID = "daily"; before.revision = 2
        let saved = CheckIn(day: before.day, time: time, scores: [
            .init(kind: .sleep, value: 2, quote: "slept badly"), .init(kind: .stress, value: 4),
            .init(kind: .energy, value: 3, quote: "okay")], note: "Long day")
        let command = try #require(LiveCommands.build(.checkIn(saved, before: before)).last)
        #expect(command.payload["energy"] == .number(3) && command.payload["sleep"] == .null)
        #expect(command.payload["note"] == .string("Sleep 2/5 (slept badly)\nStress 4/5\nEnergy 3/5 (okay)\nLong day"))
        #expect(command.correction == LiveCommands.correction(id: "daily", revision: 2))
    }

    @Test func carePayloadsAndScheduleUseSupportedFields() throws {
        let schedule = LiveCommands.schedule(dose: "5 g", timing: "Morning")
        #expect(schedule["type"] == .string("weekly_plan") && schedule["plan"].object.count == 7)
        #expect(LiveCommands.scheduleParts(schedule)?.dose == "5 g")
        #expect(LiveCommands.scheduleParts(schedule)?.timing == "Morning")
        let payload: JSONValue = .object(["title": .string("Creatine"), "kind": .string("supplement"),
            "product_id": .string("creatine"), "schedule": schedule, "source_status": .string("confirmed"),
            "confirmed_by_user": .bool(true)])
        let plan = LiveWrite(target: "supplement:creatine", content: .record(resource: "plan-items", payload: payload))
        let command = try #require(LiveCommands.build(plan, test: true).last)
        #expect(command.payload["confirmed_by_user"] == .bool(true) && command.payload["evidence"].string.hasPrefix("TEST "))
        let journal = JournalEntry(date: time, text: "A long day")
        let entry = try #require(LiveCommands.build(.journal(journal), test: true).last)
        #expect(entry.resource == "journal" && entry.payload["body"] == .string("A long day"))
        #expect(entry.payload["date"] == .string("2026-10-08"))
        let habit = LiveWrite(target: "habit:plan:day", content: .record(resource: "checkins", payload: .object([
            "kind": .string("habit"), "plan_item_id": .string("plan"), "status": .string("done"), "date": .string("2026-10-08")])))
        #expect(LiveCommands.build(habit).last?.payload["plan_item_id"] == .string("plan"))
    }

    @Test func liveAndSampleTargetsApplyAndUndo() throws {
        let live = AppStore(usesLiveData: true, persists: false)
        let before = live.food.targets
        var changed = before; changed.kcal = 2400
        let saved = try ActionRegistry(store: live).perform(.target(.init(old: before, new: changed)))
        #expect(live.food.targets == changed && saved.writes.first?.resource == "targets")
        saved.undo()
        #expect(live.food.targets == before)
        let sample = AppStore(usesLiveData: false, persists: false)
        let old = sample.food.targets
        let applied = try ActionRegistry(store: sample).perform(.target(.init(old: old, new: changed)))
        #expect(sample.food.targets == changed && applied.writes.isEmpty && sample.liveWriter == nil)
        applied.undo()
        #expect(sample.food.targets == old)
    }

    @Test func registryCollectsFoodAndWeightWrites() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let applied = try ActionRegistry(store: store).perform(.log(.init(heard: "oats and weight", meal: .lunch,
            foods: [FoodItem(oats, qty: 1)], weight: 180)))
        #expect(applied.writes.map(\.resource) == ["intakes", "weigh-ins"])
        applied.undo()
        #expect(store.food.entries.isEmpty && store.body.weighIns.isEmpty)
    }
    @Test func looseSetCorrectionsAndPlanTicksCollectActualChanges() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let registry = ActionRegistry(store: store)
        let first = try registry.perform(.log(.init(heard: "a set", meal: .lunch,
            sets: [.init(exercise: "Push up", weight: nil, reps: 12)])))
        #expect(first.writes.first?.resource == "workouts")
        store.training.history[0].serverID = "single-sets"; store.training.history[0].revision = 1
        let second = try registry.perform(.log(.init(heard: "another set", meal: .lunch,
            sets: [.init(exercise: "Push up", weight: nil, reps: 8)])))
        let correction = try #require(second.writes.first)
        let command = try #require(LiveCommands.build(correction).last)
        #expect(command.correction == LiveCommands.correction(id: "single-sets", revision: 1))
        #expect(command.payload["exercises"].array.first?["sets"].array.count == 2)
        second.undo()
        #expect(store.training.history.first?.doneSets == 1)
        store.care.commandments = ["Workbook", "Server habit"]; store.care.planItemIDs = [nil, "plan"]
        #expect(try registry.perform(.tickPlan(index: 0, on: true)).writes.isEmpty)
        let tick = try registry.perform(.tickPlan(index: 1, on: true))
        #expect(tick.writes.first?.resource == "checkins")
        tick.undo()
        #expect(!store.care.isDone(1, on: store.todayKey))
        let add = try registry.perform(.plan(.init(action: .add, newText: "Walk", backing: .manual)))
        #expect(store.care.commandments.count == store.care.planItemIDs.count)
        #expect(store.care.planItemIDs.last!?.hasPrefix("pending:lifeproto-") == true)
        add.undo()
        #expect(store.care.commandments == ["Workbook", "Server habit"] && store.care.planItemIDs == [nil, "plan"])
    }

    @Test func inventoryFailureDoesNotMutatePlan() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        #expect(throws: ActionRegistry.Failure.self) {
            try ActionRegistry(store: store).perform(.supplement(.init(action: .add, name: "Missing product", dose: "5 g", timing: "Morning")))
        }
        #expect(store.care.supplements.isEmpty && store.care.commandments.isEmpty)
    }

}
