import Foundation

/// Everything the Level 4 frames say, computed from the store. Nothing here is typed in by hand: when the data
/// doesn't hold a fact, the frame says less.
@MainActor
struct L4Facts {
    let store: AppStore
    init(_ store: AppStore) { self.store = store }

    var clock: Clock { store.clock }
    var t: TrainingModel { store.training }

    // MARK: Morning

    var today: BodyDay? { store.body.today }
    var recovery: Double { today?.recovery ?? 0 }
    var sleepLastNight: Double { today?.sleepHours ?? 0 }
    var recoveryNormal: (mean: Double, sd: Double, lo: Double, hi: Double) { store.normal { $0.recovery } }
    var recoveryBelowAverage: Double { recoveryNormal.mean - recovery }
    var proposesLighter: Bool { recoveryBelowAverage >= 5 }

    /// Today's routine: one finished or running today, else the next in the rotation.
    var todayRoutine: Routine? {
        if let w = t.active { return t.routines.first { $0.name == w.name } }
        if let w = t.workouts(on: clock.todayKey).first(where: { $0.end != nil && $0.name != TrainingModel.looseName }) {
            return t.routines.first { $0.name == w.name }
        }
        return t.nextRoutine
    }
    var tomorrowRoutine: Routine? {
        guard let r = todayRoutine, let i = t.routines.firstIndex(where: { $0.name == r.name }) else { return nil }
        return t.routines[(i + 1) % t.routines.count]
    }
    var lighter: (before: Int, after: Int, rows: [(String, Int, Int)])? { todayRoutine.map(L4Lighter.sets) }

    static func shakeTime(_ c: Clock) -> Date { c.at(hour: 16, minute: 1) }
    static func sessionStart(_ c: Clock) -> Date { c.at(hour: 17, minute: 40) }

    // MARK: Protein, last 7 days (today excluded)

    var proteinWeek: [(day: Date, protein: Double)] { (1...7).reversed().map { (clock.day(-$0), store.food.totals(on: clock.key(-$0)).protein) } }
    var proteinWeekUnder: Int { proteinWeek.filter { $0.protein < proteinFloor }.count }
    var proteinWeekAvg: Double { proteinWeek.map(\.protein).reduce(0, +) / 7 }
    var proteinToday: Double { store.food.totals(on: clock.todayKey).protein }
    /// Days in a row before today under the floor.
    var proteinRunUnder: Int {
        var n = 0
        for o in 1...13 { if store.food.totals(on: clock.key(-o)).protein < proteinFloor { n += 1 } else { break } }
        return n
    }

    // MARK: 4 PM

    var fourPM: Date { clock.at(hour: 16, minute: 0) }
    /// Protein logged before 4 PM (the snack the seed puts at ~4:05 isn't in yet).
    var proteinAtFour: Double {
        store.food.entries(on: clock.todayKey).filter { $0.time < fourPM && $0.meal != .snack && $0.meal != .dinner }
            .reduce(0) { $0 + $1.macros.protein }
    }
    var proteinFloor: Double { store.food.targets.proteinFloor }
    var proteinLeftAtFour: Double { max(0, proteinFloor - proteinAtFour) }
    /// Average protein of a logged dinner over the last two weeks (today excluded).
    var dinnerProtein: Double { store.usual(.dinner)?.protein ?? 0 }
    var dinnerCount: Int { Set(store.food.entries.filter { $0.meal == .dinner && $0.day != clock.todayKey }.map(\.day)).count }
    var shake: FoodItem? { FoodLibrary.food("corepower").map { FoodItem($0, qty: 1) } }

    // MARK: Gym

    struct LiftCue { var exercise: String; var last: [WorkoutSet]; var lastDate: Date; var target: Double; var reps: Int; var hitAll: Bool }

    /// The main lift's cue from its last session: all reps made → +5 lb, otherwise repeat.
    func cue(for exercise: String, before: Date? = nil) -> LiftCue? {
        let sessions = t.sessions(of: exercise).filter { s in before.map { s.date < $0 } ?? true }
        guard let s = sessions.first else { return nil }
        let sets = s.exercise.sets.filter { $0.done && !$0.warmup }
        guard let top = sets.compactMap(\.weight).max() else { return nil }
        let reps = t.routines.flatMap(\.exercises).first { $0.name == exercise }?.reps ?? sets.first?.reps ?? 0
        let hitAll = sets.allSatisfy { $0.reps >= reps }
        return LiftCue(exercise: exercise, last: sets, lastDate: s.date, target: hitAll ? top + 5 : top, reps: reps, hitAll: hitAll)
    }

    // MARK: Tomorrow

    var tomorrowMainLift: LiftCue? {
        guard let r = tomorrowRoutine, let e = r.exercises.first else { return nil }
        return cue(for: e.name)
    }
    /// Lights out for a 7.5 h chance before the usual wake; 15 minutes earlier after a below-average recovery.
    var lightsOutShift: Int { proposesLighter ? 15 : 0 }
    var usualLightsOut: Date { store.plannedLightsOut }
    var lightsOut: Date { usualLightsOut.addingTimeInterval(-Double(lightsOutShift) * 60) }
    var usualStart: Date? { store.usualTrainingStart }

    // MARK: Week (the seven days before today, like the Monday check-in)

    var week: WeeklyReport { WeeklyReport(store: store) }
    var weekSessions: Int {
        t.finished.filter { $0.name != TrainingModel.looseName && (-7 ... -1).contains(clock.offset(of: $0.start)) }.count
    }
    var weekSleep: Double { let d = store.body.days.dropLast().suffix(7); return d.map(\.sleepHours).reduce(0, +) / Double(max(1, d.count)) }
    var weekNightsOver75: Int { store.body.days.dropLast().suffix(7).filter { $0.sleepHours >= PlanTargets.sleepHours }.count }
    var weekProteinDays: Int { (1...7).filter { store.food.totals(on: clock.key(-$0)).protein >= proteinFloor }.count }

    // MARK: Patterns (J-1)

    struct Pattern {
        var title: String
        var aCount: Int, aHit: Int     // condition true: n, how many with the outcome
        var bCount: Int, bHit: Int     // condition false
        var condition: String, outcome: String
        var strength: Double { (aCount > 0 ? Double(aHit) / Double(aCount) : 0) - (bCount > 0 ? Double(bHit) / Double(bCount) : 0) }
    }

    /// Days the afternoon Core Power was logged vs not, and whether the protein floor was hit. Complete days only.
    var shakePattern: Pattern {
        let days = (1...13).map { clock.key(-$0) }.filter { store.food.isComplete($0) }
        let with = days.filter { k in store.food.entries(on: k).contains { $0.items.contains { $0.foodID == "corepower" } } }
        let without = days.filter { !with.contains($0) }
        func hit(_ k: DayKey) -> Bool { store.food.totals(on: k).protein >= proteinFloor }
        return Pattern(title: "shake → floor", aCount: with.count, aHit: with.filter(hit).count,
                       bCount: without.count, bHit: without.filter(hit).count,
                       condition: "Core Power logged", outcome: "hit \(Fmt.n(proteinFloor)) g")
    }

    /// Sessions after a night under 7 h vs 7 h+, and whether any working set missed its reps.
    var sleepRepsPattern: Pattern {
        var a = (0, 0), b = (0, 0)
        for w in t.finished where w.name != TrainingModel.looseName && clock.offset(of: w.start) < 0 {
            guard let d = store.body.day(Clock.key(w.start)) else { continue }
            let missed = w.exercises.contains { e in
                let target = t.routines.flatMap(\.exercises).first { $0.name == e.name }?.reps ?? 0
                return e.sets.contains { $0.done && !$0.warmup && $0.reps < target }
            }
            if d.sleepHours < 7 { a.0 += 1; if missed { a.1 += 1 } } else { b.0 += 1; if missed { b.1 += 1 } }
        }
        return Pattern(title: "sleep → missed reps", aCount: a.0, aHit: a.1, bCount: b.0, bHit: b.1,
                       condition: "night under 7 h", outcome: "missed a rep")
    }

    // MARK: Missed lunch (J-2)

    var yesterdayLunch: FoodEntry? { store.food.entries(on: clock.key(-1), meal: .lunch).first }
    var lunchesLogged: Int { Set(store.food.entries.filter { $0.meal == .lunch && $0.day != clock.todayKey }.map(\.day)).count }
    var usualLunchTime: Date? { store.usualTime(.lunch) }

    func dump() {
        var out: [String] = []
        out.append("today \(clock.todayKey) recovery \(recovery) normal \(recoveryNormal) sleep \(sleepLastNight)")
        out.append("routine \(todayRoutine?.name ?? "-") tomorrow \(tomorrowRoutine?.name ?? "-") lighter \(String(describing: lighter))")
        out.append("protein@4 \(proteinAtFour) left \(proteinLeftAtFour) dinnerAvg \(dinnerProtein) n=\(dinnerCount)")
        if let r = todayRoutine, let c = cue(for: r.exercises[0].name) {
            out.append("cue \(c.exercise) last \(c.last.map(\.text)) \(c.lastDate) target \(c.target)x\(c.reps) hitAll \(c.hitAll)")
        }
        if let c = tomorrowMainLift { out.append("tomorrow cue \(c.exercise) last \(c.last.map(\.text)) target \(c.target)x\(c.reps)") }
        out.append("lightsOut usual \(Clock.time(usualLightsOut)) planned \(Clock.time(lightsOut)) usualStart \(usualStart.map(Clock.time) ?? "-")")
        let w = week
        out.append("week \(w.weekTitle) complete \(w.completeCount) intake \(String(describing: w.avgIntake)) trend \(String(describing: w.trendChange)) exp \(String(describing: w.expenditure)) proposal \(String(describing: w.proposal))")
        out.append("weekSessions \(weekSessions) sleepAvg \(weekSleep) nights7.5 \(weekNightsOver75) proteinDays \(weekProteinDays)")
        for p in [shakePattern, sleepRepsPattern] {
            out.append("pattern \(p.title): A \(p.aHit)/\(p.aCount) B \(p.bHit)/\(p.bCount)")
        }
        for k in (1...13).map({ clock.key(-$0) }) {
            let es = store.food.entries(on: k)
            out.append("day \(k) p \(Int(store.food.totals(on: k).protein)) shake \(es.contains { $0.items.contains { $0.foodID == "corepower" } }) meals \(es.map(\.meal.rawValue))")
        }
        for w in t.finished where clock.offset(of: w.start) < 0 {
            let d = store.body.day(Clock.key(w.start))
            let e = w.exercises[0]
            out.append("session \(Clock.key(w.start)) \(w.name) sleep \(String(format: "%.2f", d?.sleepHours ?? 0)) rec \(Int(d?.recovery ?? 0)) main \(e.sets.map(\.text))")
        }
        for d in store.body.days.suffix(30) { out.append("night \(d.day) bed \(Clock.time(d.bedtime)) sleep \(String(format: "%.2f", d.sleepHours)) rec \(Int(d.recovery))") }
        out.append("yLunch \(yesterdayLunch?.displayTitle ?? "-") \(yesterdayLunch.map { Fmt.n($0.macros.protein) } ?? "") lunches \(lunchesLogged)")
        print("L4DUMP\n" + out.joined(separator: "\n"))
    }
}
