import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct LiveMapperTests {
    private func value(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }

    private func workspace(_ intake: String) throws -> JSONValue {
        try value("""
        {"records":{"foods":[{"id":"oats","name":"Fixture oats","state":"confirmed",
          "basis_quantity":100,"basis_unit":"g","serving_quantity":40,"serving_unit":"g",
          "nutrients":{"kcal":400,"protein_g":10,"carbs_g":60,"fat_g":8}}],
          "intakes":[\(intake)]},"summary":{"targets":{"kcal":2100,"protein_g":160,"protein_floor_g":150}}}
        """)
    }

    @Test func intakeScalesGramsAndUsesTorontoTime() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache()
        cache.workspace = try workspace("""
        {"id":"meal","revision":3,"date":"2026-10-07","time":"08:00","consumed":true,
         "components":[{"kind":"foods","id":"oats","quantity":150,"unit":"g"}]}
        """)
        LiveMapper.apply(cache, to: store)
        let entry = try #require(store.food.entries.first)
        #expect(entry.serverID == "meal" && entry.revision == 3)
        #expect(entry.day == "2026-10-07" && entry.meal == .breakfast)
        #expect(entry.time == LiveMapper.date("2026-10-07 08:00"))
        #expect(entry.title == nil)
        let item = try #require(entry.items.first)
        #expect(item.foodID == "srv:oats" && item.qty == 150 && item.amount == "150 g")
        #expect(entry.macros == Macros(kcal: 600, protein: 15, carbs: 90, fat: 12))
        #expect(store.food.targets.kcal == 2100 && store.food.targets.proteinFloor == 150)
        #expect(store.food.targets.carbs == 0 && store.food.targets.fat == 0)
        #expect(LiveCatalog.foods.first?.defaultQty == 40)
    }

    @Test func backgroundRestoreAndMapPreserveAPendingLocalIntake() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshot = try workspace("""
        {"id":"meal","date":"2026-10-07","time":"08:00","consumed":true,
         "components":[{"kind":"foods","id":"oats","quantity":150,"unit":"g"}]}
        """)
        try CacheFiles.writeAtomically(JSONEncoder().encode(snapshot), to: directory.appending(path: CacheDomain.workspace.fileName))
        let live = LiveStore(vault: EmptyVault(), connectivity: nil, cacheDirectory: directory,
                             legacyCacheFile: nil, observeLifecycle: false)
        let store = AppStore(usesLiveData: true, persists: false)
        let pending = FoodEntry(requestID: "pending", day: "2026-10-07", meal: .lunch, time: .now, items: [])
        store.food.entries = [pending]
        #expect(await LiveMapper.apply(live, to: store))
        #expect(store.food.entries.map(\.serverID) == ["meal", nil])
        #expect(store.food.entries.last?.id == pending.id)
        #expect(store.food.totals(on: "2026-10-07").protein == 15)
    }

    private nonisolated struct EmptyVault: SessionStoring {
        func load() -> Data? { nil }
        func save(_ data: Data) throws {}
        func clear() {}
    }

    @Test func voidUnconsumedAndSupersededIntakesAreSkipped() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache()
        cache.workspace = try workspace("""
        {"id":"void","state":"void","date":"2026-10-07"},
        {"id":"planned","consumed":false,"date":"2026-10-07"},
        {"id":"old","date":"2026-10-07","components":[{"kind":"foods","id":"oats","grams":100}]},
        {"id":"new","supersedes":"old","state":"confirmed","date":"2026-10-07",
         "components":[{"kind":"foods","id":"oats","grams":50}]}
        """)
        LiveMapper.apply(cache, to: store)
        #expect(store.food.entries.map(\.serverID) == ["new"])
        #expect(store.food.entries.first?.time == LiveMapper.date("2026-10-07 12:00"))
    }

    @Test func unresolvedComponentUsesWholeIntakeTotalsOnce() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache()
        cache.workspace = try workspace("""
        {"id":"meal","date":"2026-10-07","evidence":"Fixture mixed meal","verification_status":"estimate",
         "components":[{"kind":"foods","id":"oats","grams":100},{"kind":"foods","id":"unknown","grams":20}],
         "nutrients":{"kcal":510,"protein_g":22,"carbs_g":70,"fat_g":16}}
        """)
        LiveMapper.apply(cache, to: store)
        let entry = try #require(store.food.entries.first)
        #expect(entry.items.count == 1 && entry.macros.kcal == 510)
        #expect(entry.items.first?.name == "Fixture mixed meal" && entry.items.first?.source == .estimate)
    }

    @Test func kilogramsAndRoutineWorkingSets() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let workout = try value("""
        {"id":"workout","revision":2,"name":"Fixture lift","date":"2026-10-07",
         "started_local":"2026-10-07 18:00:00","duration_seconds":1800,"weight_unit":"kg",
         "exercises":[{"name":"Squat","sets":[{"weight":20,"reps":10,"kind":"warmup"},
            {"weight":100,"reps":5},{"weight":100,"reps":4}]}]}
        """)
        var cache = ServiceCache()
        cache.training = .object(["records": .array([workout])])
        store.liveExtras.routines = .object(["available": .bool(true), "records": .array([workout])])
        LiveMapper.apply(cache, to: store)
        let mapped = try #require(store.training.history.first)
        #expect(mapped.serverID == "workout" && mapped.revision == 2)
        #expect(mapped.end?.timeIntervalSince(mapped.start) == 1800)
        let sets = try #require(mapped.exercises.first?.sets)
        #expect(abs((sets[1].weight ?? 0) - 220.46226218) < 0.000001)
        #expect(sets.allSatisfy(\.done) && sets[0].warmup)
        let template = try #require(store.training.routines.first?.exercises.first)
        #expect(template.sets == 2 && template.reps == 5 && template.warmup)
    }

    @Test func whoopStagesWeightsStepsAndMissingFields() throws {
        let row = try value("""
        {"date":"2026-10-07","sleep_hours":7.5,"sleep_start":"2026-10-07T02:00:00Z",
         "sleep_end":"2026-10-07T10:00:00Z","stages_min":{"deep":90,"rem":120,"light":240,"awake":30},
         "hrv":48,"rhr":55,"recovery":82,"strain":12}
        """)
        let body = try value("""
        {"dailyLog":{"records":[{"date":"2026-10-07","pounds":181}]},
         "scale":{"records":[{"date":"2026-10-07","measuredAt":"2026-10-07T14:00:00Z","pounds":179},
          {"date":"2026-10-07","measuredAt":"2026-10-07T12:00:00Z","pounds":180}]}}
        """)
        let days = LiveMapper.bodyDays([row, try value("{\"date\":\"2026-10-06\",\"hrv\":42}")],
                                       body: body, steps: ["2026-10-07": 4321])
        let day = try #require(days.first)
        #expect(days.count == 1 && day.sleepHours == 7.5)
        #expect(day.deep == 1.5 && day.rem == 2 && day.light == 4 && day.awake == 0.5)
        #expect(day.weight == 179 && day.steps == 4321)
        #expect(LiveMapper.bodyDays([row], body: .null, steps: [:]).first?.steps == 0)
        let model = BodyModel(liveMode: true)
        model.setDays(days)
        let encoded = try JSONEncoder.proto.encode(model.data)
        let restored = BodyModel(liveMode: true)
        restored.load(try JSONDecoder.proto.decode(BodyModel.Data.self, from: encoded))
        restored.generate(clock: Clock()); restored.generateIfNeeded(clock: Clock())
        #expect(restored.days == days && restored.measurements.isEmpty)
    }

    @Test func habitsUsePlanIdentityAndWorkbookDuplicatesAreSkipped() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        store.liveExtras.care = try value("""
        {"planItems":[{"id":"habit","state":"confirmed","title":"Walk"},
                       {"id":"removed","state":"void","title":"Removed"},
                       {"id":"proposed","state":"proposed","title":"Maybe"}],
         "plan":{"commandments":[{"text":"Walk"},{"text":"Rest"}]},
         "habitChecks":[{"date":"2026-10-07","plan_item_id":"habit","status":"done"},
                        {"date":"2026-10-06","plan_item_id":"habit","status":"done","state":"void"}]}
        """)
        LiveMapper.apply(ServiceCache(), to: store)
        #expect(store.care.commandments == ["Walk", "Rest"])
        #expect(store.care.planItemIDs == ["habit", nil])
        #expect(store.care.done["2026-10-07"] == [0])
        #expect(store.care.done["2026-10-06"] == nil)
    }

    @Test func pendingLocalRecordsSurviveAndEmptyLiveResetNeverSeeds() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        #expect(store.food.entries.isEmpty && store.training.history.isEmpty && store.body.days.isEmpty)
        #expect(store.care.commandments.isEmpty && store.care.supplements.isEmpty && store.training.routines.isEmpty)
        let time = try #require(LiveMapper.date("2026-10-07 12:00"))
        let pending = FoodEntry(requestID: "pending-request", day: "2026-10-07", meal: .lunch, time: time, items: [])
        store.food.entries = [pending, FoodEntry(day: "2026-10-07", meal: .lunch, time: time, items: [])]
        var cache = ServiceCache(); cache.workspace = try workspace("")
        LiveMapper.apply(cache, to: store)
        #expect(store.food.entries == [pending])
        LiveMapper.apply(ServiceCache(), to: store)
        #expect(store.food.entries == [pending])
        store.resetSampleData()
        #expect(store.food.entries.isEmpty && store.body.days.isEmpty && store.care.commandments.isEmpty)
    }

    @Test func legacyRecordsDecodeWithoutIdentityAndExtrasMergeKeepsCache() throws {
        let oldEntry = """
        {"id":"00000000-0000-0000-0000-000000000001","day":"2026-10-07","meal":"lunch","time":0,"items":[]}
        """
        let decoded = try JSONDecoder.proto.decode(FoodEntry.self, from: Data(oldEntry.utf8))
        #expect(decoded.serverID == nil && decoded.revision == nil && decoded.requestID == nil)
        var extras = LiveExtras(routines: try value("{\"available\":true,\"records\":[]}"),
                                care: try value("{\"plan\":{}}"))
        extras.merge(LiveExtras())
        extras.merge(LiveExtras(routines: try value("{\"available\":false}"), care: try value("{\"available\":false}")))
        #expect(extras.routines?["available"] == .bool(true) && extras.care?["plan"] == .object([:]))
        let roundTrip = try JSONDecoder.proto.decode(LiveExtras.self, from: JSONEncoder.proto.encode(extras))
        #expect(roundTrip.routines == extras.routines && roundTrip.care == extras.care)
    }

    @Test func catalogRetirementBatchScalingAndLiveLookup() throws {
        let food = try value("""
        {"id":"current","name":"Fixture oats, plain","brand":"Fixture","barcode":"12345",
         "state":"confirmed","supersedes":"old","basis_g":100,"verification_status":"estimate",
         "nutrients":{"kcal":400,"protein_g":10,"carbs_g":60,"fat_g":8}}
        """)
        let old = try value("{\"id\":\"old\",\"state\":\"confirmed\"}")
        let void = try value("{\"id\":\"void\",\"state\":\"void\"}")
        LiveCatalog.register([old, food, void])
        #expect(LiveCatalog.foods.map(\.id) == ["srv:current"])
        #expect(LiveCatalog.foods.first?.aliases == ["fixture oats plain"])
        let records = try value("""
        {"batches":[{"id":"batch","name":"Fixture stew","finished_g":500,
          "nutrients":{"kcal":1000,"protein_g":80,"carbs_g":100,"fat_g":30}}]}
        """)
        let intake = try value("""
        {"id":"meal","date":"2026-10-07","components":[{"kind":"batches","id":"batch","grams":125}]}
        """)
        let entry = try #require(LiveMapper.foodEntries([intake], records: records).first)
        #expect(entry.macros.kcal == 250 && entry.macros.protein == 20)
        if Variant.current.usesLiveData {
            #expect(FoodLibrary.food("srv:current")?.brand == "Fixture")
            #expect(FoodLibrary.food(barcode: "0012345")?.id == "srv:current")
            #expect(FoodLibrary.search("fixture oats").first?.id == "srv:current")
            #expect(Matcher.parse("150 g fixture oats plain", supplements: []).foods.first?.food.id == "srv:current")
        } else {
            #expect(FoodLibrary.food("srv:current") == nil)
            #expect(FoodLibrary.search("fixture oats").isEmpty)
        }
    }

    @Test func everyPendingListSurvivesAndCareRecordsMap() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let time = try #require(LiveMapper.date("2026-10-07 12:00"))
        let workout = Workout(requestID: "pending-workout", name: "Pending", start: time, end: time, exercises: [])
        let dose = SupplementDose(requestID: "pending-dose", supplementID: "product", day: "2026-10-07", time: time, dose: "1 g")
        let check = CheckIn(requestID: "pending-check", day: "2026-10-07", time: time, scores: [])
        let journal = JournalEntry(requestID: "pending-journal", date: time, text: "Pending")
        store.training.history = [workout]; store.care.doses = [dose]
        store.care.checkIns = [check]; store.care.journal = [journal]
        store.liveExtras.care = try value("""
        {"planItems":[{"id":"plan","state":"confirmed","kind":"supplement","product_id":"product",
          "title":"Fixture supplement","schedule":{"type":"daily"}}],
         "checkins":[{"id":"check","revision":4,"kind":"daily","date":"2026-10-06","energy":4,"mood":3,"soreness":2,"note":"Fixture note"}],
         "journal":[{"id":"journal","revision":2,"date":"2026-10-06","body":"Fixture journal"}]}
        """)
        var cache = ServiceCache()
        cache.context = try value("{\"supplements\":[[\"product\",\"Inventory name\",\"Label\",\"g\"]]}")
        cache.training = try value("{\"records\":[]}")
        cache.workspace = try value("""
        {"records":{"supplements":[{"id":"dose","revision":3,"date":"2026-10-06","product_id":"product",
          "consumed":true,"quantity":5,"unit":"g"}]}}
        """)
        LiveMapper.apply(cache, to: store)
        #expect(store.training.history == [workout])
        #expect(store.care.doses.contains(dose) && store.care.checkIns.contains(check) && store.care.journal.contains(journal))
        #expect(store.care.doses.first?.dose == "5 g" && store.care.doses.first?.revision == 3)
        #expect(store.care.checkIns.first?.score(.energy)?.value == 4 && store.care.checkIns.first?.note == "Fixture note")
        #expect(store.care.journal.first?.text == "Fixture journal" && store.care.journal.first?.serverID == "journal")
        #expect(store.care.supplements.first?.name == "Inventory name" && store.care.supplements.first?.timing == "Every day")
        let saved = try JSONEncoder.proto.encode(store.snapshot)
        let snapshot = try JSONDecoder.proto.decode(AppStore.Snapshot.self, from: saved)
        #expect(snapshot.care.planItemIDs == ["plan"] && snapshot.liveExtras?.care == store.liveExtras.care)
    }

    @Test func unavailableRoutinesUseNewestRecentWorkoutPerName() {
        let store = AppStore(usesLiveData: true, persists: false)
        let now = store.clock.now
        let exercise = WorkoutExercise(name: "Fixture exercise", sets: [WorkoutSet(weight: 42, reps: 7, done: true)])
        store.training.history = [
            Workout(name: "Fixture routine", start: now.addingTimeInterval(-86_400), end: now, exercises: [exercise]),
            Workout(name: "Fixture routine", start: now.addingTimeInterval(-172_800), end: now, exercises: []),
            Workout(name: "Old routine", start: now.addingTimeInterval(-90 * 86_400), end: now, exercises: [])
        ]
        LiveMapper.apply(ServiceCache(), to: store)
        #expect(store.training.routines.map(\.name) == ["Fixture routine"])
        #expect(store.training.routines.first?.exercises.first?.weight == 42)
    }

    @Test func sampleModeStillSeedsAllAreas() {
        let store = AppStore(usesLiveData: false, persists: false)
        #expect(!store.food.entries.isEmpty && !store.training.history.isEmpty && !store.body.days.isEmpty)
        #expect(store.care.commandments == Sample.commandments)
        #expect(store.food.targets == FoodModel.Targets())
        #expect(store.training.routines == TrainingModel.seedRoutines)
        #expect(store.care.supplements == CareModel.seedSupplements)
    }
}
