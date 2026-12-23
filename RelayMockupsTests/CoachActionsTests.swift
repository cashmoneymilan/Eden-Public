import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor
struct CoachActionsTests {
    private func store() -> AppStore { AppStore(usesLiveData: false, persists: false) }
    private func object(_ text: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }
    private func settled(_ chat: ChatEngine) async throws {
        for _ in 0..<200 where chat.busy { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!chat.busy)
    }
    private func engine(_ store: AppStore, rounds: [[(String, [String: Any])]], reply: String = "") -> ChatEngine {
        let chat = ChatEngine(store: store, fileURL: nil)
        chat.demoTransport = DemoTransport(script: .init(rounds: rounds, reply: reply))
        return chat
    }

    @Test func everyCapabilityInvokesRouterAndHasShellHandler() throws {
        for screen in AppCapabilities.all {
            let store = store()
            store.training.active = nil
            var requests: [AppScreenRequest] = []
            var destinations: [LTShell.CoachDestination] = []
            store.chat.openScreen = { request in
                requests.append(request)
                return try LTShell.route(request, store: store) { destinations.append($0) }
            }
            defer { store.chat.openScreen = nil }
            let routine = try #require(store.training.routines.last)
            let outcome = ToolRunner(store: store).run(name: "life.open_screen", arguments: ToolRunner.json([
                "screen": screen.rawValue, "routine": routine.name, "day": "yesterday"
            ]))
            #expect(outcome.ok && outcome.blocks.isEmpty)
            #expect(requests.count == 1 && requests.first?.screen == screen)
            #expect((try object(outcome.output)["opened"] as? String)?.isEmpty == false)
            switch screen {
            case .scan_barcode: #expect(store.ui.showCaptureSheet && store.ui.captureMode == .scan)
            case .photo_label, .photo_plate: #expect(store.ui.showCaptureSheet && store.ui.captureMode == .photo)
            case .search_food: #expect(store.ui.showCaptureSheet && store.ui.captureMode == .search)
            case .weigh_in: #expect(store.ui.showCaptureSheet && store.ui.captureMode == .type)
            case .start_workout: #expect(store.training.active?.name == routine.name)
            case .today: #expect(destinations == [.today])
            case .food_day: #expect(destinations == [.page(PageLinkSpec(page: .food_day, day: store.clock.key(-1)))])
            case .exercise_library: #expect(destinations == [.page(PageLinkSpec(page: .exercise_library))])
            case .training_history: #expect(destinations == [.page(PageLinkSpec(page: .training_history))])
            case .sleep_recovery: #expect(destinations == [.page(PageLinkSpec(page: .sleep))])
            case .body: #expect(destinations == [.page(PageLinkSpec(page: .body))])
            case .peptides: #expect(destinations == [.peptides])
            case .supplements: #expect(destinations == [.page(PageLinkSpec(page: .supplements))])
            case .plan: #expect(destinations == [.plan])
            case .check_in: #expect(destinations == [.checkIn])
            case .settings: #expect(store.ui.showSettings)
            case .history: #expect(destinations == [.history])
            case .goals: #expect(destinations == [.goals])
            case .groceries: #expect(destinations == [.groceries])
            }
        }
    }

    @Test func unavailableAndInvalidNavigationDoNotClaimSuccess() throws {
        let store = store()
        let runner = ToolRunner(store: store)
        #expect(!runner.run(name: "open_screen", arguments: #"{"screen":"today"}"#).ok)
        var called = false
        store.chat.openScreen = { _ in called = true; return "Opened" }
        defer { store.chat.openScreen = nil }
        let result = ToolRunner(store: store).run(name: "open_screen", arguments: #"{"screen":"food_day","day":"not a day"}"#)
        #expect(!result.ok && !called)
        #expect(!ToolRunner(store: store).run(name: "open_screen", arguments: #"{"screen":"delete_data"}"#).ok)
    }

    @Test func unmatchedFoodSearchProposeApproveCreatesPrerequisiteThenIntake() async throws {
        let store = store()
        store.food.entries = []
        let chat = engine(store, rounds: [
            [("propose_log", ["text": "Mountain Dew Zero Sugar 355 mL"])],
            [("find_food", ["query": "Mountain Dew Zero Sugar"])],
            [("propose_log", ["items": [["name": "Mountain Dew Zero Sugar", "amount_g_or_ml": 355,
                                         "source": "search", "candidate_id": "candidate-1"]]])]
        ])
        chat.guardrails.set(.food, .tell)
        chat.send("Can you log my 355 mL Mountain Dew Zero Sugar?")
        try await settled(chat)
        let message = try #require(chat.current?.messages.last)
        #expect(message.status == .complete)
        #expect(message.activity.first?.ok == false)
        let proposal = try #require(message.blocks.compactMap(\.proposal).first)
        #expect(proposal.status == .pending && !proposal.autoSave)
        #expect(store.food.entries.isEmpty)
        chat.approve(proposal.id)
        let entry = try #require(store.food.entries.last)
        let commands = LiveCommands.build(.food(entry))
        #expect(commands.map(\.resource) == ["foods", "intakes"])
        let food = commands[0], intake = commands[1]
        #expect(food.payload["name"].string == "Mountain Dew Zero Sugar")
        #expect(food.payload["verification_status"].string == "source_documented")
        #expect(food.payload["provider"].string == "off")
        #expect(food.payload["basis_quantity"].number == 355 && food.payload["basis_unit"].string == "mL")
        #expect(intake.payload["components"].array.first?["quantity"].number == 355)
        #expect(intake.payload["components"].array.first?["unit"].string == "mL")
        #expect(intake.payload["components"].array.first?["id"].string == LiveCommands.uuid5(food.request_id + ":foods"))
        #expect(!intake.payload["estimate_confirmed"].bool)
        let restored = try JSONDecoder().decode(FoodEntry.self, from: JSONEncoder().encode(entry))
        #expect(LiveCommands.build(.food(restored))[0].payload == food.payload)
    }

    @Test func ambiguousPantryFoodRoutesThroughCoachBeforeProposingAnything() async throws {
        let store = store()
        store.groceries = .init(pantry: [
            .init(id: "vanilla", name: "Oikos Pro Vanilla Yogurt", remaining: 2, unit: "each", packSize: "16 × 100 g"),
            .init(id: "used-up", name: "Oikos Pro Peach Yogurt", remaining: 0)
        ], orders: [
            .init(id: "receipt", orderID: "receipt", date: store.todayKey, status: "delivered", lines: [
                .init(item: .init(name: "Oikos Pro Vanilla Yogurt"), category: "food", packSize: "16 x 100 g"),
                .init(item: .init(name: "Oikos Pro Strawberry Yogurt"), category: "food", packSize: "4 x 100 g")
            ])
        ])
        let question = "Which did you eat, the vanilla or strawberry Oikos Pro?"
        let chat = engine(store, rounds: [[
            ("match_pantry_food", ["query": "Oikos Pro yogurt"]),
            ("propose_log", ["text": "1 Oikos Pro yogurt"])
        ]], reply: question)
        let demo = try #require(chat.demoTransport as? DemoTransport)
        let before = store.food.entries
        chat.send("1 Oikos Pro yogurt")
        try await settled(chat)
        #expect(chat.current?.messages.last?.text == question && chat.current?.messages.last?.blocks.isEmpty == true)
        #expect(chat.current?.messages.last?.activity.last?.ok == false)
        #expect(store.food.entries == before)

        let input = try #require(demo.requests.last?["input"] as? [[String: Any]])
        let output = try #require(input.first(where: { $0["type"] as? String == "function_call_output" })?["output"] as? String)
        let result = try object(output)
        let matches = try #require(result["matches"] as? [[String: Any]])
        #expect(result["needs_clarification"] as? Bool == true)
        #expect(matches.compactMap { $0["source"] as? String } == ["pantry", "recent_order"])
        #expect(matches.compactMap { $0["pack_size"] as? String } == ["16 × 100 g", "4 x 100 g"])
        let runner = ToolRunner(store: store)
        let narrowed = runner.run(name: "match_pantry_food", arguments: #"{"query":"Vanilla Oikos Pro"}"#)
        let sized = runner.run(name: "match_pantry_food", arguments: #"{"query":"Oikos Pro yogurt","pack_size":"4 × 100 g"}"#)
        let summary = runner.run(name: "get_groceries", arguments: "{}")
        #expect(try object(narrowed.output)["needs_clarification"] as? Bool == false)
        let sizedMatches = try #require(try object(sized.output)["matches"] as? [[String: Any]])
        #expect(sizedMatches.compactMap { $0["name"] as? String } == ["Oikos Pro Strawberry Yogurt"])
        #expect(try (object(summary.output)["pantry"] as? [[String: Any]])?.first?["pack_size"] as? String == "16 × 100 g")
    }

    @Test func savedFoodCorrectionRequiresApprovalKeepsOtherItemsAndSupportsUndo() async throws {
        let store = store()
        let toast = FoodItem(try #require(FoodLibrary.food("sourdough")), qty: 1)
        let eggs = FoodItem(try #require(FoodLibrary.food("egg")), qty: 2)
        let day = store.clock.key(-1)
        let time = try #require(Clock.date(fromKey: day))
        let meal = FoodEntry(serverID: "saved-intake", revision: 3, day: day, meal: .lunch, time: time,
                             items: [eggs, toast], title: "Lunch")
        store.food.entries = [meal]
        let diary = ToolRunner(store: store).run(name: "get_food_diary", arguments: #"{"day":"yesterday"}"#)
        let diaryEntry = try #require((try object(diary.output)["entries"] as? [[String: Any]])?.first)
        let diaryItems = try #require(diaryEntry["items"] as? [[String: Any]])
        let correctedItemID = try #require(diaryItems.first?["item_id"] as? String)
        let chat = engine(store, rounds: [
            [("find_food", ["query": "Mountain Dew Zero Sugar"])],
            [("propose_replace_food", ["entry_id": meal.id.uuidString, "item_id": correctedItemID,
                                      "items": [["name": "Mountain Dew Zero Sugar", "amount_g_or_ml": 355,
                                                 "source": "search", "candidate_id": "candidate-1"]]])]
        ])
        chat.guardrails.set(.food, .tell)
        chat.send("Correct yesterday’s lunch. Replace the eggs with a 355 mL Mountain Dew Zero Sugar.")
        try await settled(chat)
        let proposal = try #require(chat.current?.messages.last?.blocks.first?.proposal)
        #expect(proposal.kind == .replaceFood && proposal.status == .pending && !proposal.autoSave)
        #expect(store.food.entries == [meal])
        chat.approve(proposal.id)
        let updated = try #require(store.food.entries.first)
        #expect(store.food.entries.count == 1 && updated.id == meal.id && updated.time == meal.time)
        #expect(updated.day == day && updated.meal == .lunch && updated.title == "Lunch")
        #expect(updated.items.first?.name == "Mountain Dew Zero Sugar" && updated.items.last == toast)
        chat.undo(proposal.id)
        #expect(store.food.entries == [meal])

        let liveStore = AppStore(usesLiveData: true, persists: false)
        liveStore.food.entries = [meal]
        let edit = try ActionRegistry(store: liveStore).perform(proposal.payload)
        let commands = LiveCommands.build(try #require(edit.writes.first))
        #expect(commands.first?.payload["name"].string == "Mountain Dew Zero Sugar")
        #expect(commands.last?.resource == "intakes")
        #expect(commands.last?.correction?["id"].string == "saved-intake")
        #expect(commands.last?.correction?["expected_revision"].number == 3)

        var concurrentEdit = meal
        concurrentEdit.items[0] = eggs.with(qty: 1)
        store.food.entries = [concurrentEdit]
        #expect(throws: ActionRegistry.Failure.self) { try chat.registry.perform(proposal.payload) }
        #expect(store.food.entries == [concurrentEdit])
    }

    @Test func estimateIsAmberAndWaitsForApproveEvenWithTellGuardrail() async throws {
        let store = store()
        store.food.entries = []
        let chat = engine(store, rounds: [[("propose_log", ["items": [[
            "name": "Mountain Dew Zero Sugar", "amount": "155 mL", "confidence": "medium",
            "estimate": ["kcal": 0, "protein_g": 0, "carbs_g": 0, "fat_g": 0]
        ]]])]])
        chat.guardrails.set(.food, .tell)
        chat.send("Can you log 155 mL as an estimate?")
        try await settled(chat)
        let proposal = try #require(chat.current?.messages.last?.blocks.first?.proposal)
        #expect(proposal.status == .pending && !proposal.autoSave)
        #expect(proposal.lines.first?.badge == "Estimate")
        #expect(store.food.entries.isEmpty)
        guard case .log(let log) = proposal.payload else { Issue.record("Expected food proposal"); return }
        #expect(log.foods.first?.source.badge.0 == .estimate)
        #expect(proposal.payload.grAlwaysAsks)
        chat.approve(proposal.id)
        let commands = LiveCommands.build(.food(try #require(store.food.entries.last)))
        #expect(commands.map(\.resource) == ["foods", "intakes"])
        #expect(commands[0].payload["verification_status"].string == "estimate")
        #expect(commands[0].payload["estimate_confidence"].string == "medium")
        #expect(commands[1].payload["estimate_confirmed"].bool)
        chat.undo(proposal.id)
        #expect(store.food.entries.isEmpty)
    }

    @Test func searchFiltersIncompleteCandidatesAndPreservesSourceBasis() throws {
        let store = store()
        let runner = ToolRunner(store: store)
        let before = store.food.entries
        let row: JSONValue = .object(["name": .string("Drink"), "brand": .string("Brand"), "basis_g": .number(100),
            "provider": .string("usda"), "uncertain": .bool(true), "source_indexed_at": .number(123),
            "nutrients": .object(["kcal": .number(40), "protein_g": .number(1), "carbs_g": .number(9), "fat_g": .number(0)])])
        let candidate = try #require(CoachFoodCandidate(id: "known", row: row))
        #expect(CoachFoodCandidate(id: "bad", row: .object(["name": .string("Missing nutrients")])) == nil)
        #expect(candidate.payload["basis_unit"].string == "g")
        #expect(candidate.payload["source_indexed_at"] == .null)
        runner.foodCandidates[candidate.id] = candidate
        let item = try #require(runner.explicitFoods([["name": "Drink", "source": "search", "candidate_id": "known", "amount_g_or_ml": 250]]).first)
        #expect(item.kcal == 100 && item.protein == 2.5 && item.carbs == 22.5)
        #expect(item.amount == "250 g")
        #expect(!runner.run(name: "propose_log", arguments: #"{"items":[{"name":"Drink","source":"search","candidate_id":"fabricated","amount_g_or_ml":250}]}"#).ok)
        #expect(!runner.run(name: "propose_log", arguments: #"{"items":[{"name":"Drink","source":"search","candidate_id":"known","amount_g_or_ml":true}]}"#).ok)
        #expect(store.food.entries == before)
    }

    @Test func emptyTurnAndToolFailureBecomeRetryableErrors() async throws {
        let scenarios: [[[(String, [String: Any])]]] = [[], [[("propose_log", ["text": "Unknown Mountain Dew Zero Sugar"])]]]
        for rounds in scenarios {
            let store = store()
            let chat = engine(store, rounds: rounds)
            let question = "Can you log my drink?"
            chat.send(question)
            try await settled(chat)
            let reply = try #require(chat.current?.messages.last)
            #expect(reply.status == .error && reply.text == ChatEngine.emptyReplyText && reply.blocks.isEmpty)
            let retry = DemoTransport(script: .init(rounds: [], reply: "Please confirm the drink size."))
            chat.demoTransport = retry
            chat.retry(reply.id)
            try await settled(chat)
            #expect(chat.current?.messages.suffix(2).first?.text == question)
            #expect(chat.current?.messages.last?.status == .complete)
            #expect(chat.current?.messages.last?.text == "Please confirm the drink size.")
            #expect(retry.requests.count == 1)
        }
    }

    @Test func goalsReadKnownStoreAndRenderThroughCatalog() throws {
        let store = store()
        store.food.targets = .init(kcal: 2200, protein: 180, proteinFloor: 150, carbs: 0, fat: 70)
        store.food.targetsSource = "workbook"
        store.care.commandments = ["Stretch 10 minutes."]
        store.care.done[store.todayKey] = [0]
        store.food.entries = [FoodEntry(day: store.todayKey, meal: .snack, time: store.now.addingTimeInterval(-1),
            items: [FoodItem(name: "Known meal", amount: "one portion", kcal: 550, protein: 45, carbs: 60, fat: 15, source: .estimate)])]
        let goals = GoalsSnapshot(store: store)
        #expect(goals.source == "from your workbook" && goals.proteinFloor == 150)
        #expect(goals.targets.map(\.metric) == [.calories, .protein, .fat])
        #expect(goals.targets.map(\.target) == [2200, 180, 70])
        #expect(goals.targets.map(\.value) == [550, 45, 15])
        #expect(goals.weightTrend == store.weightAverage())
        #expect(goals.plan.count == store.lbTrackedPlan.count)
        #expect(goals.plan.allSatisfy { $0.met })
        store.food.targetsSource = "app"
        #expect(GoalsSnapshot(store: store).source == "set in Life")
        let result = ToolRunner(store: store).run(name: "show_goals", arguments: "{}")
        #expect(result.ok && result.blocks == [.goals(GoalsSpec())])
        let block = try #require(result.blocks.first)
        #expect(try JSONDecoder().decode(BlockSpec.self, from: JSONEncoder().encode(block)) == block)
        let renderer = ImageRenderer(content: BlockView(block: block).environment(store).frame(width: 390))
        #expect(renderer.uiImage != nil)
    }

    @Test func chartKeepsTodayWhenChangingRangeAndRestoringControls() async throws {
        let store = store()
        let chat = engine(store, rounds: [[("show_chart", ["metric": "protein", "range_days": 1, "compare": "target", "highlight": "latest"])]])
        chat.send("Show today's protein chart")
        try await settled(chat)
        guard case .chart(let original) = try #require(chat.current?.messages.last?.blocks.first) else {
            Issue.record("Expected chart"); return
        }
        let id = try #require(original.controlID)
        #expect(original.rangeOptions == [1, 7, 30, 90])
        #expect(chat.updateChartControls(ChartControls(days: 7, compare: .target, metric: .protein), for: original))
        let message = try #require(chat.current?.messages.last)
        let restored = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        guard case .chart(let spec) = try #require(restored.blocks.first) else { Issue.record("Lost chart"); return }
        #expect(spec.rangeOptions == [1, 7, 30, 90])
        #expect(spec.effectiveSpec(overrides: restored.chartControls?[id]).days == 7)
        #expect(chat.updateChartControls(ChartControls(spec: spec), for: spec))
        #expect(spec.effectiveSpec(overrides: chat.chartControls(for: id)).days == 1)
        #expect(ChartSpec(metric: .protein, days: 14).rangeOptions == [14, 7, 30, 90])
    }
}

struct CoachWebSearchTests {
    @Test func refusalsAreRecognisedAndSearchItemsArentReplayed() throws {
        #expect(ChatEngine.isWebSearchRefusal(.api(status: 400, code: nil, message: "Tool type 'web_search' is not supported")))
        #expect(!ChatEngine.isWebSearchRefusal(.api(status: 400, code: nil, message: "namespace required")))
        let search = try JSONSerialization.data(withJSONObject: ["type": "web_search_call", "id": "ws_1", "status": "completed"])
        let message = try JSONSerialization.data(withJSONObject: ["type": "message", "id": "m_1", "role": "assistant", "content": []])
        let replay = ResponsesRequest.replayItems([search, message])
        #expect(replay.count == 1 && replay[0]["type"] as? String == "message")
    }
}
