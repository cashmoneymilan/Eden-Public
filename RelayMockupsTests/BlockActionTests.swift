import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor
struct BlockActionTests {
    private func foodState(_ store: AppStore) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(store.food.data)
    }
    private var food: [String: Any] {
        ["label": "Log Core Power", "kind": "log_food", "items": [["name": "Core Power Elite shake", "amount": 1]]]
    }
    private func args(_ actions: Any) -> [String: Any] {
        ["metric": "protein", "range_days": 7, "compare": "target", "highlight": "latest", "actions": actions]
    }
    private func object(_ output: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
    }
    private func setup(_ actions: [[String: Any]]? = nil) async throws -> (AppStore, ChatEngine, BlockSpec) {
        let store = AppStore(usesLiveData: false, persists: false)
        store.seed()
        let chat = ChatEngine(store: store, fileURL: nil)
        for area in GRArea.allCases { chat.guardrails.set(area, .ask) }
        chat.demoTransport = DemoTransport(script: .init(rounds: [[("show_chart", args(actions ?? [food]))]], reply: "Your protein today."))
        chat.send("Show my protein today")
        while chat.busy { try await Task.sleep(for: .milliseconds(10)) }
        return (store, chat, try #require(chat.current?.messages.last?.blocks.first))
    }

    @Test func invalidSuggestionsAreDroppedWithoutLosingBlock() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let runner = ToolRunner(store: store)
        let invalid: [Any] = [
            ["label": "Unknown", "kind": "delete_everything"],
            ["label": "Bad food", "kind": "log_food", "items": [["name": "moon cheese", "amount": 1]]],
            ["label": "Bad amount", "kind": "log_food", "items": [["name": "Core Power Elite shake", "amount": true]]],
            ["label": "Zero", "kind": "log_food", "items": [["name": "Core Power Elite shake", "amount": 0]]],
            ["label": "Negative", "kind": "log_food", "items": [["name": "Core Power Elite shake", "amount": -1]]],
            ["label": "Dose", "kind": "log_supplement", "name": "Unknown"],
            ["label": "Start", "kind": "start_workout", "routine": "Unknown"],
            ["label": "Tick", "kind": "tick_plan", "item": "Unknown"],
            ["label": " ", "kind": "start_workout", "routine": "Upper A"],
            ["label": "Extra", "kind": "log_food", "items": [["name": "Core Power Elite shake", "amount": 1]], "kcal": 1],
            "not an object"
        ]
        let outcome = runner.run(name: "show_chart", arguments: ToolRunner.json(args(invalid + [food])))
        #expect(outcome.ok && outcome.blocks.count == 1)
        #expect(outcome.blocks.first?.actions.count == 1)
        #expect(try (object(outcome.output)["corrections"] as? [String])?.count == invalid.count)
        let wrongType = runner.run(name: "show_chart", arguments: ToolRunner.json(args("bad")))
        #expect(wrongType.ok && wrongType.blocks.first?.actions.isEmpty == true)
        #expect(try (object(wrongType.output)["corrections"] as? [String])?.isEmpty == false)
        let overflow = runner.run(name: "show_chart", arguments: ToolRunner.json(args([food, food, food])))
        #expect(overflow.blocks.first?.actions.count == 2)
        #expect(try (object(overflow.output)["corrections"] as? [String])?.count == 1)
        #expect(store.activity.entries.isEmpty)
    }

    @Test func tapWaitsApproveLogsAndUndoRestores() async throws {
        let (store, chat, block) = try await setup()
        // The supplied mockup's real library item adds 42 g to a 98 g diary.
        let shake = try #require(FoodLibrary.byID["corepower"])
        let yogurt = try #require(FoodLibrary.byID["oikos"])
        store.food.entries = [FoodEntry(day: store.todayKey, meal: .snack, time: store.now.addingTimeInterval(-1),
                                        items: [FoodItem(shake, qty: 2), FoodItem(yogurt, qty: 0.7)])]
        let before = try foodState(store)
        let protein = try #require(store.metricValue(.protein, on: store.todayKey)?.value)
        #expect(protein == 98)
        let action = try #require(block.actions.first)
        let id = try #require(chat.proposeBlockAction(action))
        #expect(chat.proposal(for: action)?.status == .pending)
        #expect(try foodState(store) == before)
        #expect(store.activity.entries.isEmpty)
        #expect(chat.proposeBlockAction(action) == id)
        #expect(chat.current?.messages.last?.blocks.count == 2)
        #expect(chat.current?.messages.last?.blocks[1].proposal?.id == id)
        chat.approve(id)
        #expect(chat.proposal(for: action)?.status == .applied)
        #expect(store.metricValue(.protein, on: store.todayKey)?.value == 140)
        #expect(store.food.entries.contains { $0.items.count == 1 && $0.items.first?.foodID == "corepower" && $0.items.first?.protein == 42 })
        let activity = try #require(store.activity.entries.first)
        #expect(activity.source == .you && store.activity.canUndo(activity.id))
        #expect(chat.canUndo(id))
        chat.approve(id)
        #expect(store.activity.entries.count == 1)
        chat.undo(id)
        #expect(try foodState(store) == before)
        #expect(chat.proposal(for: action)?.status == .undone)
        #expect(store.activity.entries.first?.undone == true)
    }

    @Test func offHidesAndRejectsTapsAndPendingApproval() async throws {
        let (store, chat, block) = try await setup()
        let action = try #require(block.actions.first)
        let before = try foodState(store)
        let id = try #require(chat.proposeBlockAction(action))
        chat.guardrails.set(.food, .off)
        #expect(chat.visibleBlockActions(block.actions).isEmpty)
        #expect(chat.proposeBlockAction(action) == nil)
        chat.approve(id)
        #expect(chat.proposal(for: action)?.status == .pending)
        #expect(try foodState(store) == before && store.activity.entries.isEmpty)
    }

    @Test func tellAppliesImmediatelyWithSharedActivityUndo() async throws {
        let (store, chat, block) = try await setup()
        let action = try #require(block.actions.first)
        let before = try foodState(store)
        chat.guardrails.set(.food, .tell)
        let id = try #require(chat.proposeBlockAction(action))
        #expect(chat.proposal(for: action)?.status == .applied)
        #expect(try foodState(store) != before)
        #expect(chat.canUndo(id))
        let activity = try #require(store.activity.entries.first)
        #expect(activity.source == .you)
        #expect(store.activity.undo(activity.id))
        #expect(try foodState(store) == before)
        #expect(!chat.canUndo(id))
    }

    @Test func allSupportedKindsRespectTheirAreasAndUndo() async throws {
        let seed = AppStore(usesLiveData: false, persists: false)
        let supplement = try #require(seed.care.supplements.first)
        let routine = try #require(seed.training.routines.first)
        let item = try #require(seed.care.commandments.first)
        let cases: [(GRArea, [String: Any])] = [
            (.plan, ["label": "Log dose", "kind": "log_supplement", "name": supplement.name]),
            (.workouts, ["label": "Start", "kind": "start_workout", "routine": routine.name]),
            (.plan, ["label": "Tick", "kind": "tick_plan", "item": item])
        ]
        for (area, suggestion) in cases {
            let (store, chat, block) = try await setup([suggestion])
            let action = try #require(block.actions.first)
            let doses = store.care.doses, done = store.care.done, active = store.training.active
            chat.guardrails.set(area, .off)
            #expect(chat.visibleBlockActions(block.actions).isEmpty)
            chat.guardrails.set(area, .tell)
            let id = try #require(chat.proposeBlockAction(action))
            #expect(chat.proposal(for: action)?.status == .applied)
            switch action.action {
            case .log: #expect(store.care.doses.count == doses.count + 1)
            case .workout: #expect(store.training.active?.name == routine.name)
            case .tickPlan(let index, _): #expect(store.care.isDone(index, on: store.todayKey))
            default: Issue.record("Unexpected action")
            }
            #expect(store.activity.entries.first?.source == .you)
            chat.undo(id)
            #expect(store.care.doses == doses && store.care.done == done && store.training.active == active)
        }
    }

    @Test func stalePlanCannotTickAnotherItem() async throws {
        let seed = AppStore(usesLiveData: false, persists: false)
        let item = try #require(seed.care.commandments.first)
        let (store, chat, block) = try await setup([["label": "Tick item", "kind": "tick_plan", "item": item]])
        let action = try #require(block.actions.first)
        let id = try #require(chat.proposeBlockAction(action))
        store.care.commandments[0] = "A different plan item"
        chat.approve(id)
        #expect(chat.proposal(for: action)?.status == .failed)
        #expect(chat.proposeBlockAction(action) == nil)
        #expect(store.activity.entries.isEmpty)
    }

    @Test func twoActionsStayUnderTheirBlock() async throws {
        let (store, chat, block) = try await setup([food, food])
        defer { withExtendedLifetime(store) {} }
        let first = try #require(chat.proposeBlockAction(block.actions[0]))
        let second = try #require(chat.proposeBlockAction(block.actions[1]))
        let blocks = try #require(chat.current?.messages.last?.blocks)
        #expect(blocks.count == 3)
        #expect(blocks[0].actions == block.actions)
        #expect(blocks[1].proposal?.id == first && blocks[2].proposal?.id == second)
    }

    @Test func everyBlockCarriesActionsAndLegacySpecsStillDecode() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        for entry in BlockCatalog.entries {
            var args = entry.example
            args["actions"] = [food]
            let result = ToolRunner(store: store).run(name: entry.name, arguments: ToolRunner.json(args))
            let block = try #require(result.blocks.first)
            #expect(block.actions.count == 1)
            #expect(try JSONDecoder().decode(BlockSpec.self, from: JSONEncoder().encode(block)) == block)
            let renderer = ImageRenderer(content: BlockView(block: block).environment(store).frame(width: 350))
            #expect(renderer.uiImage != nil)
            let legacy = try BlockCatalog.validate(name: entry.name, args: entry.example, runner: ToolRunner(store: store)).get()
            #expect(try JSONDecoder().decode(BlockSpec.self, from: JSONEncoder().encode(legacy)).actions.isEmpty)
        }
    }

    @Test func declineDoesNotWriteAndConsequentialActionsAlwaysAsk() async throws {
        let (store, chat, block) = try await setup()
        let action = try #require(block.actions.first)
        let before = try foodState(store)
        let id = try #require(chat.proposeBlockAction(action))
        chat.decline(id)
        #expect(chat.proposal(for: action)?.status == .declined)
        #expect(try foodState(store) == before && store.activity.entries.isEmpty)
        let target = Proposal(kind: .target, title: "Change targets", payload: .target(.init(old: store.food.targets, new: store.food.targets)))
        chat.guardrails.set(.workouts, .tell)
        let discard = Proposal(kind: .workout, title: "Discard", payload: .workout(.init(action: .discard, routine: "Upper A", percent: 0)))
        for proposal in [target, discard] {
            let outcome = chat.guarded(ToolOutcome(output: "{}", ok: true, blocks: [.proposal(proposal)], label: proposal.title), source: .you)
            #expect(outcome.blocks.first?.proposal?.status == .pending)
        }
        #expect(store.activity.entries.isEmpty)
    }
}
