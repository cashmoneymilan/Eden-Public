import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct StreaksTests {
    private func date(_ day: String) -> Date { Clock.date(fromKey: day)! }
    private func week(_ start: String, days: Int = 4) -> [DayKey] {
        (0..<days).map { Clock.key(Calendar.current.date(byAdding: .day, value: $0, to: date(start))!) }
    }
    @Test func mondayWeeksAndCurrentWeek() {
        let history = week("2026-09-28") + week("2026-10-05")
        let monday = Streaks.evaluate(days: history, target: 4, now: date("2026-10-12"))
        #expect(monday.weeks == 2 && monday.thisWeek == .onTrack)
        let met = Streaks.evaluate(days: history + week("2026-10-12"), target: 4, now: date("2026-10-15"))
        #expect(met.weeks == 3 && met.thisWeek == .met)
        let behind = Streaks.evaluate(days: history, target: 4, now: date("2026-10-17"))
        #expect(behind.weeks == 0 && behind.thisWeek == .behind)
        #expect(Clock.key(Streaks.weekStart(date("2026-10-11"))) == "2026-10-05")
    }
    @Test func excusedWeekNeitherAddsNorBreaks() {
        let history = week("2026-09-28")
        #expect(Streaks.evaluate(days: history, target: 4, now: date("2026-10-12")).weeks == 0)
        let result = Streaks.evaluate(days: history, target: 4, now: date("2026-10-12"), excused: ["2026-10-05"])
        #expect(result.weeks == 1 && result.canRestoreWeek == nil)
    }
    @Test func restoreHasRollingEightWeekCooldown() {
        let now = date("2026-10-12")
        #expect(Streaks.evaluate(days: [], target: 4, now: now).canRestoreWeek == "2026-10-05")
        #expect(Streaks.evaluate(days: [], target: 4, now: now, restoredAt: ["2026-08-24"]).canRestoreWeek == nil)
        #expect(Streaks.evaluate(days: [], target: 4, now: now, restoredAt: ["2026-08-17"]).canRestoreWeek == "2026-10-05")
        #expect(Streaks.evaluate(days: week("2026-10-05"), target: 4, now: now).canRestoreWeek == nil)
    }
    @Test func restoringThroughActionIsUndoableAndCannotRepeat() throws {
        let now = date("2026-10-12")
        let s = AppStore(usesLiveData: true, persists: false, liveStore: nil, clock: Clock(realNow: { now }))
        s.clock.pretend = .now; s.training.history = []
        let applied = try #require(s.chat.perform(.restoreStreakWeek("2026-10-05")))
        #expect(s.settings.excusedWeeks.contains("2026-10-05"))
        #expect(s.settings.restoredAtWeeks.contains("2026-10-12"))
        #expect(s.chat.perform(.restoreStreakWeek("2026-10-05")) == nil)
        applied.undo()
        #expect(s.settings.excusedWeeks.isEmpty && s.settings.restoredAtWeeks.isEmpty)
        #expect(Streaks.training(s).canRestoreWeek == "2026-10-05")
    }
    @Test func foodRequiresFiveDistinctDays() {
        let now = date("2026-10-12")
        let s = AppStore(usesLiveData: true, persists: false, liveStore: nil, clock: Clock(realNow: { now }))
        s.clock.pretend = .now
        let food = FoodItem(name: "Lunch", amount: "1 serving", kcal: 200, protein: 20, carbs: 20, fat: 4, source: .estimate)
        s.food.entries = week("2026-10-05", days: 5).map {
            FoodEntry(day: $0, meal: .lunch, time: date($0), items: [food])
        }
        #expect(Streaks.logging(s).weeks >= 1)
        s.food.entries = Array(repeating: s.food.entries[0], count: 5)
        #expect(Streaks.logging(s).weeks == 0)
    }
}
