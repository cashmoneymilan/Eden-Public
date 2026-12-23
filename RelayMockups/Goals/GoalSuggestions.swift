import Foundation
import Observation

@Observable final class GoalSuggestionPrefs {
    private let defaults: UserDefaults?
    var selected: [DayKey: String] { didSet { defaults?.set(selected, forKey: "goals.suggestions.selected") } }
    var answered: Set<DayKey> { didSet { defaults?.set(Array(answered), forKey: "goals.suggestions.answered") } }
    var dismissed: [String: Date] { didSet { defaults?.set(dismissed, forKey: "goals.suggestions.dismissed") } }
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        selected = defaults?.dictionary(forKey: "goals.suggestions.selected") as? [DayKey: String] ?? [:]
        answered = Set(defaults?.stringArray(forKey: "goals.suggestions.answered") ?? [])
        dismissed = defaults?.dictionary(forKey: "goals.suggestions.dismissed") as? [String: Date] ?? [:]
    }
    func hidden(_ id: String, on date: Date) -> Bool {
        guard let last = dismissed[id], let until = GoalProgress.calendar.date(byAdding: .day, value: 28, to: GoalProgress.calendar.startOfDay(for: last)) else { return false }
        return date < until
    }
}
struct GoalSuggestion: Hashable {
    var goalID: String
    var title: String
    var change: GoalChange
}
enum GoalSuggestions {
    static func suggest(_ store: AppStore, _ today: DayKey) -> GoalSuggestion? {
        guard let date = GoalProgress.date(today), GoalProgress.calendar.component(.weekday, from: date) == 2 else { return nil }
        guard !store.goalSuggestionPrefs.answered.contains(today) else { return nil }
        for goal in store.care.goals where (store.goalSuggestionPrefs.selected[today] == nil || store.goalSuggestionPrefs.selected[today] == goal.id) && !store.goalSuggestionPrefs.hidden(goal.id, on: date) && goal.startsOn <= today {
            guard let t = goal.target else { continue }
            if goal.kind == .byDate {
                let p = GoalProgress.byDate(goal, store, today)
                guard let delta = p.paceDelta, let current = p.current, let end = goal.endsOn,
                      abs(p.target - p.start) > 0, delta / abs(p.target - p.start) <= -0.15,
                      let start = GoalProgress.date(goal.startsOn) else { continue }
                let elapsed = GoalProgress.calendar.dateComponents([.day], from: start, to: date).day ?? 0
                let fraction = (current - p.start) / (p.target - p.start)
                guard elapsed > 0, fraction > 0, fraction < 1 else { continue }
                let duration = Double(elapsed) / fraction
                guard duration.isFinite, duration < 36500 else { continue }
                let projected = GoalProgress.adding(Int(ceil(duration)), to: goal.startsOn)
                guard projected > end else { continue }
                var updated = goal; updated.endsOn = projected
                return .init(goalID: goal.id, title: "Move the date to \(Clock.format(GoalProgress.date(projected)!, "MMM d"))?", change: .init(action: .edit, goal: updated, previous: goal))
            }
            guard goal.kind == .number, goal.endsOn == nil || goal.endsOn! >= today else { continue }
            var weeks: [Bool?] = []
            for offset in 1...6 {
                let start = GoalProgress.adding(-7 * offset, to: today), end = GoalProgress.adding(6, to: start)
                guard goal.startsOn <= start else { weeks.append(nil); continue }
                if t.period == .week {
                    let p = GoalProgress.amount(goal, store, on: end)
                    weeks.append(p.current == nil ? nil : p.met)
                } else {
                    let days = (0..<7).map { GoalProgress.adding($0, to: start) }.filter { goal.scheduled(on: $0) }
                    let progress = days.map { GoalProgress.amount(goal, store, on: $0) }
                    // Absence is not a missed week: suggestions require recorded data in each week.
                    guard !days.isEmpty, progress.contains(where: { $0.current != nil }) else { weeks.append(nil); continue }
                    weeks.append(progress.filter(\.met).count >= 5)
                }
            }
            let raise = weeks.count == 6 && weeks.allSatisfy { $0 == true }
            let smaller = weeks.prefix(4).count == 4 && weeks.prefix(4).allSatisfy { $0 == false }
            guard raise || smaller else { continue }
            let factor = raise ? 1.25 : 0.75
            let value = nice(t.value * factor)
            guard value != t.value, value > 0 else { continue }
            var updated = goal; updated.target?.value = value
            let wording = raise ? "Raise to" : "Make it smaller? Try"
            return .init(goalID: goal.id, title: "\(wording) \(FoodDef.fmt(value)) \(t.unit)\(raise ? "?" : "")", change: .init(action: .edit, goal: updated, previous: goal))
        }
        return nil
    }
    static func nice(_ value: Double) -> Double {
        let step: Double = value >= 1000 ? 500 : value >= 100 ? 10 : value >= 10 ? 1 : 0.25
        return (value / step).rounded() * step
    }
}
