import SwiftUI

/// Round 2 Today: a one-line brief (plus the adjustment card only when there is one), the plan with data-backed items
/// ticking themselves, then recovery/strain and nutrition. The orb isn't in the header: each option puts Ask in the tab bar.
struct R2Today: View {
    var option: R2Option
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 22) {
            PageHeader(title: "Today", subtitle: store.clock.dayTitle + (store.isEvening(at: store.now) ? " · evening" : ""), showOrb: false)
            R2BriefLine()
            R2PlanChecklist()
            if let d = store.body.today {
                HStack(spacing: 12) {
                    LiveRecoveryCard(day: d)
                    LiveStrainCard(day: d)
                }
            }
            NutritionPanel()
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Pinned from Ask")
                WeightTrendPanel()
            }
        }
    }
}

// MARK: Brief: one line

struct R2BriefLine: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let adj = store.brief.adjustment
        let open = adj != nil && store.movedWorkoutToday == nil && store.lightsOutShift == 0
            && store.body.plan.declined[store.todayKey] == nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                OrbView(state: .idle, size: 22).padding(.top, 2)
                Text(line).font(.system(size: 19, design: .serif)).foregroundStyle(look.ink).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if open, let adj {
                AdjustmentCard(adjustment: adj, onDecline: { store.decline(adj) }, onApprove: { store.approve(adj) })
            }
        }
        .padding(.horizontal, 4)
    }

    /// One sentence from the data. Morning leads with the night; evening with the day so far.
    var line: String {
        guard let d = store.body.today else { return "No sleep data for last night." }
        let h = store.normal { $0.hrv }
        let hrv = d.hrv < h.lo ? "HRV below your normal" : (d.hrv > h.hi ? "HRV above your normal" : "HRV in your normal")
        if store.isEvening(at: store.now) {
            let m = store.totalsSoFar(store.todayKey)
            let gap = store.food.targets.proteinFloor - m.protein
            let lights = "Lights out by \(Clock.time(store.plannedLightsOut))."
            return gap > 0 ? "\(Fmt.n(gap)) g of protein to go and \(Fmt.n(d.steps)) steps so far. \(lights)"
                           : "Protein floor met and \(Fmt.n(d.steps)) steps. \(lights)"
        }
        return "\(Fmt.hm(d.sleepHours)) asleep, recovery \(Fmt.n(d.recovery))%, \(hrv)."
    }
}

// MARK: Plan: data ticks itself

/// The commandments as today's plan. Items the data can prove (food log, sleep, steps, workouts, scale) tick themselves
/// and carry a small source tag; the rest stay tap-to-tick.
struct R2PlanChecklist: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    struct Row { var title: String; var auto: Auto? }
    struct Auto { var met: Bool; var progress: Double; var symbol: String; var tag: String }

    var body: some View {
        let day = store.todayKey
        let rows = store.care.commandments.enumerated().map { Row(title: short($0.element), auto: store.r2Auto($0.element)) }
        let done = rows.indices.filter { rows[$0].auto?.met ?? store.care.isDone($0, on: day) }.count
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Plan", detail: "\(done) of \(rows.count) · data ticks itself")
            Panel(padding: 14) {
                ForEach(rows.indices, id: \.self) { i in
                    let r = rows[i]
                    if let a = r.auto {
                        line(title: r.title, done: a.met, auto: a)
                    } else {
                        Button { withAnimation(.snappy) { store.care.toggle(i, on: day) } } label: {
                            line(title: r.title, done: store.care.isDone(i, on: day), auto: nil)
                        }
                        .buttonStyle(.plain)
                    }
                    if i < rows.count - 1 { Rule(inset: 34) }
                }
            }
        }
    }

    func line(title: String, done: Bool, auto: Auto?) -> some View {
        HStack(spacing: 12) {
            mark(done: done, auto: auto)
            Text(title).font(.system(size: 15)).foregroundStyle(done ? look.mute : look.ink).lineLimit(1)
            Spacer(minLength: 6)
            if let auto { SourceTag(symbol: auto.symbol, text: auto.tag) }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    @ViewBuilder func mark(done: Bool, auto: Auto?) -> some View {
        ZStack {
            if done {
                Circle().fill(look.accent)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent)
            } else if let auto {
                // Not met yet: the ring fills from the data. Nothing to tap.
                Circle().stroke(look.track, lineWidth: 2)
                Circle().trim(from: 0, to: max(0.02, min(1, auto.progress))).rotation(.degrees(-90))
                    .stroke(look.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            } else {
                Circle().strokeBorder(look.faint, lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
    }

    /// Shorter labels so each fits on one line next to its tag.
    func short(_ c: String) -> String {
        let t = c.lowercased()
        if t.contains("protein") { return "Protein floor \(Fmt.n(store.food.targets.proteinFloor)) g" }
        if t.contains("sleep") { return "Sleep 7.5 h" }
        if t.contains("steps") { return "Walk 8–10k steps" }
        if t.contains("lift") { return "Lift 4× a week" }
        if t.contains("weigh") { return "Weigh in" }
        return c.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}


extension AppStore {
    /// Data-backed status of a commandment, or nil when only a tap can tick it.
    func r2Auto(_ c: String) -> R2PlanChecklist.Auto? {
        let t = c.lowercased()
        let day = todayKey
        if t.contains("protein") {
            let p = totalsSoFar(day).protein, f = food.targets.proteinFloor
            return R2PlanChecklist.Auto(met: p >= f, progress: p / f, symbol: "fork.knife", tag: "\(Fmt.n(p)) / \(Fmt.n(f)) g")
        }
        if t.contains("sleep"), let d = body.today {
            return R2PlanChecklist.Auto(met: d.sleepHours >= PlanTargets.sleepHours, progress: d.sleepHours / PlanTargets.sleepHours,
                        symbol: "moon", tag: "from sleep · \(Fmt.hm(d.sleepHours))")
        }
        if t.contains("steps"), let d = body.today {
            return R2PlanChecklist.Auto(met: Double(d.steps) >= PlanTargets.steps, progress: Double(d.steps) / PlanTargets.steps,
                        symbol: "figure.walk", tag: "\(Fmt.n(d.steps)) steps")
        }
        if t.contains("lift") {
            if let w = workoutsSoFar(day).last {
                return R2PlanChecklist.Auto(met: true, progress: 1, symbol: "dumbbell", tag: "\(w.name) · \(w.minutes) min")
            }
            let n = sessionsThisWeek
            return R2PlanChecklist.Auto(met: n >= PlanTargets.sessionsPerWeek, progress: Double(n) / Double(PlanTargets.sessionsPerWeek),
                        symbol: "dumbbell", tag: "\(n) of \(PlanTargets.sessionsPerWeek) this week")
        }
        if t.contains("weigh") {
            if weighedToday, let w = todayWeight {
                return R2PlanChecklist.Auto(met: true, progress: 1, symbol: "scalemass", tag: "from scale · \(Fmt.one(w)) lb")
            }
            return R2PlanChecklist.Auto(met: false, progress: 0, symbol: "scalemass", tag: "waiting on scale")
        }
        return nil
    }

    /// Plan items done today: data-backed ones from the data, the rest from taps.
    var r2PlanDone: Int {
        care.commandments.indices.filter { i in r2Auto(care.commandments[i])?.met ?? care.isDone(i, on: todayKey) }.count
    }
}

/// Where a tick came from: a quiet tag, not a button.
struct SourceTag: View {
    var symbol: String
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .medium))
            Text(text).font(.system(size: 11).monospacedDigit()).lineLimit(1)
        }
        .foregroundStyle(look.mute)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(look.isGlass ? Color.black.opacity(0.05) : Color.white.opacity(0.06)))
        .fixedSize()
    }
}
