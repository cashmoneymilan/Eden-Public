import Foundation
import Testing
@testable import RelayMockups

// Coach guardrails: what a propose_* call becomes under each area's mode.

@MainActor
private final class ProposeTransport: ChatTransport {
    let label = "Fake"
    let model: String? = "fake-model"
    let calls: [(String, [String: Any])]
    var outputs: [[String: Any]] = []
    var turns = 0

    init(_ calls: [(String, [String: Any])]) { self.calls = calls }

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        turns += 1
        var t = ResponseTurn()
        if turns == 1 {
            for (i, c) in calls.enumerated() {
                let item: [String: Any] = ["type": "function_call", "call_id": "c\(i)", "name": c.0, "namespace": "life",
                                           "arguments": String(decoding: try JSONSerialization.data(withJSONObject: c.1), as: UTF8.self)]
                t.consume(.outputItemDone(itemType: "function_call", item: try JSONSerialization.data(withJSONObject: item)))
            }
        } else {
            let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            outputs = (o["input"] as? [[String: Any]] ?? []).compactMap { i in
                guard i["type"] as? String == "function_call_output", let s = i["output"] as? String else { return nil }
                return (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
            }
            onDelta("Okay.")
            t.consume(.textDelta("Okay."))
        }
        t.consume(.completed(responseId: "x"))
        return t
    }
}

@MainActor
private struct Run { var store: AppStore; var engine: ChatEngine; var fake: ProposeTransport; var foodBefore: Int; var activityBefore: Set<UUID>
    /// New Eden entries (the log keeps the newest 200, so counting totals misses additions once it's full).
    var coachAdded: Int { store.activity.entries.filter { $0.source == .coach && !activityBefore.contains($0.id) }.count } }

@MainActor
private func run(_ mode: GRMode, area: GRArea = .food, _ calls: [(String, [String: Any])]) async -> Run {
    let store = AppStore()
    store.seed()
    let engine = ChatEngine(store: store, fileURL: nil)
    engine.guardrails.set(area, mode)
    let fake = ProposeTransport(calls)
    engine.demoTransport = fake
    let foodBefore = store.food.entries.count
    let activityBefore = Set(store.activity.entries.map(\.id))
    engine.send("Can you log my breakfast?")
    while engine.busy { try? await Task.sleep(for: .milliseconds(20)) }
    return Run(store: store, engine: engine, fake: fake, foodBefore: foodBefore, activityBefore: activityBefore)
}

private let eggs: [(String, [String: Any])] = [("propose_log", ["text": "2 eggs and toast", "meal": ""])]

@MainActor
struct GuardrailsTests {
    @Test func defaultsAndPersistence() {
        let d = UserDefaults(suiteName: "gr-test-\(UUID().uuidString)")!
        let g = GRSettings(defaults: d)
        #expect(g.mode(.food) == .tell && g.mode(.workouts) == .tell && g.mode(.plan) == .ask && g.mode(.checkIns) == .ask)
        g.set(.food, .off)
        #expect(GRSettings(defaults: d).mode(.food) == .off)
        #expect(GRSettings(defaults: nil).mode(.food) == .tell)
    }

    @Test func askFirstLeavesTheApproveCard() async {
        let r = await run(.ask, eggs)
        let (store, engine, fake, before) = (r.store, r.engine, r.fake, r.foodBefore)
        let p = engine.current!.messages.last!.blocks.first!.proposal!
        #expect(p.status == .pending)
        #expect(store.food.entries.count == before)
        #expect(r.coachAdded == 0)
        #expect(fake.outputs.first?["applied"] == nil)
    }

    @Test func tellMeAfterAppliesWithUndo() async {
        let r = await run(.tell, eggs)
        let (store, engine, fake, before) = (r.store, r.engine, r.fake, r.foodBefore)
        let p = engine.current!.messages.last!.blocks.first!.proposal!
        #expect(p.status == .applied)
        #expect(store.food.entries.count == before + 1)
        #expect(r.coachAdded == 1 && store.activity.entries.first?.source == .coach)
        #expect(fake.outputs.first?["ok"] as? Bool == true && fake.outputs.first?["applied"] != nil)
        #expect(engine.canUndo(p.id))
        engine.undo(p.id)
        #expect(store.food.entries.count == before)
        #expect(store.activity.entries.first?.undone == true)
    }

    @Test func offRefusesWithoutACard() async {
        let r = await run(.off, eggs)
        let (store, engine, fake, before) = (r.store, r.engine, r.fake, r.foodBefore)
        #expect(engine.current!.messages.last!.blocks.isEmpty)
        #expect(store.food.entries.count == before)
        #expect(fake.outputs.first?["ok"] as? Bool == false)
        #expect((fake.outputs.first?["error"] as? String)?.contains("You turned off Eden changes for Food logs") == true)
    }

    @Test func consequentialChangesAlwaysAsk() async {
        let r = await run(.tell, area: .plan, [("propose_plan_change", ["action": "remove", "item": "1", "new_text": ""]),
                                                               ("propose_target_change", ["kcal": 0, "protein": 200, "protein_floor": 0, "reason": ""])])
        let ps = r.engine.current!.messages.last!.blocks.compactMap(\.proposal)
        #expect(ps.count == 2 && ps.allSatisfy { $0.status == .pending })
        #expect(r.coachAdded == 0)
    }
}
