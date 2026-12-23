import SwiftUI

// T1: the brief shared by Life A's Today and Life B's Do.
// Morning (and daytime): last night in one serif paragraph, two priorities, one adjustment to approve.
// Evening (from 8 PM): today in one paragraph, two things before bed, and the same adjustment slot.

struct Brief {
    struct Priority: Hashable { var title: String; var detail: String; var score: Double }
    enum AdjustKind: String { case moveWorkout, earlierLightsOut }
    struct Adjustment {
        var kind: AdjustKind
        var title: String
        var rows: [(String, String, String)]
        var note: String
        var approve: String
    }
    var evening: Bool
    var title: String
    var stamp: String
    var paragraph: String
    var prioritiesTitle: String
    var priorities: [Priority]
    var adjustment: Adjustment?
}

extension AppStore {
    var brief: Brief { isEvening(at: now) ? eveningBrief : morningBrief }

    // MARK: Morning

    private var morningBrief: Brief {
        let f = todayTargets
        var para = ""
        if let d = body.today {
            let gap = d.sleepHours - PlanTargets.sleepHours
            if gap >= 0 { para = "A full night: \(Fmt.hm(d.sleepHours)) asleep, over your 7.5 h line." }
            else if gap > -0.5 { para = "Close to your line: \(Fmt.hm(d.sleepHours)) asleep, \(Fmt.duration(gap)) under 7.5 h." }
            else { para = "A short night: \(Fmt.hm(d.sleepHours)) asleep, \(Fmt.duration(gap)) under your 7.5 h line." }
            if let n = streakRecord({ $0.deep }, lowest: false, min: 7) { para += " Your most deep sleep in \(n) days." }
            else if let n = streakRecord({ $0.deep }, lowest: true, min: 7) { para += " Your least deep sleep in \(n) days." }

            if d.hrv > 0, let h = normalRange({ $0.hrv }) {
                let word = h.note(d.hrv) == "low" ? "below your normal" : h.note(d.hrv) == "high" ? "above your normal" : "inside your normal"
                para += " HRV \(Fmt.n(d.hrv)) ms is \(word) (\(Fmt.n(h.lo))–\(Fmt.n(h.hi)))."
            }
            if d.rhr > 0, let r = normalRange({ $0.rhr }) {
                let word = r.note(d.rhr) == "high" ? "higher than usual" : r.note(d.rhr) == "low" ? "lower than usual" : "normal"
                para += " Resting heart rate \(Fmt.n(d.rhr)) bpm, \(word)."
            }
            let band = d.recovery >= 67 ? "in the green" : (d.recovery >= 34 ? "in the yellow" : "in the red")
            para += " Recovery \(Fmt.n(d.recovery))%, \(band)"
            if let n = streakRecord({ $0.recovery }, lowest: true) { para += ", your lowest in \(n) days." }
            else if let n = streakRecord({ $0.recovery }, lowest: false) { para += ", your highest in \(n) days." }
            else { para += "." }
        } else {
            para = "No sleep data for last night."
        }

        var ps: [Brief.Priority] = []
        // Protein floor
        let soFar = totalsSoFar(todayKey).protein
        let left = f.proteinFloor - soFar
        if left > 0 {
            let recent = recentProtein(2)
            let missed = recent.filter { $0.protein < f.proteinFloor }
            var detail = ""
            if !recent.isEmpty {
                let vals = recent.map { Fmt.n($0.protein) + " g" }
                if missed.count == recent.count {
                    detail = recent.count == 2 ? "You stopped at \(vals[0]) and \(vals[1]) the last two days. " : "Yesterday stopped at \(vals[0]). "
                } else if missed.isEmpty {
                    detail = "You reached it the last \(recent.count == 2 ? "two days" : "day"). "
                }
            }
            let coming = mealsToCome.compactMap { m in usual(m).map { (m, $0.protein) } }
            let cover = coming.map(\.1).reduce(0, +)
            if soFar >= 1 { detail += "\(Fmt.n(soFar)) g so far." }
            if !coming.isEmpty {
                let names = coming.map { $0.0.title.lowercased() }
                let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names[0]
                if cover >= left { detail += " Your usual \(list) cover the \(Fmt.n(left)) g left." }
                else { detail += " Your usual \(list) give about \(Fmt.n(cover)) g; a Core Power (\(Fmt.n(shakeProtein)) g) closes the gap." }
            }
            detail = detail.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
            ps.append(.init(title: "Get protein to \(Fmt.n(f.proteinFloor)) g", detail: detail, score: missed.isEmpty ? 2 : 3))
        }
        // Training
        if let w = training.active {
            ps.append(.init(title: "Finish \(w.name)", detail: "\(w.doneSets) of \(w.totalSets) sets done.", score: 3.5))
        } else if trainingDue, let r = training.nextRoutine {
            var d = "\(sessionsThisWeek) of \(PlanTargets.sessionsPerWeek) sessions in the last 7 days."
            if let s = usualTrainingStart { d += " You usually start around \(Clock.time(s))." }
            if movedFromYesterday == r.name { d = "Moved here from yesterday. " + d }
            ps.append(.init(title: "Lift \(r.name)", detail: d, score: 2.6))
        } else if let moved = movedWorkoutToday {
            let steps = body.today?.steps ?? 0
            ps.append(.init(title: "Rest, and walk", detail: "\(moved) is on tomorrow. \(Fmt.n(steps)) steps so far; your line is 8k.", score: 2.2))
        }
        // Sleep tonight
        if let d = body.today, d.sleepHours < PlanTargets.sleepHours {
            let avg = body.last(7).map(\.sleepHours).reduce(0, +) / Double(max(1, body.last(7).count))
            ps.append(.init(title: "Lights out by \(Clock.time(plannedLightsOut))",
                            detail: "That's \(plannedTimeInBed) in bed before your usual \(Clock.time(usualWake)) wake. The 7-night average is \(Fmt.hm(avg)).", score: 1.8))
        }
        // Weigh-in
        if clock.isMorning && !weighedToday {
            ps.append(.init(title: "Weigh in", detail: "Judge the 7-day average, not today's number.", score: 1.2))
        }
        ps.sort { $0.score > $1.score }

        return Brief(evening: false,
                     title: "Daybreak",
                     stamp: "From last night's sleep",
                     paragraph: para,
                     prioritiesTitle: "What matters today",
                     priorities: Array(ps.prefix(2)),
                     adjustment: morningAdjustment)
    }

    private var morningAdjustment: Brief.Adjustment? {
        guard let d = body.today else { return nil }
        let h = normalRange { $0.hrv }
        if trainingDue, let r = training.nextRoutine, d.recovery < 60 || (d.hrv > 0 && h.map { d.hrv < $0.lo } == true) {
            let detail = h.map { " and HRV \(Fmt.n(d.hrv)) ms (your normal \(Fmt.n($0.lo))–\(Fmt.n($0.hi)))" } ?? ""
            return moveWorkoutAdjustment(r, reason: "Recovery is \(Fmt.n(d.recovery))%" + detail + ".")
        }
        if d.sleepHours < 7.2 { return lightsOutAdjustment(reason: "Last night was \(Fmt.hm(d.sleepHours)).") }
        return nil
    }

    private func moveWorkoutAdjustment(_ r: Routine, reason: String) -> Brief.Adjustment {
        let when = usualTrainingStart.map { Clock.time($0) } ?? "Today"
        return .init(kind: .moveWorkout, title: "Move \(r.name) to tomorrow",
                     rows: [(r.name, "Today \(when)", "Tomorrow")],
                     note: reason + " You can still lift today if you feel good.", approve: "Move it")
    }

    private func lightsOutAdjustment(reason: String) -> Brief.Adjustment {
        let now = plannedLightsOut
        let new = now.addingTimeInterval(-15 * 60)
        return .init(kind: .earlierLightsOut, title: "Lights out 15 minutes earlier",
                     rows: [("Lights out", Clock.time(now), Clock.time(new)), ("Wind down", Clock.time(now.addingTimeInterval(-1800)), Clock.time(new.addingTimeInterval(-1800)))],
                     note: reason + " Fifteen minutes earlier gets you closer to 7.5 h.", approve: "Move it")
    }

    // MARK: Evening

    private var eveningBrief: Brief {
        let f = todayTargets
        let m = totalsSoFar(todayKey)
        var para = "Today: \(Fmt.n(m.kcal)) kcal and \(Fmt.n(m.protein)) g protein"
        let floorGap = f.proteinFloor - m.protein
        para += floorGap > 0 ? ", \(Fmt.n(floorGap)) g under your floor." : ", floor met."
        if foodSoFar(todayKey).filter({ $0.meal == .dinner }).isEmpty { para += " No dinner logged yet." }
        let ws = workoutsSoFar(todayKey)
        if let w = ws.last {
            para += " \(w.name) done: \(w.doneSets) sets in \(w.minutes) min" + (w.headline.map { ", top \($0)." } ?? ".")
        } else if let w = training.active {
            para += " \(w.name) is still running, \(w.doneSets) of \(w.totalSets) sets."
        } else if let moved = movedWorkoutToday {
            para += " A rest day; \(moved) moved to tomorrow."
        } else {
            para += " No lift today."
        }
        if let d = body.today { para += " \(Fmt.n(d.steps)) steps, strain \(Fmt.one(d.strain)). Recovery was \(Fmt.n(d.recovery))% this morning." }

        var ps: [Brief.Priority] = []
        if floorGap > 0 {
            ps.append(.init(title: "Close the protein gap", detail: "\(Fmt.n(floorGap)) g to \(Fmt.n(f.proteinFloor)) g. A Core Power (\(Fmt.n(shakeProtein)) g) would \(floorGap <= shakeProtein ? "cover it" : "help").", score: 3))
        }
        ps.append(.init(title: "Lights out by \(Clock.time(plannedLightsOut))",
                        detail: "Wind down at \(Clock.time(windDown)). That's \(plannedTimeInBed) in bed before your usual \(Clock.time(usualWake)) wake.", score: 2))
        if care.checkIn(on: todayKey) == nil {
            ps.append(.init(title: "Wind-down", detail: "Sleep, energy and soreness, in your own words.", score: 1.5))
        }
        let left = supplementsToCome
        if !left.isEmpty {
            ps.append(.init(title: left.count == 1 ? left[0].name : "\(left.count) supplements left",
                            detail: left.map { "\($0.name) \($0.dose)" }.joined(separator: ", ") + ".", score: 1.2))
        }
        ps.sort { $0.score > $1.score }

        var adj: Brief.Adjustment?
        if trainingDue, let r = training.nextRoutine {
            adj = moveWorkoutAdjustment(r, reason: "\(r.name) didn't happen today.")
            adj?.rows = [(r.name, "Today", "Tomorrow")]
            adj?.note = "\(r.name) didn't happen today. Moving it keeps the rotation in order."
        } else if let d = body.today, d.sleepHours < 7.2 || d.recovery < 50 {
            adj = lightsOutAdjustment(reason: d.recovery < 50 ? "Recovery was \(Fmt.n(d.recovery))% this morning." : "Last night was \(Fmt.hm(d.sleepHours)).")
        }
        return Brief(evening: true, title: "Evening", stamp: "As of \(clock.timeText)", paragraph: para,
                     prioritiesTitle: "Before bed", priorities: Array(ps.prefix(2)), adjustment: adj)
    }

    // MARK: Applying adjustments

    /// The adjustment already decided today (approved or declined), if any.
    func decided(_ kind: Brief.AdjustKind) -> Bool? {
        switch kind {
        case .moveWorkout: if movedWorkoutToday != nil { return true }
        case .earlierLightsOut: if lightsOutShift > 0 { return true }
        }
        return body.plan.declined[todayKey] == kind.rawValue ? false : nil
    }

    func approve(_ a: Brief.Adjustment, reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled) {
        let applied = withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.86)) {
            chat.perform(.adjustment(kind: a.kind.rawValue, decision: "approve"))
        }
        guard let applied else { return }
        capture.showToast(Toast(title: a.kind == .moveWorkout ? "Moved to tomorrow" : "Lights out \(Clock.time(plannedLightsOut))",
                                detail: nil, undo: applied.undo))
    }

    func decline(_ a: Brief.Adjustment, reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled) {
        withAnimation(reduceMotion ? nil : .default) { _ = chat.perform(.adjustment(kind: a.kind.rawValue, decision: "decline")) }
    }

    func undoAdjustment(_ kind: Brief.AdjustKind, reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.86)) {
            _ = chat.perform(.adjustment(kind: kind.rawValue, decision: "clear"))
        }
    }

}

// MARK: View

struct BriefCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let b = store.brief
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                OrbView(state: .idle, size: 24)
                Text(b.title).font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                Spacer()
                Text(b.stamp).font(typeScale.caption).foregroundStyle(look.faint)
            }
            Text(b.paragraph)
                .font(.system(size: 20 * fontScale, weight: .regular, design: .serif)).foregroundStyle(look.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            if !b.priorities.isEmpty {
                Text(b.prioritiesTitle).font(typeScale.label).foregroundStyle(look.mute).padding(.top, 20)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(b.priorities.enumerated()), id: \.offset) { i, p in item(i + 1, p.title, p.detail) }
                }
                .padding(.top, 10)
            }

            Rule().padding(.vertical, 16)
            adjustment(b.adjustment)
        }
        .padding(18)
        .relaySurface(radius: 22)
        .plusGated("Daybreak", store: store)
    }

    /// One adjustment a day: once one is approved or declined, the slot shows that decision (with Undo).
    @ViewBuilder func adjustment(_ a: Brief.Adjustment?) -> some View {
        if let moved = store.movedWorkoutToday {
            appliedLine("\(moved) moved to tomorrow", kind: .moveWorkout)
        } else if store.lightsOutShift > 0 {
            appliedLine("Lights out moved to \(Clock.time(store.plannedLightsOut))", kind: .earlierLightsOut)
        } else if let d = store.body.plan.declined[store.todayKey], let kind = Brief.AdjustKind(rawValue: d) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.mute)
                Text("Kept as planned").font(typeScale.secondary).foregroundStyle(look.mute)
                Spacer()
                Button("Undo") { store.undoAdjustment(kind, reduceMotion: reduceMotion) }.font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
            }
        } else if let a {
            AdjustmentCard(adjustment: a, onDecline: { store.decline(a, reduceMotion: reduceMotion) }, onApprove: { store.approve(a, reduceMotion: reduceMotion) })
        } else {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
                Text("Nothing to adjust today.").font(typeScale.secondary).foregroundStyle(look.mute)
            }
        }
    }

    func appliedLine(_ text: String, kind: Brief.AdjustKind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
            Text(text).font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
            Spacer()
            Button("Undo") { store.undoAdjustment(kind, reduceMotion: reduceMotion) }.font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
        }
    }

    func item(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.system(size: 22 * fontScale, weight: .regular, design: .serif)).foregroundStyle(look.accentInk).frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Text(detail).font(typeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Consequential change inside the brief: amber "Needs your OK", old → new, Not now / Approve. Never auto-saves.
struct AdjustmentCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var adjustment: Brief.Adjustment
    var onDecline: () -> Void
    var onApprove: () -> Void
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(look.amber).frame(width: 7, height: 7)
                Text("One adjustment · needs your OK").font(typeScale.label).foregroundStyle(look.amber)
            }
            Text(adjustment.title).font(.system(size: 19 * fontScale, design: .serif)).foregroundStyle(look.ink).padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(adjustment.rows.indices, id: \.self) { i in
                    let r = adjustment.rows[i]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(r.0).font(typeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Text(r.1).font(.system(size: 14 * fontScale).monospacedDigit()).foregroundStyle(look.faint).strikethrough(true, color: look.faint)
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .medium)).foregroundStyle(look.faint)
                        Text(r.2).font(.system(size: 14 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    .padding(.vertical, 8)
                    if i < adjustment.rows.count - 1 { Rule() }
                }
            }
            .padding(.top, 6)
            Text(adjustment.note).font(typeScale.label).foregroundStyle(look.mute).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button(action: onDecline) {
                    Text("Not now").font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)))
                }
                .buttonStyle(.plain)
                Button(action: onApprove) {
                    Text(adjustment.approve).font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.onPrimary)
                        .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(look.primaryFill))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 12)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(look.amberSoft.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(look.amber.opacity(0.5), lineWidth: 1))
    }
}
