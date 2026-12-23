import SwiftUI

/// Evening block: tomorrow's routine with its first lifts from last time, the plan items, the food targets and
/// lights out. Everything is read from the store; rows without data are left out.
struct LBTomorrowPlan: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var showRoutine = false

    struct Row: Identifiable {
        var id: String { symbol + title }
        var symbol: String
        var title: String
        var tag: String? = nil
        var why: String? = nil
    }

    /// Tomorrow's routine: the one moved from today, else the next in the rotation.
    var routine: Routine? {
        let t = store.training
        if let moved = store.movedWorkoutToday, let r = t.routines.first(where: { $0.name == moved }) { return r }
        return t.nextRoutine
    }

    /// Lights out tonight, when there are nights to base it on.
    var lightsOut: Date? { store.body.days.isEmpty ? nil : store.plannedLightsOut }

    var body: some View {
        let rows = makeRows()
        let tomorrow = store.clock.day(1)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Tomorrow", detail: Clock.format(tomorrow, "EEEE, MMMM d"))
            Text(headline).font(.system(size: 23, design: .serif)).foregroundStyle(look.ink)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4).padding(.top, 2)
            // Tapping the block opens tomorrow's routine (its exercises, last time's numbers, Start).
            Button { if routine != nil { showRoutine = true } } label: {
                Panel(padding: 16) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                        line(r, chevron: i == 0 && routine != nil)
                        if i < rows.count - 1 { Rule(inset: 34) }
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(routine == nil)
            .accessibilityHint(routine.map { "Opens \($0.name)" } ?? "")
            .padding(.top, 4)
        }
        .sheet(isPresented: $showRoutine) {
            if let r = routine {
                LBSheet { LBRoutineDetail(routine: r, subtitle: "Tomorrow · \(Clock.format(store.clock.day(1), "EEEE")) · \(r.totalSets) sets · about \(r.minutes) min") }
                    .protoSheet(look, store: store).presentationDetents([.large])
            }
        }
    }

    var headline: String {
        let lift = routine?.name ?? "No lift planned"
        guard let lightsOut else { return "\(lift)." }
        return "\(lift), lights out \(Clock.time(lightsOut))."
    }

    func makeRows() -> [Row] {
        var out: [Row] = []
        if let r = routine {
            let at = store.usualTrainingStart.map { " at about \(Clock.time($0))" } ?? ""
            let starts = min(8, store.training.history.filter { $0.name != TrainingModel.looseName && $0.end != nil }.count)
            out.append(Row(symbol: "dumbbell", title: "\(r.name)\(at)",
                           tag: "\(store.movedWorkoutToday == r.name ? "Moved from today" : "Next in your rotation") · \(r.totalSets) sets",
                           why: at.isEmpty ? nil : "Time is the average of your last \(starts) starts."))
            for e in r.exercises.prefix(2) {
                guard let perf = store.training.lastPerformance(of: e.name), let top = perf.1.topSet else { continue }
                let (w, ex) = perf
                let sets = ex.sets.filter { $0.done && !$0.warmup }
                let same = Set(sets.map(\.text)).count == 1
                let last = same ? "\(sets[0].text) on all \(sets.count) sets"
                                : sets.map { "\($0.reps)" }.joined(separator: ", ") + " reps at \(load(top.weight))"
                out.append(Row(symbol: "equal", title: top.weight.map { "\(e.name) \(store.weightUnit.show($0)) × \(e.reps)" } ?? "\(e.name) × \(e.reps)",
                               why: "Last time, \(Clock.format(w.start, "MMM d")): \(last)."))
            }
        }
        let items = store.care.commandments.indices.map { store.lbPlanStatus($0).title }
        if !items.isEmpty {
            out.append(Row(symbol: "checklist", title: "\(items.count) plan item\(items.count == 1 ? "" : "s")",
                           why: items.joined(separator: " · ")))
        }
        let t = store.food.targets
        var food: [String] = []
        if t.kcal > 0 { food.append("\(Fmt.n(t.kcal)) kcal") }
        if t.protein > 0 { food.append("\(Fmt.n(t.protein)) g protein") }
        if !food.isEmpty {
            var extra: [String] = []
            if t.proteinFloor > 0 { extra.append("Floor \(Fmt.n(t.proteinFloor)) g") }
            if t.carbs > 0 { extra.append("carbs \(Fmt.n(t.carbs)) g") }
            if t.fat > 0 { extra.append("fat \(Fmt.n(t.fat)) g") }
            out.append(Row(symbol: "fork.knife", title: food.joined(separator: " · "),
                           why: extra.isEmpty ? nil : extra.joined(separator: " · ") + "."))
        }
        if let lightsOut {
            let shift = store.lightsOutShift
            out.append(Row(symbol: "bed.double", title: "Lights out \(Clock.time(lightsOut))",
                           tag: shift > 0 ? "\(shift) min earlier" : nil,
                           why: "\(Fmt.one(PlanTargets.sleepHours).replacingOccurrences(of: ".0", with: "")) h of sleep before your usual \(Clock.time(store.usualWake)) wake, plus 30 min."))
        }
        return out
    }

    /// "115" or "bodyweight".
    func load(_ w: Double?) -> String { w.map { store.weightUnit.show($0) } ?? "bodyweight" }

    func line(_ r: Row, chevron: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: r.symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(look.mute)
                .frame(width: 22).padding(.top, 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(r.title).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let tag = r.tag {
                    HStack(spacing: 5) {
                        Circle().fill(look.mute).frame(width: 6, height: 6)
                        Text(tag).font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                    }
                }
                if let why = r.why {
                    Text(why).font(TypeScale.label).foregroundStyle(look.faint).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint).padding(.top, 5)
            }
        }
        .padding(.vertical, 8)
    }
}
