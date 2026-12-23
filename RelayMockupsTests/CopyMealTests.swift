import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct CopyMealTests {
    @Test func pastMealLogsSameItemsTodayAndUndoes() throws {
        let now = Clock.date(fromKey: "2026-10-14")!
        let s = AppStore(usesLiveData: false, persists: false, liveStore: nil, clock: Clock(realNow: { now }))
        s.clock.pretend = .now
        let item = FoodItem(name: "Eggs", amount: "2 eggs", kcal: 144, protein: 12, carbs: 1, fat: 10, source: .estimate)
        let past = FoodEntry(day: "2026-10-13", meal: .lunch, time: Clock.date(fromKey: "2026-10-13")!, items: [item], title: "Eggs for lunch")
        s.food.entries = [past]
        let action = try #require(MealCopy.actions(entries: [past], from: past.day, meal: .lunch).first)
        guard case .log(let payload) = action else { Issue.record("Expected a log action"); return }
        #expect(payload.foods == past.items && payload.meal == .lunch && payload.usualName == past.title)
        #expect(payload.heard == "Copied from Tuesday")
        let applied = try #require(s.chat.perform(action))
        let today = try #require(s.food.entries(on: s.todayKey, meal: .lunch).first)
        #expect(today.items.map(\.name) == past.items.map(\.name) && today.items.map(\.qty) == past.items.map(\.qty))
        #expect(today.macros == past.macros && today.title == past.title && today.day == "2026-10-14")
        applied.undo()
        #expect(s.food.entries == [past])
    }
    @Test func wholeDayCombinesEntriesPerMeal() {
        let date = Clock.date(fromKey: "2026-10-13")!
        let item = FoodItem(name: "Eggs", amount: "2 eggs", kcal: 144, protein: 12, carbs: 1, fat: 10, source: .estimate)
        let lunch = FoodEntry(day: "2026-10-13", meal: .lunch, time: date, items: [item])
        var dinner = lunch; dinner.meal = .dinner
        let actions = MealCopy.actions(entries: [lunch, lunch, dinner], from: lunch.day)
        #expect(actions.count == 2)
        guard case .log(let payload) = actions[0] else { Issue.record("Expected a log action"); return }
        #expect(payload.meal == .lunch && payload.foods == [item, item])
        #expect(MealCopy.actions(entries: [lunch], from: lunch.day, meal: .breakfast).isEmpty)
    }
}
