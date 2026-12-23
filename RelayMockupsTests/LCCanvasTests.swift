import Foundation
import Testing
@testable import RelayMockups

// Life Canvas: the composer's ordering for each moment, and answers that replace by name instead of stacking.

@MainActor
struct LCComposerTests {
    @Test func morningLeadsWithTheBriefThenAnswersThenPlan() {
        let p = LCComposer.compose(LCInput(hour: 7, minute: 40, hasBodyToday: true, mealsToday: 2))
        #expect(p.moment == .morning)
        #expect(p.names == ["brief", "answers", "plan", "body-pair", "meals"])
    }

    @Test func morningLeavesOutWhatHasNoData() {
        let p = LCComposer.compose(LCInput(hour: 6, hasBodyToday: false, mealsToday: 0))
        #expect(p.blocks == [.brief, .answers, .plan])
    }

    @Test func middayShowsProgressMealsMissedLogAndPlan() {
        let p = LCComposer.compose(LCInput(hour: 14, mealsToday: 1, missedMeal: true))
        #expect(p.moment == .midday)
        #expect(p.names == ["nutrition", "answers", "meals", "missed-log", "plan"])
        let none = LCComposer.compose(LCInput(hour: 12))
        #expect(none.blocks == [.nutrition, .answers, .plan])
    }

    @Test func aRunningWorkoutGoesOnTopWhateverTheHour() {
        for h in [7, 13, 21] {
            let p = LCComposer.compose(LCInput(hour: h, workoutActive: true, hasBodyToday: true, mealsToday: 3, hasPattern: true))
            #expect(p.moment == .gym)
            #expect(p.names == ["workout", "answers", "nutrition", "plan"])
        }
    }

    @Test func gymTimeArrangesForTheLiftBeforeItStarts() {
        #expect(LCComposer.moment(LCInput(hour: 17, nearUsualLift: true)) == .gym)
        #expect(LCComposer.moment(LCInput(hour: 17)) == .midday)
    }

    @Test func eveningIsCheckInSummaryTomorrowAndPatternWhenThereIsOne() {
        let p = LCComposer.compose(LCInput(hour: 20, minute: 35, hasPattern: true))
        #expect(p.moment == .evening)
        #expect(p.names == ["check-in", "answers", "summary", "tomorrow", "pattern"])
        #expect(!LCComposer.compose(LCInput(hour: 21)).blocks.contains(.pattern))
    }

    @Test func overrideMovesTheMomentButNotAWorkout() {
        #expect(LCComposer.moment(LCInput(hour: 13, override: .evening)) == .evening)
        #expect(LCComposer.moment(LCInput(hour: 13, workoutActive: true, override: .morning)) == .gym)
    }

    @Test func inputReadsTheSampleStore() {
        let s = AppStore(usesLiveData: false, persists: false)
        s.seed()
        let i = LCInput(store: s, skippedMeals: "")
        #expect(i.hasBodyToday)
        #expect(!i.workoutActive)
        let page = LCComposer.compose(i)
        #expect(page.blocks.contains(.answers))
        #expect(Set(page.names).count == page.names.count)
    }

    @Test func blockNamesAreStable() {
        #expect(LCBlock.allCases.map(\.name) == ["brief", "plan", "body-pair", "meals", "nutrition", "missed-log", "workout",
                                                "check-in", "summary", "tomorrow", "pattern", "answers"])
    }
}

@MainActor
struct LCAnswersTests {
    func user(_ text: String, mode: ChatMessage.Mode = .demo) -> ChatMessage { ChatMessage(role: .user, text: text, mode: mode) }
    func reply(_ text: String, _ blocks: [BlockSpec], status: ChatMessage.Status = .complete) -> ChatMessage {
        ChatMessage(role: .assistant, text: text, blocks: blocks, mode: .demo, status: status)
    }
    let strain30 = BlockSpec.chart(ChartSpec(metric: .strain, days: 30, compare: .normal))

    @Test func namesFollowMetricAndRange() {
        #expect(LCAnswers.name(strain30) == "answer:strain-30d")
        #expect(LCAnswers.name(.chart(ChartSpec(metric: .strain, days: 30, compare: .previous_period, highlight: .max))) == "answer:strain-30d")
        #expect(LCAnswers.name(.chart(ChartSpec(metric: .strain, days: 7, compare: .normal))) == "answer:strain-7d")
        #expect(LCAnswers.name(.workout(WorkoutCardSpec(routine: "Upper B"))) == "workout")
    }

    @Test func sameNameReplacesInsteadOfStacking() {
        let q1 = user("Show my strain this month"), q2 = user("Strain this month again?")
        let msgs = [q1, reply("Steady month. More text.", [strain30]),
                    q2, reply("Still steady.", [.chart(ChartSpec(metric: .strain, days: 30, compare: .previous_period, highlight: .max))])]
        let a = LCAnswers.derive(messages: msgs, pinned: [], removed: [])
        #expect(a.groups.count == 1)
        #expect(a.groups[0].id == q2.id)
        #expect(a.groups[0].line == "Still steady.")
        // The first question now points at the answer that replaced it.
        #expect(a.asked.map(\.status) == [.shown(q2.id), .shown(q2.id)])
    }

    @Test func differentNamesStackNewestFirst() {
        let q1 = user("strain"), q2 = user("sleep")
        let msgs = [q1, reply("A.", [strain30]), q2, reply("B.", [.chart(ChartSpec(metric: .sleep, days: 14, compare: .target))])]
        let a = LCAnswers.derive(messages: msgs, pinned: [], removed: [])
        #expect(a.groups.map(\.id) == [q2.id, q1.id])
    }

    @Test func pinnedStayOnTopAndKeepTheirPinWhenReplaced() {
        let q1 = user("strain"), q2 = user("sleep"), q3 = user("strain again")
        let sleep = BlockSpec.chart(ChartSpec(metric: .sleep, days: 14, compare: .target))
        var msgs = [q1, reply("A.", [strain30]), q2, reply("B.", [sleep])]
        var a = LCAnswers.derive(messages: msgs, pinned: ["answer:strain-30d"], removed: [])
        #expect(a.groups.map(\.id) == [q1.id, q2.id])
        #expect(a.groups[0].pinned)
        msgs += [q3, reply("C.", [strain30])]
        a = LCAnswers.derive(messages: msgs, pinned: ["answer:strain-30d"], removed: [])
        #expect(a.groups.map(\.id) == [q3.id, q2.id])
        #expect(a.groups[0].pinned)
    }

    @Test func removedSaysRemovedAndDoesNotBringTheOlderBack() {
        let q1 = user("strain"), q2 = user("strain again")
        let msgs = [q1, reply("A.", [strain30]), q2, reply("B.", [strain30])]
        let a = LCAnswers.derive(messages: msgs, pinned: [], removed: ["\(q2.id.uuidString):answer:strain-30d"])
        #expect(a.groups.isEmpty)
        #expect(a.asked.map(\.status) == [.removed, .removed])
    }

    @Test func workingShowsAPlaceholderAndTextOnlyAnswersStillLand() {
        let q1 = user("What's up?"), q2 = user("strain")
        let msgs = [q1, reply("This demo only answers its scripted questions.", []), q2, reply("", [], status: .streaming)]
        let a = LCAnswers.derive(messages: msgs, pinned: [], removed: [])
        #expect(a.groups.first?.working == true)
        #expect(a.groups.first?.id == q2.id)
        #expect(a.groups.last?.blocks.first?.spec == nil)
        #expect(a.groups.last?.line == "This demo only answers its scripted questions.")
        #expect(a.asked.last?.status == .working)
    }

    @Test func proposalsReadAsSaid() {
        let p = Proposal(kind: .supplement, title: "Add Magnesium", rows: [], note: nil,
                         payload: .supplement(SupplementChange(action: .add, supplementID: nil, name: "Magnesium", dose: "400 mg", timing: "Before bed")))
        let q = user("I'm adding magnesium")
        let a = LCAnswers.derive(messages: [q, reply("Ready to approve.", [.proposal(p)])], pinned: [], removed: [])
        #expect(a.groups[0].said)
        #expect(a.groups[0].origin == "From what you said")
        #expect(a.groups[0].blocks[0].name == "proposal:\(p.id.uuidString)")
    }

    @Test func lineIsTheFirstSentence() {
        #expect(LCAnswers.line(reply("Steady month. Strain averaged 10.4.", [])) == "Steady month.")
        var e = reply("", [], status: .error); e.error = "Nothing was saved."
        #expect(LCAnswers.line(e) == "Nothing was saved.")
    }
}
