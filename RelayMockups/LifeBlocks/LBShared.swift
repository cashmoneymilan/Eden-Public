import SwiftUI

// Shared readers and small pieces for the Life Thread / Life Canvas blocks (`LB*`).
// Everything here reads the live store. Missing data stays missing (nil), never 0.

extension AppStore {
    /// Today's body record (last night's sleep, today's recovery). nil when the tracker has nothing for today.
    /// Today's WHOOP day, or the latest one the server has (its WHOOP import can lag a day or two).
    var lbBodyToday: BodyDay? { body.day(todayKey) ?? body.today }
    /// " · Mon" when the body numbers shown are not from today, so an older day never reads as today.
    var lbBodyDayTag: String {
        guard let d = lbBodyToday, d.day != todayKey else { return "" }
        let f = DateFormatter(); f.calendar = clock.calendar; f.timeZone = clock.calendar.timeZone; f.dateFormat = "EEE"
        return " · " + f.string(from: d.date)
    }
    /// Today's steps: Apple Health on the phone in the live apps, the body series in the sample ones.
    var lbStepsToday: Int? { hasRealRecords ? healthSteps.days[todayKey] : body.day(todayKey)?.steps }

    /// Plan items ticked today: data-backed ones from the data, the rest from taps.
    var lbPlanDone: Int { lbTrackedPlan.filter { lbPlanStatus($0).met }.count }

    /// One plan item: its label, what ticks it, whether it's met and the source tag.
    func lbPlanStatus(_ i: Int) -> LBPlanStatus {
        planStatuses.read { care.commandments.indices.map(computePlanStatus) }[i]
    }

    private func computePlanStatus(_ i: Int) -> LBPlanStatus {
        let text = care.commandments[i]
        let goal = care.planItemIDs.indices.contains(i) ? care.planItemIDs[i].flatMap { care.goal($0) } : nil
        if let goal, let target = goal.target {
            if goal.kind == .byDate {
                let p = GoalProgress.byDate(goal, self, todayKey)
                return LBPlanStatus(title: goal.title, backing: target.metric.backing, met: p.fraction >= 1, progress: p.fraction, symbol: "target", tag: GoalPresentation.pace(p, unit: target.unit, weightUnit: weightUnit), progressDriven: true)
            }
            let p = GoalProgress.today(goal, self)
            return LBPlanStatus(title: goal.title, backing: target.metric.backing,
                met: p.met, progress: target.value > 0 ? (p.current ?? 0) / target.value : (p.met ? 1 : 0), symbol: "target", tag: GoalPresentation.amount(p, target: target, weightUnit: weightUnit), progressDriven: true)
        }
        let day = todayKey
        if goal == nil, let sup = care.planSupplement(text) {
            // A supplement on the plan ticks from the supplement log (Supplements page, Coach, Today, check-ins),
            // so ticking it anywhere ticks it here.
            let title = LBPlanStatus.label(text, backing: .manual, floor: 0)
            if let dose = care.taken(sup.id, on: day) {
                return LBPlanStatus(title: title, backing: .manual, met: true, progress: 1, symbol: "pills",
                                    tag: "taken \(Clock.time(dose.time))", supplementID: sup.id)
            }
            let usual = supplementClock.usual(sup, doses: care.doses, now: now)
            return LBPlanStatus(title: title, backing: .manual, met: false, symbol: "pills",
                                tag: usual.map { "usually \(Clock.time(today(minutes: $0)))" }, supplementID: sup.id)
        }
        let backing = chat.planBacking[text] ?? goal?.backing ?? chat.backing(for: text)
        let title = goal?.title ?? LBPlanStatus.label(text, backing: backing, floor: todayTargets.proteinFloor)
        switch backing {
        case .manual:
            return LBPlanStatus(title: title, backing: .manual, met: care.isDone(i, on: day))
        case .protein:
            let p = totalsSoFar(day).protein
            let goal = todayTargets.proteinFloor > 0 ? todayTargets.proteinFloor : todayTargets.protein
            guard goal > 0 else {
                return LBPlanStatus(title: title, backing: .protein, met: false, symbol: "fork.knife", tag: "\(Fmt.n(p)) g so far")
            }
            return LBPlanStatus(title: title, backing: .protein, met: p >= goal, progress: p / goal,
                                symbol: "fork.knife", tag: "\(Fmt.n(p)) / \(Fmt.n(goal)) g")
        case .sleep:
            guard let d = lbBodyToday else {
                return LBPlanStatus(title: title, backing: .sleep, met: false, symbol: "moon", tag: "no sleep data for last night")
            }
            // Only last night's sleep can tick today's item; an older night is shown, labelled, but doesn't tick.
            let current = d.day == day
            return LBPlanStatus(title: title, backing: .sleep, met: current && d.sleepHours >= PlanTargets.sleepHours,
                                progress: d.sleepHours / PlanTargets.sleepHours, symbol: "moon",
                                tag: "from sleep\(lbBodyDayTag) · \(Fmt.hm(d.sleepHours))")
        case .steps:
            guard let steps = lbStepsToday else {
                return LBPlanStatus(title: title, backing: .steps, met: false, symbol: "figure.walk", tag: "no step data today")
            }
            return LBPlanStatus(title: title, backing: .steps, met: Double(steps) >= PlanTargets.steps,
                                progress: Double(steps) / PlanTargets.steps, symbol: "figure.walk", tag: "\(Fmt.n(steps)) steps")
        case .training:
            if let w = workoutsSoFar(day).last {
                return LBPlanStatus(title: title, backing: .training, met: true, progress: 1, symbol: "dumbbell", tag: "\(w.name) · \(w.minutes) min")
            }
            let n = sessionsThisWeek, goal = PlanTargets.sessionsPerWeek
            return LBPlanStatus(title: title, backing: .training, met: n >= goal, progress: Double(n) / Double(goal),
                                symbol: "dumbbell", tag: "\(n) of \(goal) this week")
        case .weigh_in:
            if weighedToday, let w = todayWeight {
                return LBPlanStatus(title: title, backing: .weigh_in, met: true, progress: 1, symbol: "scalemass", tag: "from scale · \(weightUnit.show(w))")
            }
            return LBPlanStatus(title: title, backing: .weigh_in, met: false, progress: 0, symbol: "scalemass", tag: "waiting on scale")
        }
    }

    /// The meal windows `Meal.at` draws, as [start, end) on today. Snacks have two windows and are left out.
    func lbWindow(_ meal: Meal, on date: Date? = nil) -> (start: Date, end: Date)? {
        guard meal != .snack else { return nil }
        let cal = clock.calendar
        var start: Date?, end: Date?
        for q in 0..<(24 * 4) {
            let t = cal.date(bySettingHour: q / 4, minute: (q % 4) * 15, second: 0, of: date ?? clock.now)!
            if Meal.at(t, calendar: cal) == meal {
                if start == nil { start = t }
                end = t.addingTimeInterval(15 * 60)
            }
        }
        guard let start, let end else { return nil }
        return (start, end)
    }

    /// The strip's "next thing": the earliest of the meal due now, the usual lift, tonight's check-in, the next meal,
    /// lights out. nil when nothing is ahead today.
    var lbNext: (value: String, label: String)? {
        let now = clock.now, day = todayKey
        var options: [(Date, String, String)] = []
        let current = Meal.at(now, calendar: clock.calendar)
        if current != .snack, food.entries(on: day, meal: current).isEmpty {
            options.append((now, current.title, "not logged yet"))
        }
        for m in [Meal.breakfast, .lunch, .dinner] where food.entries(on: day, meal: m).isEmpty {
            if let t = usualTime(m), t > now, m != current { options.append((t, m.title, "usually \(Clock.time(t))")) }
        }
        if trainingDue, let r = training.nextRoutine {
            if let t = usualTrainingStart, t > now { options.append((t, r.name, Clock.time(t))) }
            else { options.append((now.addingTimeInterval(1), r.name, "due today")) }
        }
        if care.eveningCheckInDue { options.append((now.addingTimeInterval(2), "Check-in", "tonight")) }
        if !body.days.isEmpty, plannedLightsOut > now { options.append((plannedLightsOut, "Lights out", Clock.time(plannedLightsOut))) }
        return options.min { $0.0 < $1.0 }.map { ($0.1, $0.2) }
    }
}

/// A plan item as the plan block draws it.
struct LBPlanStatus {
    var title: String
    var backing: PlanBacking
    var met: Bool
    /// Fill of the ring while a data-backed item isn't met yet; nil when there's no data to fill it.
    var progress: Double? = nil
    var symbol: String? = nil
    var tag: String? = nil
    var progressDriven = false
    /// Set when the item is one of his supplements: the ring logs or removes today's dose instead of a plan tick.
    var supplementID: String? = nil
    var manualTick: Bool { backing == .manual && !progressDriven }

    /// A shorter label so it fits next to its tag: the protein floor reads the real target, other items lose the
    /// clause after ";" or ":" and the closing full stop.
    static func label(_ text: String, backing: PlanBacking, floor: Double) -> String {
        if backing == .protein, floor > 0 { return "Protein floor \(Fmt.n(floor)) g" }
        var t = text
        if let cut = t.firstIndex(where: { $0 == ";" }) { t = String(t[..<cut]) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).trimmingCharacters(in: .whitespaces)
        if t.hasSuffix(" or more") { t = String(t.dropLast(" or more".count)) }
        return t.replacingOccurrences(of: " hours", with: " h")
    }
}

/// Tick ring: filled accent when done, a progress arc while data fills it, a plain ring when only a tap can tick it.
struct LBTickRing: View {
    var done: Bool
    var progress: Double?
    var dataBacked: Bool
    var size: CGFloat = 22
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            if done {
                Circle().fill(look.accent)
                Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(look.onAccent)
            } else if dataBacked {
                Circle().stroke(look.track, lineWidth: 2)
                if let p = progress, p > 0 {
                    Circle().trim(from: 0, to: max(0.02, min(1, p))).rotation(.degrees(-90))
                        .stroke(look.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            } else {
                Circle().strokeBorder(look.faint, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Where a tick came from: a quiet capsule, not a button.
struct LBSourceTag: View {
    var symbol: String?
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .medium)) }
            Text(text).font(.system(size: 11).monospacedDigit()).lineLimit(1)
        }
        .foregroundStyle(look.mute)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(look.isGlass ? Color.black.opacity(0.05) : Color.white.opacity(0.06)))
        .fixedSize()
    }
}

/// Orb + one faint line saying where a block came from.
struct LBProvenance: View {
    var text: String
    var state: OrbState = .idle
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 8) {
            OrbView(state: state, size: 20)
            Text(text).font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(1)
        }
    }
}
