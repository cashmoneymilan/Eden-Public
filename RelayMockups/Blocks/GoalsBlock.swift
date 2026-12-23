import SwiftUI

/// Shared by the renderer and its behavior tests. Every value is read from AppStore.
struct GoalsSnapshot {
    struct Target: Identifiable {
        var metric: Metric
        var value: Double
        var target: Double
        var id: Metric { metric }
    }
    let targets: [Target]
    let proteinFloor: Double
    let source: String
    let effectiveDate: DayKey?
    let plan: [LBPlanStatus]
    let weightStart: Double?
    let weightTrend: Double?

    init(store: AppStore) {
        let g = store.todayTargets, t = store.totalsSoFar(store.todayKey)
        targets = [Target(metric: .calories, value: t.kcal, target: g.kcal),
                   Target(metric: .protein, value: t.protein, target: g.protein),
                   Target(metric: .carbs, value: t.carbs, target: g.carbs),
                   Target(metric: .fat, value: t.fat, target: g.fat)].filter { row in
                       if row.metric == .carbs && g.carbsSpecified == false { return false }
                       if row.metric == .fat && g.fatSpecified == false { return false }
                       return row.target > 0 || (row.metric == .protein && g.proteinFloor > 0)
                   }
        proteinFloor = g.proteinFloor
        switch store.food.targetsSource {
        case "app": source = "set in Life"
        case "workbook": source = "from your workbook"
        default: source = store.usesLiveData ? "source not recorded" : "sample targets"
        }
        effectiveDate = store.food.effectiveDate
        plan = store.lbTrackedPlan.map { store.lbPlanStatus($0) }
        weightStart = store.body.weights.first(where: { $0.date <= store.now })?.value
        weightTrend = store.weightAverage()
    }
}

struct GoalsBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec = GoalsSpec()
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var editing = false
    @State private var adding = false
    @State private var selected: Goal?

    var body: some View {
        let goals = GoalsSnapshot(store: store)
        Panel(padding: 16) {
            SectionHeader(title: "Your goals", detail: goals.source)
            if let label = store.targetDayLabel {
                Text("\(label) · \(Fmt.n(store.todayTargets.kcal)) kcal · \(Fmt.n(store.todayTargets.protein)) g protein")
                    .font(typeScale.label).foregroundStyle(look.mute)
            }
            if let day = goals.effectiveDate.flatMap(Clock.date(fromKey:)) {
                Text("Since \(Clock.format(day, "MMM d"))").font(typeScale.caption).foregroundStyle(look.faint)
            }
            if goals.targets.isEmpty {
                Text("No daily targets set.").font(typeScale.secondary).foregroundStyle(look.mute).padding(.vertical, 12)
            }
            ForEach(goals.targets) { row in
                VStack(alignment: .leading, spacing: 12) {
                    MacroRow(name: row.metric.title, value: row.value, target: row.target,
                             color: row.metric.color(look), unit: row.metric == .calories ? "kcal" : "g")
                    if row.metric == .protein && goals.proteinFloor > 0 {
                        MacroRow(name: "Protein floor", value: row.value, target: goals.proteinFloor,
                                 color: row.metric.color(look))
                    }
                }.padding(.vertical, 12)
                Rule()
            }
            HStack {
                Button("Edit goals") { editing = true }
                Spacer()
                Button("Add goal") { adding = true }
            }.buttonStyle(.plain).font(typeScale.body).foregroundStyle(look.accentInk)
                .frame(minHeight: 44, alignment: .leading)
            ForEach([Goal.Kind.doIt], id: \.self) { kind in
                ForEach(store.care.goals.filter { $0.kind == kind }) { goal in
                    GoalRow(goal: goal) { selected = goal }
                    Rule()
                }
            }
            if store.lbTrackedPlan.contains(where: { i in
                !store.care.planItemIDs.indices.contains(i) || store.care.planItemIDs[i].flatMap { store.care.goal($0) } == nil
            }) {
                Text("Today's plan").font(typeScale.bodyMedium).foregroundStyle(look.ink).padding(.top, 14)
            }
            if goals.plan.isEmpty {
                Text("No plan items yet.").font(typeScale.secondary).foregroundStyle(look.mute).padding(.vertical, 10)
            }
            ForEach(goals.plan.indices.filter { index in
                let i = store.lbTrackedPlan[index]
                return !store.care.planItemIDs.indices.contains(i) || store.care.planItemIDs[i].flatMap { store.care.goal($0) } == nil
            }, id: \.self) { index in
                let status = goals.plan[index]
                HStack(spacing: 12) {
                    LBTickRing(done: status.met, progress: status.progress, dataBacked: status.backing != .manual)
                    Text(status.title).font(typeScale.secondary).foregroundStyle(status.met ? look.mute : look.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let tag = status.tag { LBSourceTag(symbol: status.symbol, text: tag) }
                }.padding(.vertical, 9)
                Rule(inset: 34)
            }
            ForEach([Goal.Kind.number, .byDate], id: \.self) { kind in
                ForEach(store.care.goals.filter { $0.kind == kind }) { goal in
                    GoalRow(goal: goal) { selected = goal }
                    Rule()
                }
            }
            BlockActionRow(actions: spec.actions ?? [])
            if let trend = goals.weightTrend, let start = goals.weightStart {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weight trend").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                    Text("\(store.weightUnit.show(trend)) · 7-day average")
                        .font(typeScale.secondary.monospacedDigit()).foregroundStyle(look.ink)
                    Text("\(store.weightUnit.delta(trend - start)) \(store.weightUnit.symbol) from first recorded weight (\(store.weightUnit.show(start)))")
                        .font(typeScale.caption.monospacedDigit()).foregroundStyle(look.mute)
                }.padding(.top, 14)
            }
        }
        .sheet(isPresented: $editing) {
            LBSheet { Page(spacing: 18) { DetailHeader(title: "Edit goals", subtitle: "Targets for your days"); GoalsEditorPanel() } }
                .protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $adding) { AddGoalSheet().protoSheet(look, store: store).presentationDetents([.large]) }
        .sheet(item: $selected) { goal in GoalSheet(goalID: goal.id).protoSheet(look, store: store).presentationDetents([.large]) }
    }
}
