import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct NudgeTests {
    private let cal = Calendar.current

    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_791_417_600))
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    private func input(_ now: Date) -> NDSnapshot {
        NDSnapshot(day: Clock.key(now), calendar: cal, quietStart: 22 * 60 + 30, quietEnd: 7 * 60)
    }

    @Test func capSpacingAndRanking() {
        let now = date(8)
        var s = input(now)
        s.saveProblem = true
        s.recovery = 28; s.routine = "Upper B"; s.routineTime = date(10, 30)
        s.missedMeals = [(.lunch, date(13, 30)), (.dinner, date(20))]
        s.bedtimePattern = "In bed after 11, you usually sleep under 7 h."
        s.usualBedtime = date(22, 15)
        let plan = NotificationBudget.select(NDPlanner.plan(s, now: now).map(\.reminder), learning: NotifyLearning(), calendar: cal)
        #expect(plan.count == 3)
        #expect(plan.compactMap { NotificationKind(id: $0.id) } == [.nudge(.save), .nudge(.recovery), .nudge(.missedLunch)])
        #expect(zip(plan, plan.dropFirst()).allSatisfy { pair in pair.1.fireDate.timeIntervalSince(pair.0.fireDate) >= 7200 })
        #expect(!NDKind.allCases.map(\.rawValue).contains { $0.contains("step") || $0.contains("streak") || $0.contains("praise") })
    }

    @Test func quietHoursAndWorkoutSuppressesAll() {
        let now = date(19)
        var s = input(now)
        s.quietStart = 20 * 60; s.quietEnd = 8 * 60
        s.missedMeals = [(.dinner, date(21))]
        #expect(NDPlanner.plan(s, now: now).isEmpty)
        s.quietStart = 22 * 60 + 30
        #expect(NDPlanner.plan(s, now: now).count == 1)
        s.workoutActive = true
        #expect(NDPlanner.plan(s, now: now).isEmpty)
    }

    @Test func settingsSetQuietHoursRegardlessOfSleep() {
        let store = AppStore(usesLiveData: false, persists: false)
        let days = store.body.days.suffix(5).map { original in
            var day = original
            day.bedtime = store.clock.at(hour: 20, minute: 0)
            day.wake = store.clock.at(hour: 8, minute: 0)
            return day
        }
        store.body.setDays(days)
        store.settings.quietStart = 22 * 60; store.settings.quietEnd = 7 * 60
        let snapshot = NDSnapshot(store: store)
        #expect(snapshot.quietStart == 22 * 60)
        #expect(snapshot.quietEnd == 7 * 60)
    }

    @Test func aProteinDeficitNoLongerGeneratesANudge() {
        let store = AppStore(usesLiveData: false, persists: false)
        store.food.targets.proteinFloor = 200
        store.food.entries = []
        let snapshot = NDSnapshot(store: store)
        #expect(!NDPlanner.candidates(snapshot, now: store.now).contains { $0.id.hasSuffix(".protein") })
        #expect(NDKind(rawValue: "protein") == nil)
    }

    @Test func deliveredBudgetAndSpacingCountAcrossReschedules() {
        let now = date(12)
        var s = input(now)
        s.saveProblem = true
        let candidates = NDPlanner.plan(s, now: now).map(\.reminder)
        var learning = NotifyLearning()
        learning.delivered("nd.\(s.day).recovery", at: date(10))
        learning.delivered("nd.\(s.day).protein", at: date(11)) // A delivery from before the upgrade.
        #expect(NotificationBudget.select(candidates, learning: learning, calendar: cal).isEmpty)
        let later = NDPlanner.plan(s, now: date(13)).map(\.reminder)
        #expect(NotificationBudget.select(later, learning: learning, calendar: cal).count == 1)
        learning.delivered("ci.\(s.day).midday", at: date(12, 30))
        #expect(NotificationBudget.select(later, learning: learning, calendar: cal).isEmpty)
    }

    @Test func missedMealHabitRequiresFourOfSeven() {
        let store = AppStore(usesLiveData: false, persists: false)
        store.food.entries = []
        let day = store.todayKey
        let meal = Meal.lunch
        let item = FoodItem(name: "Lunch", amount: "1", kcal: 400, protein: 20, carbs: 40, fat: 10, source: .library)
        for offset in 1...3 {
            store.food.add(FoodEntry(day: store.clock.key(-offset), meal: meal,
                                     time: store.clock.at(hour: 12, minute: 0, dayOffset: -offset), items: [item]))
        }
        let three = NDSnapshot(store: store)
        #expect(!three.missedMeals.contains { $0.0 == meal })
        store.food.add(FoodEntry(day: store.clock.key(-4), meal: meal,
                                 time: store.clock.at(hour: 12, minute: 0, dayOffset: -4), items: [item]))
        let four = NDSnapshot(store: store)
        #expect(four.missedMeals.contains { $0.0 == meal })
        #expect(day == store.todayKey)
    }

    @Test func skippedActionUsesCardStorageAndCoachUndo() throws {
        let key = "lb.skippedMeals"
        let old = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        let store = AppStore(usesLiveData: false, persists: false)
        store.food.entries = []
        let applied = try ActionRegistry(store: store).perform(.skipMeal(.snack, store.todayKey), source: .coach)
        #expect((UserDefaults.standard.string(forKey: key) ?? "").contains("\(store.todayKey):snack"))
        #expect(store.activity.entries.first?.source == .coach)
        applied.undo()
        #expect(UserDefaults.standard.string(forKey: key) == "")
    }

    @Test func lighterActionDefersWeightsWithoutStartingWorkout() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let routine = try #require(store.training.nextRoutine)
        let original = store.training.lastPerformance(of: routine.exercises[0].name)?.1.topSet?.weight
            ?? routine.exercises[0].weight
        let applied = try ActionRegistry(store: store).perform(
            .workout(.init(action: .lighter, routine: routine.name, percent: 15, deferStart: true)), source: .coach)
        #expect(store.training.active == nil)
        #expect(store.training.plannedLightening?.day == store.todayKey)
        applied.undo()
        #expect(store.training.plannedLightening == nil)
        _ = try ActionRegistry(store: store).perform(
            .workout(.init(action: .lighter, routine: routine.name, percent: 15, deferStart: true)), source: .coach)
        store.training.start(routine, at: store.clock.now)
        #expect(store.training.plannedLightening == nil)
        #expect(store.training.active?.exercises.first?.workingSets.first?.weight == original.map { ToolRunner.lighter($0, 15) })
    }
}
