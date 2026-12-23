import Foundation
import Testing
@testable import RelayMockups

// Life Next: starting a routine by saying or typing it, the check-in rows the server keeps in its note, and pins
// following the newest answer for the same chart.

@MainActor
private func freshStore() -> AppStore {
    let s = AppStore()
    s.seed()
    s.training.active = nil
    return s
}

@MainActor
struct LifeNextStartTests {
    @Test func startPhrasesFindTheRoutine() {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        engine.startsLocally = true
        #expect(engine.localStart("start upper a")?.name == "Upper A")
        #expect(engine.localStart("Start Upper A.")?.name == "Upper A")
        #expect(engine.localStart("let's start the lower b workout")?.name == "Lower B")
        #expect(engine.localStart("begin upper-b")?.name == "Upper B")
        #expect(engine.localStart("start my workout")?.name == store.training.nextRoutine?.name)
        #expect(engine.localStart("start a workout")?.name == store.training.nextRoutine?.name)
        // Questions, unknown routines and other requests go to Coach.
        #expect(engine.localStart("can we build a workout together?") == nil)
        #expect(engine.localStart("Can I start upper a workout") == nil)
        #expect(engine.localStart("start push day") == nil)
        #expect(engine.localStart("2 eggs and toast") == nil)
        // Life A keeps sending it to the model.
        engine.startsLocally = false
        #expect(engine.localStart("start upper a") == nil)
    }

    @Test func sayingStartStartsItWithoutTheModel() {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        engine.startsLocally = true
        engine.send("start upper a")
        #expect(store.training.active?.name == "Upper A")
        #expect(!engine.busy)
        let reply = engine.current!.messages.last!
        #expect(reply.mode == .local && reply.role == .assistant)
        #expect(reply.blocks == [.workout(WorkoutCardSpec(routine: "Upper A"))])
        // With a workout running, "start" isn't handled locally again.
        #expect(engine.localStart("start upper b") == nil)
    }
}

@MainActor
struct LifeNextCheckInTests {
    @Test func sleepAndStressComeBackFromTheNote() {
        let c = CheckIn(day: "2026-10-08", time: Date(), scores: [CheckScore(kind: .energy, value: 3)],
                        note: "Sleep 4/5\nStress 3/5 (work deadline)\nFelt fine")
        let u = LBCheckInBlock.unpacked(c)
        #expect(u.score(.sleep)?.value == 4)
        #expect(u.score(.stress)?.value == 3)
        #expect(u.score(.stress)?.quote == "work deadline")
        #expect(u.score(.energy)?.value == 3)
        #expect(u.note == "Felt fine")
        #expect(LBCheckInBlock.unpacked(CheckIn(day: "2026-10-08", time: Date(), scores: [], note: "Sleep 4/5")).note == nil)
        #expect(LBCheckInBlock.scoreLine("Slept 4/5 hours") == nil)
    }
}

@MainActor
struct LifeNextPinTests {
    @Test func samePinnedChartAskedAgainMovesToTheNewAnswer() {
        let chart = BlockSpec.chart(ChartSpec(metric: .protein, days: 7, compare: .target))
        let q1 = ChatMessage(role: .user, text: "protein this week", date: Date(timeIntervalSince1970: 1))
        let a1 = ChatMessage(role: .assistant, text: "Short.", blocks: [chart], date: Date(timeIntervalSince1970: 2))
        let q2 = ChatMessage(role: .user, text: "protein again", date: Date(timeIntervalSince1970: 3))
        let a2 = ChatMessage(role: .assistant, text: "Still short.", blocks: [chart], date: Date(timeIntervalSince1970: 4))
        let pinned: Set<String> = [LCAnswers.name(chart)]
        let before = LCAnswers.derive(messages: [q1, a1], pinned: pinned, removed: []).groups.filter(\.pinned)
        #expect(before.map(\.id) == [q1.id])
        let after = LCAnswers.derive(messages: [q1, a1, q2, a2], pinned: pinned, removed: []).groups.filter(\.pinned)
        #expect(after.map(\.id) == [q2.id])
    }
}
