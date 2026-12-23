import Foundation

/// K3: Coach's one-line notes between meals in the Food diary. Every number is computed from the diary and targets.
extension ScriptedCoachEngine {
    struct FoodNote {
        var text: String
        /// Offer a one-tap Core Power when it would close the protein gap.
        var suggestShake = false
    }

    /// Entries on a day up to and including the last entry of `meal`.
    private func runningTotals(through meal: Meal, day: DayKey, food: FoodModel) -> Macros? {
        let es = food.entries(on: day)
        guard let cutoff = es.filter({ $0.meal == meal }).map(\.time).max() else { return nil }
        return es.filter { $0.time <= cutoff }.reduce(Macros()) { $0 + $1.macros }
    }

    /// Average protein a meal usually brings, from the other logged days.
    private func usualProtein(_ meal: Meal, excluding day: DayKey, food: FoodModel) -> Double? {
        let days = Dictionary(grouping: food.entries.filter { $0.meal == meal && $0.day != day }, by: \.day)
        guard !days.isEmpty else { return nil }
        return days.values.map { $0.reduce(0) { $0 + $1.macros.protein } }.reduce(0, +) / Double(days.count)
    }

    /// The note after a meal. For today's latest meal it looks ahead; for earlier meals it's a running total.
    func foodNote(after meal: Meal, day: DayKey, isLatestToday: Bool, food: FoodModel) -> FoodNote? {
        guard let run = runningTotals(through: meal, day: day, food: food) else { return nil }
        let t = nutritionTargets(for: day)
        let floorLeft = t.proteinFloor - run.protein
        let kcalLeft = t.kcal - run.kcal
        let head = "After \(meal.title.lowercased()): \(n(run.kcal)) kcal, \(n(run.protein)) g protein."
        guard isLatestToday else {
            return FoodNote(text: head + (floorLeft > 0 ? " \(n(floorLeft)) g to the floor." : " Floor met."))
        }
        let logged = Set(food.entries(on: day).map(\.meal))
        let ahead = Meal.diaryOrder.filter { !logged.contains($0) && $0 != .breakfast }
        var s = head
        if kcalLeft >= 0 { s += " \(n(kcalLeft)) kcal left." } else { s += " \(n(-kcalLeft)) kcal over \(n(t.kcal))." }
        if floorLeft <= 0 {
            s += " Protein floor met."
            return FoodNote(text: s)
        }
        let usual = ahead.compactMap { m in usualProtein(m, excluding: day, food: food).map { (m, $0) } }
        let covered = usual.reduce(0) { $0 + $1.1 }
        s += " \(n(floorLeft)) g protein to your \(n(t.proteinFloor)) g floor."
        if usual.isEmpty {
            s += " A Core Power (42 g) would \(floorLeft <= 42 ? "cover it" : "help")."
            return FoodNote(text: s, suggestShake: true)
        }
        let names = usual.map { $0.0.title.lowercased() }
        let what = names.count == 1 ? "Your usual \(names[0])" : "Your usual " + names.dropLast().joined(separator: ", ") + " and " + names.last!
        if covered >= floorLeft {
            s += " \(what) average\(names.count == 1 ? "s" : "") \(n(covered)) g, which covers it."
            return FoodNote(text: s)
        }
        s += " \(what) average\(names.count == 1 ? "s" : "") \(n(covered)) g, so you'd land \(n(floorLeft - covered)) g short."
        return FoodNote(text: s, suggestShake: true)
    }

    /// Bottom-of-day note for a past day.
    func daySummary(_ day: DayKey, food: FoodModel) -> String? {
        let es = food.entries(on: day)
        guard !es.isEmpty else { return nil }
        let m = food.totals(on: day)
        let t = nutritionTargets(for: day)
        var s = "\(n(m.kcal)) kcal against \(n(t.kcal)), \(n(m.protein)) g protein. "
        s += m.protein >= t.proteinFloor ? "Floor met." : "\(n(t.proteinFloor - m.protein)) g under the floor."
        if !food.isComplete(day) {
            let missing = [Meal.breakfast, .lunch, .dinner].filter { meal in !es.contains { $0.meal == meal } }.map { $0.title.lowercased() }
            s += " No \(missing.joined(separator: " or ")) logged, so the weekly check-in leaves this day out."
        }
        return s
    }
}
