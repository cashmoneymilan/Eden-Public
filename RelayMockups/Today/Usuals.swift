import Foundation

struct UsualMeal {
    var name: String
    var items: [FoodItem]
    var minute: Int
    var protein: Double { items.macros.protein }
    var kcal: Double { items.macros.kcal }
    var daysLogged: Int
}

extension AppStore {
    /// Completed days only. A usual needs a repeated meal and at least three days of slot times.
    func usualMeal(_ meal: Meal) -> UsualMeal? {
        let cutoff = clock.key(-30), today = todayKey
        let entries = food.entries.filter { $0.meal == meal && $0.day >= cutoff && $0.day < today }
        guard Set(entries.map(\.day)).count >= 3 else { return nil }
        let groups = Dictionary(grouping: entries.filter { !$0.items.isEmpty }, by: \.key)
        let keys = groups.keys.filter { groups[$0]!.count >= 2 }.sorted {
            let a = groups[$0]!.count, b = groups[$1]!.count
            return a == b ? $0 < $1 : a > b
        }
        let saved = food.savedMeals.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        guard let key = keys.first(where: { key in saved.contains { $0.key == key } }) ?? keys.first,
              let logs = groups[key], let entry = logs.sorted(by: { ($0.time, $0.id.uuidString) > ($1.time, $1.id.uuidString) }).first else { return nil }
        let chosen = saved.first { $0.key == key }
        let minutes = entries.map { clock.calendar.component(.hour, from: $0.time) * 60 + clock.calendar.component(.minute, from: $0.time) }.sorted()
        let middle = minutes.count / 2
        let minute = minutes.count.isMultiple(of: 2) ? (minutes[middle - 1] + minutes[middle]) / 2 : minutes[middle]
        return UsualMeal(name: chosen?.name ?? entry.displayTitle, items: chosen?.items ?? entry.items,
                         minute: minute, daysLogged: Set(logs.map(\.day)).count)
    }

    /// Eligible missed-meal deadline; callers can schedule it or compare it with now.
    func missedMealDue(_ meal: Meal, at date: Date, skipped: String? = nil) -> Date? {
        let day = Clock.key(date), cal = clock.calendar
        let marks = Set((skipped ?? UserDefaults.standard.string(forKey: "lb.skippedMeals") ?? "").split(separator: "|").map(String.init))
        guard meal != .snack, food.entries(on: day, meal: meal).isEmpty,
              !marks.contains("\(day):\(meal.rawValue)"),
              (1...7).filter({ offset in
                  let key = Clock.key(cal.date(byAdding: .day, value: -offset, to: date)!)
                  return !food.entries(on: key, meal: meal).isEmpty
              }).count >= 4 else { return nil }
        if let usual = usualMeal(meal) {
            return cal.date(bySettingHour: usual.minute / 60, minute: usual.minute % 60, second: 0, of: date)!.addingTimeInterval(90 * 60)
        }
        return lbWindow(meal, on: date)?.end.addingTimeInterval(90 * 60)
    }

    func isMealMissed(_ meal: Meal, at date: Date, skipped: String? = nil) -> Bool {
        missedMealDue(meal, at: date, skipped: skipped).map { date >= $0 } ?? false
    }
}
