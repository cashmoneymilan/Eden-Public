import Foundation
import Testing
@testable import RelayMockups

/// the user, 12 Oct: "the today card doesn't work… it's not connected to when I take my supplements". His plan lists
/// each supplement as a tap item that ignored his supplement ticks, and Bedtime ones were placed at 8 AM.
@MainActor @Suite(.serialized)
struct SupplementTimesTests {
    private func date(_ day: String = "2026-10-12", _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Clock.date(fromKey: day)!)!
    }
    private func at(_ hour: Int, _ minute: Int = 0) -> Date { date("2026-10-12", hour, minute) }
    private let b12 = Supplement(id: "B12", name: "Webber Naturals B12 gummy", dose: "1 gummy", timing: "Morning", aliases: ["b12"])
    private let mag = Supplement(id: "MAG", name: "Webber Naturals magnesium bisglycinate", dose: "1 capsule", timing: "Bedtime", aliases: ["magnesium"])
    private func store(hour: Int = 12) -> AppStore {
        let now = at(hour)
        let s = AppStore(usesLiveData: true, persists: false, liveStore: nil, clock: Clock(realNow: { now }))
        s.clock.pretend = .now
        s.care.supplements = [b12, mag]; s.care.doses = []; s.care.done = [:]; s.food.entries = []
        s.care.commandments = ["Jamieson melatonin fast-dissolving", b12.name, mag.name]
        s.care.planItemIDs = [nil, nil, nil]
        return s
    }
    private func dose(_ id: String, _ day: String, _ hour: Int, _ minute: Int = 0) -> SupplementDose {
        .init(supplementID: id, day: day, time: date(day, hour, minute), dose: "")
    }

    @Test func slotsUnderstandHisWords() {
        #expect(SupplementClock.slot("Bedtime") == .bedtime && SupplementClock.slot("At or before bedtime") == .bedtime)
        #expect(SupplementClock.slot("Morning") == .morning && SupplementClock.slot("Midday") == .midday)
        #expect(SupplementClock.slot("With dinner") == .evening && SupplementClock.slot("") == .anytime)
    }

    @Test func bedtimeIsWindDownNotEightAM() {
        let sc = SupplementClock(windDown: 22 * 60 + 15)
        #expect(sc.usual(mag, doses: [], now: at(12)) == 22 * 60 + 15)
        #expect(sc.nudge(mag, doses: [], now: at(12)) == 22 * 60 + 15)
        #expect(sc.usual(b12, doses: [], now: at(12)) == 8 * 60 && sc.nudge(b12, doses: [], now: at(12)) == 10 * 60)
        let none = Supplement(id: "x", name: "X", dose: "", timing: "", aliases: [])
        #expect(sc.usual(none, doses: [], now: at(12)) == nil && sc.nudge(none, doses: [], now: at(12)) == 20 * 60)
    }

    @Test func hisOwnTicksWinOnceThereAreThree() {
        let sc = SupplementClock()
        var doses = [dose("B12", "2026-10-09", 16, 40), dose("B12", "2026-10-10", 17, 0)]
        #expect(sc.usual(b12, doses: doses, now: at(12)) == 8 * 60)
        doses.append(dose("B12", "2026-10-11", 16, 50))
        #expect(sc.usual(b12, doses: doses, now: at(12)) == 16 * 60 + 50)
        // Today's tick and ticks older than three weeks don't count; a 00:30 tick is late the night before.
        #expect(sc.learned("B12", doses: [dose("B12", "2026-10-12", 9)] + doses.prefix(2), now: at(12)) == nil)
        let late = [dose("MAG", "2026-10-09", 23, 30), dose("MAG", "2026-10-10", 0, 30), dose("MAG", "2026-10-11", 0, 45)]
        #expect(sc.learned("MAG", doses: late, now: at(12)) == 23 * 60 + 45)
    }

    @Test func planItemTicksFromTheSupplementLog() throws {
        let s = store(hour: 16)
        #expect(s.care.planSupplement("Jamieson melatonin fast-dissolving") == nil)
        let i = 1
        #expect(s.lbPlanStatus(i).met == false && s.lbPlanStatus(i).supplementID == "B12")
        // Ticked on the Supplements page (or by Coach): the plan row ticks itself with the time.
        let applied = try s.chat.registry.perform(.logDose(supplementID: "B12", dose: nil))
        let status = s.lbPlanStatus(i)
        #expect(status.met && status.tag == "taken \(Clock.time(s.now))" && status.symbol == "pills")
        #expect(s.lbPlanDay(i, key: s.todayKey).met == true)
        applied.undo()
        #expect(!s.lbPlanStatus(i).met)
    }

    @Test func tickingThePlanRowLogsTheDose() throws {
        let s = store(hour: 16)
        let tick = try s.chat.registry.perform(.tickPlan(index: 2, on: true))
        #expect(s.care.taken("MAG", on: s.todayKey) != nil && s.care.done.isEmpty)
        #expect(OpenItems.compute(store: s, now: at(23)).first { $0.kind == .supplements }?.title.contains("magnesium") != true)
        tick.undo()
        #expect(s.care.taken("MAG", on: s.todayKey) == nil)
        _ = try s.chat.registry.perform(.tickPlan(index: 2, on: true))
        _ = try s.chat.registry.perform(.tickPlan(index: 2, on: false))
        #expect(s.care.taken("MAG", on: s.todayKey) == nil)
    }

    @Test func oneReminderCombinesAllUntakenSupplementsAtTheEarliestTime() throws {
        let now = at(9)
        let snapshot = CareReminderSnapshot(enabled: true, supplements: [b12, mag],
                                            supplementNudges: ["B12": 10 * 60, "MAG": 22 * 60 + 15])
        let planned = CareReminders.plan(snapshot, now: now)
        #expect(planned.map(\.id) == ["care.supps.2026-10-12.600", "care.supps.2026-10-13.600"])
        #expect(planned.first?.body == "Not ticked yet: Webber Naturals B12 gummy, Webber Naturals magnesium bisglycinate")
        let later = CareReminders.plan(snapshot, now: at(11))
        #expect(later.map(\.id) == ["care.supps.2026-10-12.1335", "care.supps.2026-10-13.600"])
        var learning = NotifyLearning()
        let morning = try #require(planned.first)
        learning.delivered(morning.id, at: morning.fireDate)
        #expect(NotificationBudget.select(later, learning: learning, calendar: .current).map(\.id) == ["care.supps.2026-10-13.600"])
    }
}
