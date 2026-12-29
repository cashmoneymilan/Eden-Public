import Foundation

nonisolated struct GoalTarget: Codable, Hashable {
    enum Direction: String, Codable, CaseIterable { case at_least, at_most }
    enum Period: String, Codable, CaseIterable { case day, week, by_date }
    enum Metric: String, Codable, CaseIterable {
        case manual, steps, protein_g, kcal, sleep_h, workouts, weigh_ins, weight_lb, exercise_1rm, fibre_g, sodium_mg, carbs_g, fat_g, water_ml
        nonisolated var backing: PlanBacking {
            switch self {
            case .steps: .steps
            case .protein_g: .protein
            case .sleep_h: .sleep
            case .workouts, .exercise_1rm: .training
            case .weigh_ins, .weight_lb: .weigh_in
            default: .manual
            }
        }
        var source: String {
            switch self {
            case .manual, .water_ml: "your updates"
            case .steps: "steps"
            case .protein_g, .kcal, .fibre_g, .sodium_mg, .carbs_g, .fat_g: "the food diary"
            case .sleep_h: "sleep"
            case .workouts: "workouts"
            case .weigh_ins, .weight_lb: "weigh-ins"
            case .exercise_1rm: "your best sets (estimated 1RM)"
            }
        }
        var isManual: Bool { self == .manual || self == .water_ml }
        var title: String {
            switch self {
            case .manual: "Manual"
            case .fibre_g: "Fibre (g)"
            case .sodium_mg: "Sodium (mg)"
            case .carbs_g: "Carbs (g)"
            case .fat_g: "Fat (g)"
            case .water_ml: "Water (mL)"
            default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }
        var unit: String? {
            switch self {
            case .fibre_g, .carbs_g, .fat_g, .protein_g: "g"
            case .sodium_mg: "mg"
            case .water_ml: "mL"
            default: nil
            }
        }
        static func infer(title: String, unit: String) -> Self {
            let t = title.lowercased(), u = unit.lowercased().trimmingCharacters(in: .whitespaces)
            if u == "g" && (t.contains("fibre") || t.contains("fiber")) { return .fibre_g }
            if u == "mg" && t.contains("sodium") { return .sodium_mg }
            if u == "g" && t.contains("carb") { return .carbs_g }
            if u == "g" && t.contains("fat") { return .fat_g }
            if u == "ml" && t.contains("water") { return .water_ml }
            if u == "steps" || t.contains("steps") { return .steps }
            if (u == "g" || u == "protein_g") && t.contains("protein") { return .protein_g }
            if u == "kcal" || u == "calories" { return .kcal }
            if ["h", "hours", "hr"].contains(u) && t.contains("sleep") { return .sleep_h }
            if u == "workouts" { return .workouts }
            if ["weigh-ins", "weigh_ins", "weigh ins"].contains(u) { return .weigh_ins }
            return .manual
        }
    }
    var isWeight: Bool { metric == .weight_lb || metric == .exercise_1rm }
    func displayValue(_ pounds: Double, unit: WeightUnit) -> Double { isWeight ? unit.value(pounds) : pounds }
    func displayUnit(_ weightUnit: WeightUnit) -> String { isWeight ? weightUnit.symbol : unit }
    @MainActor func show(_ value: Double, unit: WeightUnit) -> String {
        isWeight ? unit.show(value) : "\(GoalPresentation.n(value)) \(self.unit)"
    }
    var value: Double
    var unit: String
    var direction: Direction = .at_least
    var period: Period = .day
    var startValue: Double? = nil
    var metric: Metric = .manual
    var exercise: String? = nil
    enum CodingKeys: String, CodingKey { case value, unit, direction, period, startValue = "start_value", metric, exercise }
}

struct Goal: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case doIt = "do_it", number, byDate = "by_date" }
    var id: String = "local:" + UUID().uuidString
    var title: String
    var kind: Kind
    /// ISO weekdays, Monday = 1; all seven means daily.
    var schedule: [Int] = Array(1...7)
    var target: GoalTarget? = nil
    var startsOn: DayKey
    var endsOn: DayKey? = nil
    var backing: PlanBacking = .manual
    var revision: Int? = nil
    var requestID: String? = nil
    var localID: String? = nil
    /// Removing a server record is irreversible; Undo recreates it and retains its history/order here.
    var historyIDs: [String]? = nil
    var planPosition: Int? = nil
    func ownsCheck(_ id: String) -> Bool { self.id == id || (historyIDs ?? []).contains(id) }

    func scheduled(on day: DayKey) -> Bool {
        guard day >= startsOn, endsOn == nil || day <= endsOn!, let date = GoalProgress.date(day) else { return false }
        return schedule.contains((GoalProgress.calendar.component(.weekday, from: date) + 5) % 7 + 1)
    }
    var step: Double { target?.unit.lowercased() == "l" ? 0.25 : 1 }
    var summary: String { summary(unit: .lb) }
    func summary(unit: WeightUnit) -> String {
        guard let t = target else { return title }
        let deadline = endsOn.flatMap(GoalProgress.date).map { Clock.format($0, "MMM d, yyyy") } ?? "–"
        let when = t.period == .by_date ? "by \(deadline)" : "per \(t.period.rawValue)"
        return "\(title) · \(t.direction == .at_most ? "at most" : "at least") \(t.show(t.value, unit: unit)) \(when)"
    }
    /// Metadata may change after a queued write is acknowledged; the reviewed content may not.
    func sameContent(as other: Goal) -> Bool {
        title == other.title && kind == other.kind && schedule == other.schedule && target == other.target
        && startsOn == other.startsOn && endsOn == other.endsOn && backing == other.backing
    }
}

struct GoalValueCheck: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var goalID: String
    var day: DayKey
    var time: Date
    var value: Double
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
}

/// Calendar arithmetic and read-only progress. Missing measurements stay nil, especially for upper limits.
enum GoalProgress {
    nonisolated static var calendar: Calendar { var c = PersonZone.calendar; c.firstWeekday = 2; return c }
    nonisolated static func date(_ day: DayKey) -> Date? { PeptideSchedule.date(day) }
    static func key(_ date: Date) -> DayKey { JSONValue.personDay(date) }
    static func adding(_ days: Int, to day: DayKey) -> DayKey { date(day).map { key(calendar.date(byAdding: .day, value: days, to: $0)!) } ?? day }
    static func monday(_ day: DayKey) -> DayKey {
        guard let d = date(day) else { return day }
        return adding(-((calendar.component(.weekday, from: d) + 5) % 7), to: day)
    }
    struct Amount: Equatable { var current: Double?; var target: Double; var met: Bool }
    struct Pace: Equatable {
        enum Status: String { case on, ahead, behind }
        var start: Double; var current: Double?; var target: Double
        var fraction: Double; var paceDelta: Double?; var daysLeft: Int; var status: Status?
    }
    static func today(_ goal: Goal, _ store: AppStore) -> Amount { amount(goal, store, on: key(store.now)) }
    static func amount(_ goal: Goal, _ store: AppStore, on day: DayKey) -> Amount {
        guard let t = goal.target else {
            let index = store.care.planItemIDs.firstIndex(of: goal.id)
            let met = index.map { store.care.isDone($0, on: day) } ?? false
            return Amount(current: met ? 1 : 0, target: 1, met: met)
        }
        let first = max(goal.startsOn, t.period == .week ? monday(day) : day)
        let last = min(day, goal.endsOn ?? day)
        guard first <= last else { return Amount(current: nil, target: t.value, met: false) }
        var days: [DayKey] = [], cursor = first
        while cursor <= last { days.append(cursor); cursor = adding(1, to: cursor) }
        let values = days.compactMap { daily(goal, store, on: $0) }
        let missingNutrients = [.fibre_g, .sodium_mg].contains(t.metric) && values.count != days.count
        let current: Double? = values.isEmpty || missingNutrients ? nil : values.reduce(0, +)
        return Amount(current: current, target: t.value, met: current.map { t.direction == .at_least ? $0 >= t.value : $0 <= t.value } ?? false)
    }
    static func daily(_ goal: Goal, _ store: AppStore, on day: DayKey) -> Double? {
        guard let t = goal.target else { return nil }
        switch t.metric {
        case .manual, .water_ml:
            let checks = store.care.goalValues.filter { goal.ownsCheck($0.goalID) && $0.day == day }
            return checks.isEmpty ? nil : checks.reduce(0) { $0 + $1.value }
        case .steps: return store.body.day(day).flatMap { $0.steps >= 0 ? Double($0.steps) : nil } ?? store.healthSteps.days[day].map(Double.init)
        case .sleep_h: return store.healthNights[day] ?? store.body.day(day).flatMap { $0.sleepHours > 0 && $0.sleepHours.isFinite ? $0.sleepHours : nil }
        case .protein_g, .kcal, .fibre_g, .sodium_mg, .carbs_g, .fat_g:
            guard !store.food.entries(on: day).isEmpty else { return nil }
            let totals = store.totalsSoFar(day)
            switch t.metric {
            case .protein_g: return totals.protein
            case .fibre_g: return totals.fibre
            case .sodium_mg: return totals.sodium
            case .carbs_g: return totals.carbs
            case .fat_g: return totals.fat
            default: return totals.kcal
            }
        case .workouts:
            return Double(store.training.history.filter { key($0.start) == day && $0.end != nil && $0.name != TrainingModel.looseName }.count)
        case .weigh_ins: return weight(store, on: day) == nil ? 0 : 1
        case .weight_lb: return weight(store, on: day)
        case .exercise_1rm: return bestSet(store, exercise: t.exercise, through: day, onlyDay: true)
        }
    }
    static func weight(_ store: AppStore, on day: DayKey) -> Double? { store.body.weight(on: day) }
    static func bestSet(_ store: AppStore, exercise: String?, through day: DayKey, onlyDay: Bool = false) -> Double? {
        guard let exercise else { return nil }
        return store.training.history.filter { key($0.start) <= day && (!onlyDay || key($0.start) == day) }
            .flatMap(\.exercises).filter { $0.name.caseInsensitiveCompare(exercise) == .orderedSame }.flatMap(\.sets)
            .filter { $0.done && !$0.warmup && $0.reps > 0 && ($0.loggedAt == nil || key($0.loggedAt!) <= day) }
            .compactMap { s in s.weight.flatMap { $0.isFinite && $0 >= 0 ? $0 * (1 + Double(s.reps) / 30) : nil } }.max()
    }
    static func latest(_ goal: Goal, _ store: AppStore, through day: DayKey) -> Double? {
        switch goal.target?.metric {
        case .weight_lb:
            let keys = Set(store.body.days.map(\.day) + store.body.weighIns.map(\.day) + Array((store.body.importedWeights ?? [:]).keys))
            return keys.filter { $0 <= day }.sorted(by: >).lazy.compactMap { weight(store, on: $0) }.first
        case .exercise_1rm: return bestSet(store, exercise: goal.target?.exercise, through: day)
        default:
            return store.care.goalValues.filter { goal.ownsCheck($0.goalID) && $0.day <= day }
                .max { ($0.day, $0.time, $0.id) < ($1.day, $1.time, $1.id) }?.value
        }
    }
    static func byDate(_ goal: Goal, _ store: AppStore, _ today: DayKey) -> Pace {
        let t = goal.target, start = t?.startValue ?? 0, target = t?.value ?? 0
        let current = latest(goal, store, through: today)
        let begin = date(goal.startsOn), end = goal.endsOn.flatMap(date), now = date(today)
        let total = begin.flatMap { b in end.map { calendar.dateComponents([.day], from: b, to: $0).day ?? 0 } } ?? 0
        let elapsed = begin.flatMap { b in now.map { calendar.dateComponents([.day], from: b, to: $0).day ?? 0 } } ?? 0
        let left = now.flatMap { n in end.map { calendar.dateComponents([.day], from: n, to: $0).day ?? 0 } } ?? 0
        let distance = target - start, sign = distance < 0 ? -1.0 : 1.0
        let expected = start + distance * min(1, max(0, Double(elapsed) / Double(max(1, total))))
        let delta = current.map { ($0 - expected) * sign }
        let fraction = current.map { distance == 0 ? 1 : min(1, max(0, ($0 - start) / distance)) } ?? 0
        let tolerance = max(0.01, abs(distance) * 0.01)
        let status: Pace.Status? = delta.map { abs($0) <= tolerance ? .on : ($0 > 0 ? .ahead : .behind) }
        return Pace(start: start, current: current, target: target, fraction: fraction, paceDelta: delta, daysLeft: max(0, left), status: status)
    }
}
