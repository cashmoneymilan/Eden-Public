import SwiftUI

// Computed facts about the day, shared by Today (A), Do (B), Trends and Understand.
// Everything here is read from the store. Nothing is invented: when the data doesn't hold a fact, it isn't said.

enum Fmt {
    static func n(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v))"
    }
    static func n(_ v: Int) -> String { n(Double(v)) }
    static func one(_ v: Double) -> String { String(format: "%.1f", v) }
    /// "7h 24m"
    static func hm(_ hours: Double) -> String {
        let mins = Int((hours * 60).rounded())
        return "\(mins / 60)h \(String(format: "%02d", mins % 60))m"
    }
    /// "42 minutes" / "1h 05m"
    static func duration(_ hours: Double) -> String {
        let mins = Int((abs(hours) * 60).rounded())
        return mins < 60 ? "\(mins) minute\(mins == 1 ? "" : "s")" : hm(abs(hours))
    }
    static func weekday(_ d: Date) -> String { Clock.format(d, "EEEE") }
    static func short(_ d: Date) -> String { Clock.format(d, "MMM d") }
    /// "▼ 0.6" / "▲ 0.4" / "± 0.0"
    static func delta(_ v: Double, digits: Int = 1) -> String {
        let s = digits == 0 ? n(abs(v)) : String(format: "%.\(digits)f", abs(v))
        if abs(v) < (digits == 0 ? 0.5 : 0.05) { return "± \(s)" }
        return (v < 0 ? "▼ " : "▲ ") + s
    }
}

/// Targets that come from the user's commandments.
enum PlanTargets {
    static let sleepHours = 7.5
    static let steps = 8000.0
    static let sessionsPerWeek = 4
}

extension AppStore {
    // MARK: "So far" (respects Pretend it's…: logs after the pretend time are not counted yet)

    func soFar(_ day: DayKey) -> Bool { day == todayKey }
    func foodSoFar(_ day: DayKey) -> [FoodEntry] {
        // Pretend changes the clock, not the diary. Keep logged totals consistent with Food and Coach.
        food.entries(on: day)
    }
    func totalsSoFar(_ day: DayKey) -> Macros { food.totals(on: day) }
    func dosesSoFar(_ day: DayKey) -> [SupplementDose] {
        care.doses(on: day)
    }
    /// Finished workouts on a day (excluding loose single sets unless asked).
    func workoutsSoFar(_ day: DayKey, includeLoose: Bool = false) -> [Workout] {
        training.workouts(on: day).filter { ($0.end != nil) && (!soFar(day) || $0.start <= now) && (includeLoose || $0.name != TrainingModel.looseName) }
            .sorted { $0.start < $1.start }
    }

    // MARK: Body

    /// Mean ± sd over the 30 days before today ("your normal").
    func normal(_ metric: (BodyDay) -> Double) -> (mean: Double, sd: Double, lo: Double, hi: Double) {
        guard let range = normalRange(metric) else { return (0, 0, 0, 0) }
        return (range.mean, range.sd, range.lo, range.hi)
    }

    /// How many days back today's value is the lowest (or highest). nil under `min` days.
    func streakRecord(_ metric: (BodyDay) -> Double, lowest: Bool, min: Int = 6) -> Int? {
        guard let t = body.today else { return nil }
        let v = metric(t)
        var n = 0
        for d in body.days.dropLast().reversed() {
            let x = metric(d)
            if lowest ? x > v : x < v { n += 1 } else { break }
        }
        return n >= min ? n + 1 : nil
    }

    var todayWeight: Double? { body.weighIn(on: todayKey, through: now)?.weight }

    var todayWeighInTime: Date? { body.weighIn(on: todayKey, through: now)?.time }
    var weighedToday: Bool { todayWeighInTime != nil }

    var lastWeightLabel: String? {
        guard let latest = body.latestWeighIn(through: now) else { return nil }
        return "Last \(weightUnit.show(latest.weight)) · \(weightDateLabel(latest.time))"
    }

    func weightDateLabel(_ date: Date) -> String {
        switch clock.offset(of: date) {
        case 0: return "Today"
        case -1: return "Yesterday"
        case -7 ... -2: return Clock.format(date, "EEE")
        default: return Fmt.short(date)
        }
    }

    var startingWeightProgress: (start: WeighIn, change: Double)? {
        guard let start = body.startingWeighIn, let latest = body.latestWeighIn(through: now), latest.time >= start.time else { return nil }
        return (start, latest.weight - start.weight)
    }

    /// 7-day average weight on or before a date, and the change over `days`.
    func weightAverage(endingOffset: Int = 0) -> Double? {
        let end = clock.day(endingOffset)
        return body.weightAverage.last { $0.date <= end }?.value
    }

    // MARK: Food

    /// Compatibility for timeline and brief callers; the meal and its macros have one source.
    func usual(_ meal: Meal) -> (minutes: Int, protein: Double, kcal: Double)? {
        usualMeal(meal).map { ($0.minute, $0.protein, $0.kcal) }
    }
    func usualTime(_ meal: Meal) -> Date? { usual(meal).map { today(minutes: $0.minutes) } }

    func today(minutes: Int, dayOffset: Int = 0) -> Date { clock.at(hour: minutes / 60, minute: minutes % 60, dayOffset: dayOffset) }

    /// Meals of today not logged yet (as of now).
    var mealsToCome: [Meal] {
        let logged = Set(foodSoFar(todayKey).map(\.meal))
        return Meal.allCases.filter { !logged.contains($0) }
    }

    /// Protein of the last n days with food logged (oldest → newest), excluding today.
    func recentProtein(_ n: Int) -> [(day: Date, protein: Double)] {
        (1...14).compactMap { o -> (Date, Double)? in
            let k = clock.key(-o)
            return food.entries(on: k).isEmpty ? nil : (clock.day(-o), food.totals(on: k).protein)
        }.prefix(n).reversed()
    }

    var shakeProtein: Double { FoodLibrary.food("corepower").map { $0.protein * $0.defaultQty } ?? 42 }

    // MARK: Training

    var trainedToday: Bool { !workoutsSoFar(todayKey).isEmpty }
    /// Finished sessions in the 6 days before today.
    var sessionsPriorSix: Int {
        // Two date bounds instead of a calendar calculation per workout (this runs on every redraw of the top strip).
        let today = clock.today
        guard let from = clock.calendar.date(byAdding: .day, value: -6, to: today) else { return 0 }
        return training.history.filter { w in
            w.end != nil && w.start >= from && w.start < today && w.name != TrainingModel.looseName
        }.count
    }
    /// Sessions in the last 7 days including today.
    var sessionsThisWeek: Int { sessionsPriorSix + workoutsSoFar(todayKey).count }
    var movedWorkoutToday: String? { body.plan.movedWorkout[todayKey] }
    var movedFromYesterday: String? { body.plan.movedWorkout[clock.key(-1)] }

    /// A lift is due today if none is done or running, it wasn't moved, and fewer than 4 sessions in the last 6 days.
    var trainingDue: Bool {
        !trainedToday && training.active == nil && movedWorkoutToday == nil && sessionsPriorSix < PlanTargets.sessionsPerWeek
    }

    /// Usual start time of a lift (average over the last 8 sessions).
    var usualTrainingStart: Date? {
        let ws = training.history.filter { $0.name != TrainingModel.looseName && $0.end != nil }.sorted { $0.start > $1.start }.prefix(8)
        guard !ws.isEmpty else { return nil }
        let mins = ws.map { clock.calendar.component(.hour, from: $0.start) * 60 + clock.calendar.component(.minute, from: $0.start) }
        let m = mins.reduce(0, +) / mins.count
        return today(minutes: (m / 5) * 5)
    }
    func usualMinutes(of routine: String) -> Int? {
        let ws = training.history.filter { $0.name == routine && $0.end != nil }
        guard !ws.isEmpty else { return nil }
        return ws.map(\.minutes).reduce(0, +) / ws.count
    }

    // MARK: Tonight

    var usualWakeMinutes: Int { sleepRhythm.wakeMinute }
    var usualWake: Date { today(minutes: usualWakeMinutes, dayOffset: 1) }
    var lightsOutShift: Int { body.plan.lightsOutEarlier[todayKey] ?? 0 }
    /// Lights out that gives a 7.5 h chance before the usual wake (+30 min to fall asleep), rounded to 5 minutes.
    var plannedLightsOut: Date {
        let base = usualWake.addingTimeInterval(-(PlanTargets.sleepHours + 0.5) * 3600)
        let mins = Int(base.timeIntervalSince(clock.today) / 60)
        let rounded = Int((Double(mins) / 5).rounded(.down)) * 5
        return clock.today.addingTimeInterval(Double(rounded - lightsOutShift) * 60)
    }
    var windDown: Date { plannedLightsOut.addingTimeInterval(-30 * 60) }
    var plannedTimeInBed: String { Fmt.hm(usualWake.timeIntervalSince(plannedLightsOut) / 3600) }

    // MARK: Supplements

    /// When he usually takes it (his own ticks first, then the time he picked); anytime ones sit at 8 PM.
    func plannedTime(_ s: Supplement, clock sc: SupplementClock? = nil) -> Date {
        today(minutes: (sc ?? supplementClock).usual(s, doses: care.doses, now: now) ?? SupplementClock.anytimeNudge)
    }
    var supplementsToCome: [Supplement] {
        let taken = Set(dosesSoFar(todayKey).map(\.supplementID))
        return care.supplements.filter { !taken.contains($0.id) }
    }

    // MARK: Actions with undo (used by the brief and the timeline)

    func logSupplements(_ sups: [Supplement]) {
        guard let applied = chat.perform(.log(LogPayload(heard: "", meal: Meal.at(now), supplements: sups.map { .init(supplementID: $0.id, dose: nil) }))) else { return }
        capture.showToast(Toast(title: sups.count == 1 ? "Took \(sups[0].name.lowercased())" : "Took \(sups.count) supplements",
                                detail: Clock.time(now), undo: applied.undo))
    }

    func startPlannedWorkout() {
        guard training.active == nil, let r = training.nextRoutine else { store_showWorkout(); return }
        guard chat.perform(.workout(.init(action: .start, routine: r.name, percent: 0))) != nil else { return }
        store_showWorkout()
    }
    private func store_showWorkout() { ui.showWorkout = true }
}

extension Workout {
    /// "Squat 245 × 5" for the first exercise's top set.
    var headline: String? {
        guard let e = exercises.first, let t = e.topSet else { return nil }
        return "\(e.name) \(t.text)"
    }
}
