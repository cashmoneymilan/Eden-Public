import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct OnboardingTests {
    private func store() -> AppStore {
        OBPrefs.defaults = UserDefaults(suiteName: "ob-tests-\(UUID().uuidString)")!
        return AppStore(usesLiveData: false, persists: false)
    }

    @Test func renameRoutineIsUndoableAndSurvivesAReread() throws {
        let s = store()
        let registry = s.chat.registry
        let original = try #require(s.training.routines.first)
        let applied = try registry.perform(.renameRoutine(from: original.name, to: "Push day"))
        #expect(s.training.routines.first?.name == "Push day")
        #expect(OBPrefs.routineNames[original.name] == "Push day")
        #expect(s.activity.entries.first?.summary.contains("Push day") == true)
        // A refresh re-reads routines under their server names; his name goes back on top.
        s.training.routines[0].name = original.name
        OBPrefs.applyRoutineNames(s)
        #expect(s.training.routines.first?.name == "Push day")
        applied.undo()
        #expect(s.training.routines.first?.name == original.name)
        #expect(OBPrefs.routineNames.isEmpty)
        // Names that clash, empty names and unknown routines fail without changing anything.
        let other = try #require(s.training.routines.dropFirst().first)
        #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.renameRoutine(from: original.name, to: other.name.uppercased())) }
        #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.renameRoutine(from: original.name, to: "  ")) }
        #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.renameRoutine(from: "Nope", to: "Legs")) }
        #expect(s.training.routines.first?.name == original.name)
    }

    @Test func planBackingChangesWhatTicksAndUndoes() throws {
        let s = store()
        let text = try #require(s.care.commandments.first)
        let before = s.chat.backing(for: text)
        let next: PlanBacking = before == .manual ? .steps : .manual
        let applied = try s.chat.registry.perform(.planBacking(text: text, backing: next))
        #expect(s.chat.backing(for: text) == next)
        #expect(s.lbPlanStatus(0).backing == next)
        applied.undo()
        #expect(s.chat.backing(for: text) == before)
        #expect(throws: ActionRegistry.Failure.self) { try s.chat.registry.perform(.planBacking(text: "Not a plan item", backing: .sleep)) }
    }

    @Test func untrackedItemsLeaveTodaysCountAndComeBack() throws {
        let s = store()
        let total = s.care.commandments.count
        let text = try #require(s.care.commandments.first)
        #expect(s.lbPlanTotal == total)
        let applied = try s.chat.registry.perform(.trackPlanToday(text: text, day: s.todayKey, on: false))
        #expect(s.lbPlanTotal == total - 1)
        #expect(!s.lbTrackedPlan.contains(0))
        #expect(throws: ActionRegistry.Failure.self) { try s.chat.registry.perform(.trackPlanToday(text: text, day: s.todayKey, on: false)) }
        #expect(throws: ActionRegistry.Failure.self) { try s.chat.registry.perform(.trackPlanToday(text: text, day: "2000-01-01", on: false)) }
        applied.undo()
        #expect(s.lbPlanTotal == total)
        #expect(s.activity.entries.first?.undone == true)
    }

    @Test func sampleSupplementAddStillRefusesDuplicates() throws {
        let s = store()
        let existing = try #require(s.care.supplements.first)
        #expect(throws: ActionRegistry.Failure.self) {
            try s.chat.registry.perform(.supplement(.init(action: .add, supplementID: existing.id, name: existing.name, dose: "", timing: "Morning")))
        }
    }

    @Test func showCallsDrawAnOutlineUntilTheirSpecLands() async throws {
        let s = store()
        let chat = s.chat
        let reply = UUID()
        let call = FunctionCallItem(callId: "c1", name: "show_table", namespace: nil,
                                    arguments: ToolRunner.json(["metrics": ["sleep", "hrv"], "range_days": 14]))
        chat.toolCallStarted(call, replyID: reply)
        chat.toolCallStarted(call, replyID: reply) // announced twice (stream, then loop): one outline
        let outline = try #require(chat.skeletons[reply])
        #expect(outline.count == 1)
        guard case .table(let t) = outline[0].block else { Issue.record("expected a table outline"); return }
        #expect(t.metrics == [.sleep, .hrv] && t.days == 14)
        #expect(BlockSkeleton.reading(outline) == "Reading sleep and HRV…")
        // get_* calls and invalid show_* arguments draw nothing.
        chat.toolCallStarted(FunctionCallItem(callId: "c2", name: "get_care", namespace: nil, arguments: "{}"), replyID: reply)
        chat.toolCallStarted(FunctionCallItem(callId: "c3", name: "show_chart", namespace: nil,
                                              arguments: ToolRunner.json(["metric": "mood", "range_days": 500])), replyID: reply)
        #expect(chat.skeletons[reply]?.count == 1)
        chat.toolCallResolved("c1", replyID: reply)
        #expect(chat.skeletons[reply] == nil)
    }

    @Test func toolLoopClearsOutlinesWhenTheReplyFinishes() async throws {
        let s = store()
        let chat = s.chat
        chat.resetForDemo()
        chat.demoTransport = DemoTransport(script: .init(rounds: [[("show_chart", ["metric": "sleep", "range_days": 14, "compare": "normal", "highlight": "latest"])]],
                                                         reply: "Sleep for two weeks."))
        chat.send("show my sleep")
        while chat.busy { try await Task.sleep(for: .milliseconds(20)) }
        let reply = try #require(chat.current?.messages.last)
        #expect(reply.blocks.count == 1)
        #expect(chat.skeletons.isEmpty)
    }
}
