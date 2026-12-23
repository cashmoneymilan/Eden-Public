import SwiftUI
import Charts

// H-4 · H-5 (proactive day, in the app), I-1 · I-2 (what Coach can do / did), J-1 · J-2 (Coach notices).

// MARK: Shared pieces

/// How a change reached the user: asked first, done inside his limits and told after, or unchanged.
enum L4Tag {
    case needsOK, withinLimits, same, approved, nudge, logged, waiting

    func text(_ detail: String? = nil) -> String {
        switch self {
        case .needsOK: return "Needs your OK"
        case .withinLimits: return detail ?? "Changed · inside your limits"
        case .same: return detail ?? "Same as usual"
        case .approved: return detail ?? "Asked first · you approved"
        case .nudge: return detail ?? "Nudge"
        case .logged: return detail ?? "Logged"
        case .waiting: return detail ?? "Asked · waiting for you"
        }
    }
}

struct L4TagView: View {
    var tag: L4Tag
    var detail: String? = nil
    @Environment(\.look) var look
    var body: some View {
        let color: Color = switch tag {
        case .needsOK, .waiting: look.amber
        case .withinLimits, .approved, .logged: look.accentInk
        case .same, .nudge: look.mute
        }
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(tag.text(detail)).font(.system(size: 12, weight: .medium)).foregroundStyle(color)
        }
    }
}

/// Back chevron + optional trailing glass button, for pushed pages in these frames.
struct L4NavBar: View {
    var back: String
    var trailing: String? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                Text(back).font(.system(size: 17))
            }
            .foregroundStyle(look.ink).padding(.horizontal, 14).frame(height: 44)
            .glassEffect(.regular.interactive(), in: .capsule)
            Spacer()
            if let trailing {
                Image(systemName: trailing).font(.system(size: 16, weight: .medium)).foregroundStyle(look.ink)
                    .frame(width: 44, height: 44).glassEffect(.regular.interactive(), in: .circle)
            }
        }
        .padding(.horizontal, 16)
    }
}

// MARK: H-4 · 10 PM, tomorrow's plan

struct L4TomorrowPlan: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    struct Row: Identifiable {
        var id: String { title }
        var symbol: String
        var title: String
        var detail: String?
        var tag: L4Tag
        var tagDetail: String? = nil
        var why: String
    }

    var body: some View {
        let f = L4Facts(store)
        let rows = makeRows(f)
        let tomorrow = store.clock.day(1)
        let needs = rows.filter { $0.tag == .needsOK }.count
        VStack(spacing: 0) {
            L4NavBar(back: "Today").padding(.top, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DetailHeader(title: "Tomorrow", subtitle: "\(Clock.format(tomorrow, "EEEE, MMMM d")) · plan ready at 10:00 PM")
                    VStack(alignment: .leading, spacing: 10) {
                        R2Provenance(text: "Eden made this · looked at training, food, sleep")
                        Text("\(f.tomorrowRoutine?.name ?? "Rest day"), lights out \(Clock.time(f.lightsOut)).")
                            .font(.system(size: 23, design: .serif)).foregroundStyle(look.ink)
                        Text(needs == 0 ? "Nothing here needs your OK. Changes inside your limits are marked."
                             : "\(needs == 1 ? "One change needs" : "\(needs) changes need") your OK. The rest is inside the limits you set.")
                            .font(.system(size: 15)).foregroundStyle(look.ink.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
                    }
                    Panel(padding: 16) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                            L4PlanLine(row: r)
                            if i < rows.count - 1 { Rule(inset: 34) }
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 10) {
                Button("Adjust") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Approve all") {}.buttonStyle(RelayButton(kind: .primary, full: true))
            }
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 8)
        }
        .background(PageBackground())
    }

    func makeRows(_ f: L4Facts) -> [Row] {
        var out: [Row] = []
        if let r = f.tomorrowRoutine {
            out.append(Row(symbol: "dumbbell", title: "\(r.name) at about \(f.usualStart.map(Clock.time) ?? "your usual time")",
                           detail: nil, tag: .same, tagDetail: "Next in your rotation · \(r.totalSets) sets",
                           why: "Time is the average of your last 8 starts."))
            for e in r.exercises.prefix(2) {
                guard let c = f.cue(for: e.name) else { continue }
                let top = c.last.compactMap(\.weight).max() ?? c.target
                let lastText = Set(c.last.map(\.text)).count == 1 ? "\(c.last[0].text) on all \(c.last.count) sets"
                    : c.last.map { "\($0.reps)" }.joined(separator: ", ") + " reps at \(Fmt.load(top))"
                let when = "Last time, " + Clock.format(c.lastDate, "MMM d")
                if c.target > top {
                    let pct = (c.target - top) / top * 100
                    out.append(Row(symbol: "arrow.up.right", title: "\(e.name) \(Fmt.load(top)) → \(Fmt.load(c.target)) × \(c.reps)", detail: nil,
                                   tag: .withinLimits, tagDetail: String(format: "+%.0f%% · inside your ±10%%", pct),
                                   why: "\(when): \(lastText)."))
                } else {
                    out.append(Row(symbol: "equal", title: "\(e.name) stays at \(Fmt.load(top)) × \(c.reps)", detail: nil,
                                   tag: .same, tagDetail: "Held, no jump",
                                   why: "\(when): \(lastText)."))
                }
            }
        }
        let floor = Fmt.n(f.proteinFloor)
        out.append(Row(symbol: "fork.knife", title: "Core Power at 4 PM, every day", detail: nil,
                       tag: .needsOK,
                       why: "Was today only. Today \(Fmt.n(f.proteinToday)) g with it; under \(floor) g on \(f.proteinWeekUnder) of the 7 days before."))
        let wake = Clock.time(store.usualWake)
        out.append(Row(symbol: "bed.double", title: "Lights out \(Clock.time(f.lightsOut))", detail: nil,
                       tag: f.lightsOutShift > 0 ? .withinLimits : .same,
                       tagDetail: f.lightsOutShift > 0 ? "\(f.lightsOutShift) min earlier" : "Same as usual",
                       why: "7.5 h of sleep before your usual \(wake) wake, plus 30 min."))
        return out
    }
}

struct L4PlanLine: View {
    var row: L4TomorrowPlan.Row
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: row.symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(look.mute)
                .frame(width: 22).padding(.top, 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = row.detail { Text(d).font(TypeScale.label).foregroundStyle(look.mute) }
                L4TagView(tag: row.tag, detail: row.tagDetail)
                Text(row.why).font(TypeScale.label).foregroundStyle(look.faint).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }
}

// MARK: H-5 · weekly review, started by Coach

struct L4WeeklyReview: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let f = L4Facts(store)
        let w = f.week
        let trend = w.trendChange
        let story = storyLine(f, w)
        R2AskScaffold {
            R2CoachTurn(provenance: "Started by Eden · your weekly review",
                        verdict: story.0, bodyText: story.1.isEmpty ? nil : story.1) {
                R2ChatBlock(title: "Week of \(w.weekTitle)", basedOn: nil) {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                        GridRow {
                            MiniStat(label: "Sessions", value: "\(f.weekSessions)", target: "\(PlanTargets.sessionsPerWeek)")
                            MiniStat(label: "Sleep", value: Fmt.hm(f.weekSleep), color: Domain.sleep(look),
                                     note: "\(f.weekNightsOver75) of 7 nights 7.5 h+")
                        }
                        GridRow {
                            MiniStat(label: "Protein floor", value: "\(7 - f.proteinWeekUnder)", target: "7 days", color: Domain.protein(look),
                                     note: "avg \(Fmt.n(f.proteinWeekAvg)) g", noteGood: f.proteinWeekUnder > 3 ? false : nil)
                            MiniStat(label: "Weight", value: trend.map { Fmt.delta($0) } ?? "–", unit: "lb",
                                     note: "goal \(Fmt.delta(w.goalRate, digits: 2)) a week")
                        }
                    }
                }
                if let p = proposal(w) {
                    ProposalCardView(proposal: p)
                } else {
                    Text("No target change this week.").font(TypeScale.secondary).foregroundStyle(look.mute)
                }
            }
        }
    }

    func storyLine(_ f: L4Facts, _ w: WeeklyReport) -> (String, String) {
        let sessions = "\(f.weekSessions) of \(PlanTargets.sessionsPerWeek) sessions"
        let weight = w.trendChange.map { $0 < 0 ? "weight down \(Fmt.one(-$0)) lb" : "weight up \(Fmt.one($0)) lb" } ?? "no weight trend yet"
        let verdict = "\(sessions.prefix(1).uppercased() + sessions.dropFirst()), \(weight). Protein fell short on \(f.proteinWeekUnder) of 7 days."
        var body = ""
        if let c = w.trendChange, let e = w.expenditure, let i = w.avgIntake {
            _ = c
            _ = (e, i)
        }

        return (verdict, body)
    }

    func proposal(_ w: WeeklyReport) -> Proposal? {
        guard let new = w.proposal else { return nil }
        let old = w.current
        var rows = [Proposal.Row(label: "Calories", old: "\(Fmt.n(old.kcal)) kcal", new: "\(Fmt.n(new.kcal)) kcal")]
        if new.carbs != old.carbs { rows.append(.init(label: "Carbs", old: "\(Fmt.n(old.carbs)) g", new: "\(Fmt.n(new.carbs)) g")) }
        return Proposal(kind: .target, title: "Calories \(Fmt.n(old.kcal)) → \(Fmt.n(new.kcal)) a day", rows: rows,
                        note: "You ate \(Fmt.n(w.avgIntake ?? 0)) kcal a day on \(w.completeCount) fully logged days, so you burn about \(Fmt.n(((w.expenditure ?? 0) / 10).rounded() * 10)). Moves at most 200 a week; protein stays \(Fmt.n(old.protein)) g.",
                        payload: .target(TargetsChange(old: old, new: new)))
    }
}

// MARK: I-1 · what Coach can do on its own

enum L4Mode: String, CaseIterable { case ask = "Ask first", tell = "Tell me after", off = "Off" }

struct L4GuardrailsSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let trusted = store.food.savedMeals.filter { store.food.isTrusted($0.key) }.count
        VStack(spacing: 0) {
            L4NavBar(back: "Eden").padding(.top, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DetailHeader(title: "What Eden can do", subtitle: "On its own, inside these limits. All of it is logged.")
                    Panel(padding: 14) {
                        area("Logging")
                        rule("Save trusted logs on their own", "Meals approved 5+ times · \(trusted) so far", .tell)
                        Rule().padding(.vertical, 4)
                        area("Workouts")
                        rule("Change sets or weights up to 10%", "Today's session only", .tell)
                        rule("Move a session within the week", nil, .ask)
                        Rule().padding(.vertical, 4)
                        area("Food targets")
                        rule("Calories, protein and the floor", nil, .ask)
                        Rule().padding(.vertical, 4)
                        area("Supplements")
                        rule("Add, remove or change a dose", nil, .ask)
                        Rule().padding(.vertical, 4)
                        area("Nudges")
                        HStack {
                            Text("Up to 2 a day").font(TypeScale.body).foregroundStyle(look.ink)
                            Spacer()
                            Stepper("", value: .constant(2), in: 0...5).labelsHidden().fixedSize().controlSize(.small)
                        }
                        .padding(.vertical, 4)
                        HStack {
                            Text("Quiet hours").font(TypeScale.body).foregroundStyle(look.ink)
                            Spacer()
                            Text("10 PM – 7 AM").font(.system(size: 16).monospacedDigit()).foregroundStyle(look.mute)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
                        }
                        .padding(.vertical, 6)
                    }
                    Text("Eden reads only Life's own data. No calendar, weather or location. It never deletes anything.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .background(PageBackground())
    }

    func area(_ title: String) -> some View {
        Text(title).font(TypeScale.section).foregroundStyle(look.ink).padding(.top, 6).padding(.bottom, 2)
    }

    func rule(_ title: String, _ detail: String?, _ mode: L4Mode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(TypeScale.secondary).foregroundStyle(look.ink)
                if let detail { Text(detail).font(TypeScale.caption).foregroundStyle(look.mute) }
            }
            Picker(title, selection: .constant(mode)) {
                ForEach(L4Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

// MARK: I-2 · what Coach did today

struct L4ActivityEntry: Identifiable {
    var id: String { time + title }
    var time: String
    var tag: L4Tag
    var tagDetail: String? = nil
    var title: String
    var why: String
    var sources: [(String, String)]
    var trailing: Trailing
    enum Trailing { case undo, none, text(String), review }
}

extension L4Facts {
    /// Today's actions in this storyboard, newest last. Every figure is the store's.
    var activity: [L4ActivityEntry] {
        var out: [L4ActivityEntry] = []
        let routine = todayRoutine?.name ?? "Today's session"
        if proposesLighter, let l = lighter {
            out.append(.init(time: "7:05 AM", tag: .approved, tagDetail: "Asked first · you approved 7:06",
                             title: "\(routine): \(l.after) sets instead of \(l.before)",
                             why: "Recovery \(Fmt.n(recovery))%, \(Fmt.n(recoveryBelowAverage)) under your 30-day average. Fewer sets is more than a 10% change, so it asked.",
                             sources: [("Recovery", "bolt.heart")], trailing: .text("Session done")))
        } else {
            out.append(.init(time: "7:05 AM", tag: .approved, tagDetail: "Asked first · you approved 7:06",
                             title: "Added a 4 PM Core Power to today",
                             why: "Protein under \(Fmt.n(proteinFloor)) g on \(proteinWeekUnder) of the last 7 days. Food changes always ask.",
                             sources: [("Food diary", "fork.knife")], trailing: .text("Done today")))
        }
        out.append(.init(time: "4:00 PM", tag: .nudge, tagDetail: "Nudge 1 of 2",
                         title: "\(Fmt.n(proteinLeftAtFour)) g protein left",
                         why: "\(Fmt.n(proteinAtFour)) g by 4 PM; your dinners average \(Fmt.n(dinnerProtein)) g.",
                         sources: [("Food diary", "fork.knife")], trailing: .none))
        if let s = shake {
            out.append(.init(time: "4:01 PM", tag: .logged, tagDetail: "You tapped Log in the notification",
                             title: "Core Power saved to Snack",
                             why: "\(Fmt.n(s.kcal)) kcal · \(Fmt.n(s.protein)) g protein, from the lock screen.",
                             sources: [("Sample library", "books.vertical")], trailing: .undo))
        }
        if let w = t.workouts(on: clock.todayKey).first(where: { $0.end != nil }), let ex = w.exercises.first,
           let c = cue(for: ex.name, before: w.start), c.hitAll, !proposesLighter {
            let top = c.last.compactMap(\.weight).max() ?? c.target
            out.append(.init(time: "5:52 PM", tag: .withinLimits, tagDetail: String(format: "On its own · told you after (+%.0f%%)", (c.target - top) / top * 100),
                             title: "\(ex.name) \(Fmt.load(top)) → \(Fmt.load(c.target)) for sets 2–\(ex.workingSets.count)",
                             why: "Last \(w.name), \(Clock.format(c.lastDate, "EEEE")): \(c.last[0].text) on all \(c.last.count) sets.",
                             sources: [("Training", "dumbbell")], trailing: .text("Sets done")))
        }
        if let tr = tomorrowRoutine {
            out.append(.init(time: "10:00 PM", tag: .waiting, title: "Tomorrow's plan: \(tr.name), lights out \(Clock.time(lightsOut))",
                             why: "Needs your OK: the 4 PM Core Power every day.",
                             sources: [("Training", "dumbbell"), ("Food diary", "fork.knife")], trailing: .review))
        }
        return out
    }
}

struct L4ActivityLog: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let entries = L4Facts(store).activity
        VStack(spacing: 0) {
            L4NavBar(back: "Eden").padding(.top, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DetailHeader(title: "What Eden did", subtitle: "\(store.clock.dayTitle) · \(entries.count) actions, newest last")
                    Panel(padding: 14) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                            L4ActivityRow(entry: e)
                            if i < entries.count - 1 { Rule(inset: 68) }
                        }
                    }
                    Text("Undo puts back exactly what was there before. A finished workout's sets stay as you did them.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .background(PageBackground())
    }
}

struct L4ActivityRow: View {
    var entry: L4ActivityEntry
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(entry.time).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                .lineLimit(1).fixedSize().frame(width: 56, alignment: .leading).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                L4TagView(tag: entry.tag, detail: entry.tagDetail)
                Text(entry.title).font(.system(size: 16, weight: .medium)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entry.why).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(entry.sources.indices, id: \.self) { i in Chip(text: entry.sources[i].0, symbol: entry.sources[i].1) }
                    Spacer(minLength: 0)
                    trailing
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 11)
    }
    @ViewBuilder var trailing: some View {
        switch entry.trailing {
        case .undo: Text("Undo").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
        case .review: Text("Review").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
        case .text(let t): Text(t).font(TypeScale.caption).foregroundStyle(look.faint)
        case .none: EmptyView()
        }
    }
}

// MARK: J-1 · a pattern Coach found

extension L4Facts {
    struct LiftPoint: Identifiable { var id: Date { date }; var date: Date; var sleep: Double; var short: Bool; var lift: String }

    /// Each finished session before today: sleep the night before, and whether the main lift's last set came up short.
    var mainLiftPoints: [LiftPoint] {
        t.finished.filter { $0.name != TrainingModel.looseName && clock.offset(of: $0.start) < 0 }.compactMap { w in
            guard let d = store.body.day(Clock.key(w.start)), let e = w.exercises.first,
                  let target = t.routines.flatMap(\.exercises).first(where: { $0.name == e.name })?.reps,
                  let last = e.sets.last(where: { $0.done && !$0.warmup }) else { return nil }
            return LiftPoint(date: w.start, sleep: d.sleepHours, short: last.reps < target, lift: e.name)
        }
    }
}

struct L4PatternCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let f = L4Facts(store)
        let lift = f.mainLiftPoints
        let ls = lift.filter { $0.sleep < 7 }, ll = lift.filter { $0.sleep >= 7 }
        let la = ls.filter(\.short).count, lb = ll.filter(\.short).count
        let liftFound = ls.count >= 3 && Double(la) / Double(max(1, ls.count)) - Double(lb) / Double(max(1, ll.count)) >= 0.25
        R2AskScaffold {
            if liftFound {
                R2CoachTurn(provenance: "Eden noticed this · 9:50 PM, before lights out",
                            verdict: "Your main lift's last set comes up short more often after nights under 7 hours.",
                            bodyText: "\(la) of \(ls.count) sessions after a night under 7 hours, against \(lb) of \(ll.count) after 7 hours or more. Only \(lift.count) sessions, so it's a hint, not a rule.",
                            followUps: ["Show the \(lift.count) sessions", "Not useful"]) {
                    R2ChatBlock(title: "Main lift's last set, by sleep the night before",
                                basedOn: "\(lift.count) sessions · sleep from your tracker, reps from Training",
                                actions: [("bell", "Remind me at \(Clock.time(f.lightsOut.addingTimeInterval(-15 * 60)))"), ("pin", "Pin")]) {
                        L4SleepRepsChart(points: lift)
                    }
                }
            } else {
                let nights = f.bedtimeNights
                let late = nights.filter { $0.bedHour >= 23 }, early = nights.filter { $0.bedHour < 23 }
                let a = late.filter { $0.sleep < 7 }.count, b = early.filter { $0.sleep < 7 }.count
                let avgLate = late.map(\.sleep).reduce(0, +) / Double(max(1, late.count))
                let avgEarly = early.map(\.sleep).reduce(0, +) / Double(max(1, early.count))
                R2CoachTurn(provenance: "Eden noticed this · 9:50 PM, before lights out",
                            verdict: "In bed after 11, you usually sleep under 7 hours.",
                            bodyText: "\(a) of \(late.count) nights in bed after 11 PM ended under 7 hours, against \(b) of \(early.count) nights before 11. That's \(Fmt.hm(avgLate)) against \(Fmt.hm(avgEarly)) on average, over the last \(nights.count) nights. Lights out \(Clock.time(f.lightsOut)) tonight keeps you on the good side.",
                            followUps: ["Show the \(nights.count) nights", "Not useful"]) {
                    R2ChatBlock(title: "Time in bed vs. hours asleep",
                                basedOn: "\(nights.count) nights · bedtime and sleep from your tracker",
                                actions: [("bell", "Remind me at \(Clock.time(f.lightsOut.addingTimeInterval(-15 * 60)))"), ("pin", "Pin")]) {
                        L4BedtimeChart(nights: nights)
                        HStack(spacing: 16) {
                            legend(look.amber, "Under 7 h")
                            legend(look.ink.opacity(0.55), "7 h or more")
                            Spacer()
                        }
                        .padding(.top, 10)
                    }
                }
            }
        }
    }
    func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(TypeScale.caption).foregroundStyle(look.mute) }
    }
}

extension L4Facts {
    struct Night: Identifiable { var id: DayKey; var bedHour: Double; var sleep: Double }
    /// The last 30 nights (the night before each day), bedtime as hours after midnight of the evening (22.5 = 10:30 PM).
    var bedtimeNights: [Night] {
        store.body.days.suffix(30).map { d in
            let c = clock.calendar.dateComponents([.hour, .minute], from: d.bedtime)
            var h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
            if h < 12 { h += 24 }
            return Night(id: d.day, bedHour: h, sleep: d.sleepHours)
        }
    }
}

struct L4BedtimeChart: View {
    var nights: [L4Facts.Night]
    @Environment(\.look) var look
    var body: some View {
        let lo = (nights.map(\.bedHour).min() ?? 22) - 0.15, hi = (nights.map(\.bedHour).max() ?? 24) + 0.15
        Chart {
            RuleMark(x: .value("11 PM", 23.0)).foregroundStyle(look.faint).lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            RuleMark(y: .value("7 h", 7.0)).foregroundStyle(look.faint).lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            ForEach(nights) { n in
                PointMark(x: .value("Bed", n.bedHour), y: .value("Sleep", n.sleep))
                    .symbolSize(60)
                    .foregroundStyle(n.sleep < 7 ? look.amber : look.ink.opacity(0.55))
            }
        }
        .chartXScale(domain: lo ... hi)
        .chartYScale(domain: 6.4 ... 7.9)
        .chartXAxis {
            AxisMarks(values: [22.5, 23.0, 23.5]) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel { if let h = v.as(Double.self) { Text(h == 22.5 ? "10:30" : (h == 23 ? "11 PM" : "11:30")).font(.system(size: 10)).foregroundStyle(look.faint) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [6.5, 7.0, 7.5]) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel { if let h = v.as(Double.self) { Text(String(format: "%g h", h)).font(.system(size: 10)).foregroundStyle(look.faint) } }
            }
        }
        .frame(height: 150)
    }
}

struct L4SleepRepsChart: View {
    var points: [L4Facts.LiftPoint]
    @Environment(\.look) var look
    var body: some View {
        Chart {
            RuleMark(x: .value("7 h", 7.0)).foregroundStyle(look.faint).lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            ForEach(points) { p in
                PointMark(x: .value("Sleep", p.sleep), y: .value("Result", p.short ? "Short" : "Made"))
                    .symbolSize(90)
                    .foregroundStyle(p.short ? look.amber : look.ink.opacity(0.55))
            }
        }
        .chartXScale(domain: 5.8 ... 8.4)
        .chartYScale(domain: ["Made", "Short"])
        .frame(height: 110)
    }
}

// MARK: J-2 · missed lunch

struct L4MissedLunch: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let f = L4Facts(store)
        NavigationStack {
            FoodTab().toolbar(.hidden, for: .navigationBar).safeAreaPadding(.bottom, 76)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 12) {
                if let lunch = f.yesterdayLunch {
                    let day = Clock.format(store.clock.day(-1), "EEEE")
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            OrbView(state: .needs, size: 20)
                            Text("Eden noticed · usually logged by \(f.usualLunchTime.map(Clock.time) ?? "1 PM")")
                                .font(TypeScale.caption).foregroundStyle(look.faint)
                        }
                        LogCard(destination: "Food · Lunch", title: "No lunch yet. Same as \(day)?",
                                detail: "Logs it at \(f.usualLunchTime.map(Clock.time) ?? "your usual time"), your usual lunch time.",
                                items: lunch.items.map { LogItem(name: $0.name, amount: $0.amount, kcal: Int($0.kcal.rounded()), protein: Int($0.protein.rounded())) },
                                mode: .approve, approveLabel: "Log it", needsReason: "One tap · needs your OK", onDiscard: {},
                                secondaryLabel: "Edit")
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(look.isGlass ? Color.white.opacity(0.6) : Color.black.opacity(0.55)))
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.ultraThinMaterial))
                    .padding(.horizontal, 10)
                }
                R2TabBar(selected: 1)
            }
        }
    }
}
