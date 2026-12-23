import SwiftUI
import Charts

// H-1 · H-2 · H-3: the Coach reaching the user outside the app (lock screen, notification actions, Live Activity).

/// Long-press on a notification: the lock screen blurs behind, the notification grows with its custom content,
/// and its actions sit underneath in a separate menu.
struct L4ExpandedNotification<Custom: View>: View {
    var time: String
    var title: String
    var bodyText: String
    var when: String
    var actions: [(label: String, symbol: String)]
    @ViewBuilder var custom: Custom
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            LockScreen(time: time, date: store.clock.dayTitle, dim: true) { EmptyView() }
                .blur(radius: 5)
                .overlay(Color.black.opacity(0.18).ignoresSafeArea())
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                Platter {
                    HStack(alignment: .center, spacing: 10) {
                        LifeIcon(size: 30)
                        Text("Life").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                        Spacer()
                        Text(when).font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                    }
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).padding(.top, 12)
                    Text(bodyText).font(.system(size: 16)).foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
                    custom.padding(.top, 14)
                }
                VStack(spacing: 0) {
                    ForEach(actions.indices, id: \.self) { i in
                        HStack {
                            Text(actions[i].label).font(.system(size: 17)).foregroundStyle(.white)
                            Spacer()
                            Image(systemName: actions[i].symbol).font(.system(size: 17)).foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(.horizontal, 18).frame(height: 52)
                        if i < actions.count - 1 { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.3)))
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.ultraThinMaterial))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
                .padding(.trailing, 110)
                Spacer(minLength: 0).frame(maxHeight: 70)
            }
            .padding(.horizontal, 14)
            .environment(\.colorScheme, .dark)
        }
        .statusBarHidden(true)
    }
}

// MARK: H-1 · 7:05 AM morning brief

struct L4MorningBriefLock: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let f = L4Facts(store)
        let routine = f.todayRoutine?.name ?? "today's session"
        let rec = "Recovery \(Fmt.n(f.recovery))%"
        if f.proposesLighter, let l = f.lighter {
            L4ExpandedNotification(time: "7:05", title: "Morning brief",
                                   bodyText: "\(rec), \(Fmt.n(f.recoveryBelowAverage)) under your 30-day average. I'd make \(routine) lighter: \(l.after) sets instead of \(l.before). Approve?",
                                   when: "now", actions: [("Approve", "checkmark"), ("Keep plan", "arrow.uturn.backward")]) {
                L4LighterTable(rows: l.rows)
            }
        } else {
            L4ExpandedNotification(time: "7:05", title: "Morning brief",
                                   bodyText: "\(rec), about your average, so \(routine) as written. Protein was under \(Fmt.n(f.proteinFloor)) g on \(f.proteinWeekUnder) of the last 7 days. Add a 4 PM Core Power to today?",
                                   when: "now", actions: [("Approve", "checkmark"), ("Keep plan", "arrow.uturn.backward")]) {
                L4ProteinWeekBars(days: f.proteinWeek, floor: f.proteinFloor, add: f.shake?.protein ?? 42)
            }
        }
    }
}

/// Notification content: protein for the last 7 days against the floor.
struct L4ProteinWeekBars: View {
    var days: [(day: Date, protein: Double)]
    var floor: Double
    var add: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Protein, last 7 days · line \(Fmt.n(floor)) g").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text("avg \(Fmt.n(days.map(\.protein).reduce(0, +) / Double(max(1, days.count)))) g").font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
            Chart {
                ForEach(days.indices, id: \.self) { i in
                    BarMark(x: .value("Day", Clock.format(days[i].day, "EEEEE") + "\(i)"), y: .value("g", days[i].protein), width: .ratio(0.55))
                        .foregroundStyle(days[i].protein >= floor ? Color(hex: 0xE07AB4) : Color(hex: 0xE07AB4, 0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                RuleMark(y: .value("Floor", floor))
                    .foregroundStyle(.white.opacity(0.55)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))

            }
            .chartXAxis {
                AxisMarks { v in
                    AxisValueLabel { if let s = v.as(String.self) { Text(String(s.prefix(1))).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) } }
                }
            }
            .chartYAxis(.hidden)
            .chartYScale(domain: 0 ... max(floor + 30, days.map(\.protein).max() ?? 0))
            .frame(height: 84)
            Text("A Core Power adds \(Fmt.n(add)) g.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// Notification content: sets per exercise, before → after.
struct L4LighterTable: View {
    var rows: [(String, Int, Int)]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                HStack {
                    Text(rows[i].0).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    if rows[i].1 != rows[i].2 {
                        Text("\(rows[i].1)").font(.system(size: 14).monospacedDigit()).foregroundStyle(.white.opacity(0.4)).strikethrough()
                        Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                    }
                    Text("\(rows[i].2) sets").font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                }
                .padding(.vertical, 6)
                if i < rows.count - 1 { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 0.5) }
            }
        }
    }
}

// MARK: H-2 · 4:00 PM protein nudge

struct L4ProteinNudgeLock: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let f = L4Facts(store)
        let shake = f.shake?.protein ?? 42
        let afterDinner = f.proteinLeftAtFour - f.dinnerProtein
        let close = afterDinner <= 0 ? "Your dinners average \(Fmt.n(f.dinnerProtein)) g, which covers it."
            : "Your dinners average \(Fmt.n(f.dinnerProtein)) g, leaving you \(Fmt.n(afterDinner)) g short. A Core Power (\(Fmt.n(shake)) g) covers the rest."
        L4ExpandedNotification(time: "4:00", title: "\(Fmt.n(f.proteinLeftAtFour)) g protein left",
                               bodyText: close, when: "now",
                               actions: [("Log Core Power", "plus.circle"), ("Later", "clock")]) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.n(f.proteinAtFour)).font(.system(size: 30, design: .serif)).foregroundStyle(.white)
                    Text("of \(Fmt.n(f.proteinFloor)) g so far").font(.system(size: 14)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Text("Breakfast, lunch").font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                }
                Ticks(value: f.proteinAtFour, target: f.proteinFloor, color: Color(hex: 0xE07AB4), count: 36, height: 12)
                Text("Log Core Power saves it to Snack. The app doesn't open.")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).padding(.top, 2)
            }
        }
    }
}

// MARK: H-3 · at the gym, Live Activity on the lock screen

struct L4GymLiveActivity: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        LockScreen(time: "5:52", date: store.clock.dayTitle) {
            VStack(spacing: 10) {
                Spacer().frame(height: 250)
                L4LiveActivity()
            }
        }
    }
}

struct L4LiveActivity: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let f = L4Facts(store)
        if let w = store.training.active, let ex = w.exercises.first, let ci = ex.currentSetIndex {
            let working = ex.sets.filter { !$0.warmup }
            let setNo = ex.sets[..<ci].filter { !$0.warmup }.count + 1
            let next = ex.sets[ci]
            let cue = f.cue(for: ex.name, before: w.start)
            let raised = cue.map { $0.hitAll && !f.proposesLighter } ?? false
            let last = cue.map { c in
                Set(c.last.map(\.text)).count == 1 ? "\(c.last[0].text) on all \(c.last.count) sets" : c.last.map(\.text).joined(separator: ", ")
            } ?? ""
            let line = cue.map { c in
                raised ? "Last time \(last). Try \(Fmt.load(c.target)) × \(c.reps)."
                    : "Last time \(last). Hold \(Fmt.load(next.weight)) today."
            } ?? "First time on this lift."
            Platter {
                HStack(spacing: 8) {
                    LifeIcon(size: 22)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text("\(w.name) · \(LiveWorkoutCapsule.clock(Int(store.clock.map(ctx.date).timeIntervalSince(w.start))))")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer()
                    Text("\(w.doneSets) of \(w.totalSets) sets").font(.system(size: 13).monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                }
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(ex.name) · set \(setNo) of \(working.count)").font(.system(size: 14)).foregroundStyle(.white.opacity(0.65))
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(Fmt.load(next.weight)) × \(next.reps)").font(.system(size: 34, design: .serif)).foregroundStyle(.white)
                            Text("next").font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let left = max(0, (store.training.restEndsAt ?? ctx.date).timeIntervalSince(ctx.date))
                        VStack(spacing: 4) {
                            CountdownRing(remaining: left / max(1, store.training.restDuration), label: "", size: 46)
                                .overlay(Text(LiveWorkoutCapsule.clock(Int(left))).font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.white))
                            Text("Rest").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
                .padding(.top, 12)
                HStack(alignment: .top, spacing: 10) {
                    OrbView(state: .idle, size: 20, animated: false).padding(.top, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line).font(.system(size: 15)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        if raised, let c = cue {
                            Text("Raised from \(Fmt.load(c.target - 5)) · inside your ±10% limit")
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 14)
                HStack(spacing: 10) {
                    if raised { pill("Undo", "arrow.uturn.backward") }
                    pill("Hold to log", "mic.fill")
                    Spacer(minLength: 0)
                    Text("Skip rest").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
                .padding(.top, 14)
            }
        }
    }
    func pill(_ t: String, _ s: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: s).font(.system(size: 13, weight: .medium))
            Text(t).font(.system(size: 14, weight: .medium))
        }
        .foregroundStyle(.white).padding(.horizontal, 13).frame(height: 36)
        .background(Capsule().fill(Color.white.opacity(0.14)))
    }
}
