import Foundation

/// One action per meal; combining entries retains every item and portion.
enum MealCopy {
    static func actions(entries: [FoodEntry], from day: DayKey, meal: Meal? = nil) -> [AppAction] {
        let weekday = Clock.date(fromKey: day).map { Clock.format($0, "EEEE") } ?? day
        return Meal.allCases.filter { meal == nil || $0 == meal }.compactMap { m in
            let source = entries.filter { $0.day == day && $0.meal == m }
            let items = source.flatMap(\.items)
            guard !items.isEmpty else { return nil }
            let titles = source.compactMap(\.title)
            return .log(LogPayload(heard: "Copied from \(weekday)", meal: m, foods: items,
                                   usualName: titles.isEmpty ? nil : titles.joined(separator: ", ")))
        }
    }
}
