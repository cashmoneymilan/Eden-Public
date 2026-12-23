import SwiftUI

/// Wording shared by rows, plan tags, history and Coach-facing progress.
enum GoalPresentation {
    /// Plain decimals ("1.5"), never vulgar fractions: goal amounts are read at a glance.
    static func n(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 2; f.minimumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
    static func amount(_ p: GoalProgress.Amount, target: GoalTarget, weightUnit: WeightUnit = .lb) -> String {
        "\(p.current.map { n(target.displayValue($0, unit: weightUnit)) } ?? "—") / \(n(target.displayValue(p.target, unit: weightUnit))) \(target.displayUnit(weightUnit)) \(target.period == .week ? "this week" : "today")"
    }
    static func pace(_ p: GoalProgress.Pace, unit: String, weightUnit: WeightUnit = .lb) -> String {
        let text: String
        switch p.status {
        case .on: text = "On pace"
        case .ahead: text = "Ahead of pace"
        case .behind: text = "\(unit == "lb" ? weightUnit.show(abs(p.paceDelta ?? 0)) : "\(n(abs(p.paceDelta ?? 0))) \(unit)") behind pace"
        case nil: text = "No progress recorded"
        }
        return "\(text) · \(p.daysLeft) days left"
    }
}

struct GoalRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var goal: Goal
    var open: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if goal.kind == .doIt, let i = store.care.planItemIDs.firstIndex(of: goal.id) {
                    let status = store.lbPlanStatus(i)
                    Button { if status.backing == .manual { _ = store.chat.perform(.tickPlan(index: i, on: !status.met)) } else { open() } } label: {
                        LBTickRing(done: status.met, progress: status.progress, dataBacked: status.backing != .manual)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(status.backing == .manual ? "Track \(goal.title)" : "Open \(goal.title)")
                        .accessibilityValue(status.met ? "Complete" : "Incomplete")
                        .accessibilityHint(status.backing == .manual ? "Changes completion" : "Opens goal details")
                }
                Button(action: open) {
                    HStack {
                        Text(goal.title).font(typeScale.body).foregroundStyle(look.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(typeScale.caption).foregroundStyle(look.faint)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let t = goal.target {
                if goal.kind == .byDate {
                    let p = GoalProgress.byDate(goal, store, GoalProgress.key(store.now))
                    Text((p.current.map { "Now \(GoalPresentation.n(t.displayValue($0, unit: store.weightUnit))) · " } ?? "") + "\(GoalPresentation.n(t.displayValue(p.start, unit: store.weightUnit))) → \(GoalPresentation.n(t.displayValue(p.target, unit: store.weightUnit))) \(t.displayUnit(store.weightUnit))").font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                    Ticks(value: p.fraction, target: 1, color: look.accent, count: 44, height: 10)
                    Text(GoalPresentation.pace(p, unit: t.unit, weightUnit: store.weightUnit)).font(typeScale.caption).foregroundStyle(p.status == .behind ? look.amber : look.mute)
                } else {
                    let p = GoalProgress.today(goal, store)
                    EdenAdaptiveRow {
                        Text(GoalPresentation.amount(p, target: t, weightUnit: store.weightUnit)).font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                            .accessibilityActions {
                                if t.metric == .water_ml {
                                    Button("Log 250 millilitres") { logWater(250) }
                                    Button("Log 500 millilitres") { logWater(500) }
                                } else if t.metric == .manual {
                                    Button("Increase by \(FoodDef.fmt(goal.step)) \(t.unit)") { _ = store.chat.perform(.logGoalValue(goal.id, goal.step)) }
                                    if (GoalProgress.daily(goal, store, on: store.todayKey) ?? 0) >= goal.step {
                                        Button("Decrease by \(FoodDef.fmt(goal.step)) \(t.unit)") { _ = store.chat.perform(.logGoalValue(goal.id, -goal.step)) }
                                    }
                                }
                            }
                        Spacer(minLength: 0)
                        if t.metric == .water_ml {
                            ForEach([250, 500], id: \.self) { value in
                                Button("+\(value) mL") { logWater(Double(value)) }
                                    .font(typeScale.label).frame(minHeight: 44)
                            }
                        } else if t.metric == .manual {
                            Button { _ = store.chat.perform(.logGoalValue(goal.id, -goal.step)) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }
                                .disabled((GoalProgress.daily(goal, store, on: store.todayKey) ?? 0) < goal.step)
                                .accessibilityLabel("Subtract \(FoodDef.fmt(goal.step)) \(t.unit)")
                            Button { _ = store.chat.perform(.logGoalValue(goal.id, goal.step)) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                                .accessibilityLabel("Add \(FoodDef.fmt(goal.step)) \(t.unit)")
                        }
                    }.buttonStyle(.plain).foregroundStyle(look.accentInk)
                    Ticks(value: p.current ?? 0, target: max(t.value, 1), color: t.direction == .at_most && p.current.map({ $0 > t.value }) == true ? look.amber : look.accent, count: 44, height: 10)
                    if t.direction == .at_most { Text("At most \(t.show(t.value, unit: store.weightUnit))").font(typeScale.caption).foregroundStyle(look.faint) }
                }
            }
        }.padding(.vertical, 12)
    }
    private func logWater(_ value: Double) {
        do {
            let applied = try store.chat.registry.perform(.logGoalValue(goal.id, value), source: .you)
            store.capture.showToast(Toast(title: applied.summary, undo: applied.undo))
        } catch { store.capture.showToast(Toast(title: error.localizedDescription)) }
    }

}

struct GoalSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var goalID: String
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var editing = false
    @State private var proposalID: UUID?
    @State private var value = ""
    @State private var error: String?
    var body: some View {
        LBSheet {
            Page(spacing: 18) {
                if let goal = store.care.goal(goalID) {
                    DetailHeader(title: goal.title, subtitle: goal.target.map { "Tracked from \($0.metric.source)" } ?? goal.backing.title)
                    GoalRow(goal: goal, open: {})
                    if goal.kind == .byDate, goal.target?.metric == .weight_lb {
                        BlockView(block: .chart(ChartSpec(metric: .weight, days: 30)))
                    }
                    if goal.kind == .byDate, goal.target?.metric == .manual {
                        PeptideNumberField(title: "Current value · \(goal.target?.unit ?? "")", text: $value)
                        Button("Review update") { reviewValue(goal) }.buttonStyle(RelayButton(kind: .primary, full: true))
                    }
                    HStack {
                        Button("Edit") { editing = true }
                        Spacer()
                        Button("Remove") { remove(goal) }
                    }.buttonStyle(.plain).font(typeScale.body).foregroundStyle(look.accentInk)
                    if let proposal = store.chat.goalProposal(proposalID) { ProposalCardView(proposal: proposal, approvalSource: .you) }
                    if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
                    SectionHeader(title: "Last 14 days")
                    ForEach((0..<14).map { GoalProgress.adding(-$0, to: store.todayKey) }, id: \.self) { day in
                        if day >= goal.startsOn {
                            HStack {
                                Text(GoalProgress.date(day).map { Clock.format($0, "EEE, MMM d") } ?? day)
                                Spacer()
                                Text(history(goal, day))
                            }.font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                            Rule()
                        }
                    }
                } else {
                    DetailHeader(title: "Goal removed", subtitle: "Undo is available in today's thread.")
                    if let proposal = store.chat.goalProposal(proposalID) { ProposalCardView(proposal: proposal, approvalSource: .you) }
                }
            }
        }
        .sheet(isPresented: $editing) {
            if let goal = store.care.goal(goalID) { AddGoalSheet(goal: goal).protoSheet(look, store: store).presentationDetents([.large]) }
        }
    }
    private func history(_ goal: Goal, _ day: DayKey) -> String {
        if let t = goal.target {
            let value = goal.kind == .byDate ? GoalProgress.latest(goal, store, through: day) : GoalProgress.daily(goal, store, on: day)
            return value.map { t.show($0, unit: store.weightUnit) } ?? "No data"
        }
        guard let i = store.care.planItemIDs.firstIndex(of: goal.id) else { return "No data" }
        return store.lbPlanDay(i, key: day).value
    }
    private func remove(_ goal: Goal) {
        do { offer(try ToolRunner(store: store).proposeGoal(["action": "remove", "goal": goal.id])) }
        catch { self.error = error.localizedDescription }
    }
    private func reviewValue(_ goal: Goal) {
        guard let value = Double(value.replacingOccurrences(of: ",", with: ".")) else { error = "Enter a number."; return }
        do { offer(try ToolRunner(store: store).proposeGoalValue(["goal": goal.id, "value": value])) }
        catch { self.error = error.localizedDescription }
    }
    private func offer(_ outcome: ToolOutcome) {
        guard let proposal = outcome.blocks.first?.proposal else { return }
        store.chat.offerTargets(proposal); proposalID = proposal.id; error = nil
    }
}

extension ChatEngine {
    func goalProposal(_ id: UUID?) -> Proposal? { id.flatMap { id in current?.messages.flatMap(\.blocks).compactMap(\.proposal).first { $0.id == id } } }
}

struct GoalsPage: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Page(spacing: 18) {
            DetailHeader(title: "Goals", subtitle: "Your targets and your plan")
            GoalsBlock()
            if let item = OpenItems.compute(store: store, now: store.now).first(where: { $0.kind == .goalSuggestion }) {
                Panel(padding: 16) { OpenItemRow(item: item) }
            }
        }
            .background(PageBackground())
    }
}

extension AppStore {
    var goalsOnTrack: Int {
        care.goals.filter { goal in
            if goal.kind == .byDate {
                let p = GoalProgress.byDate(goal, self, todayKey)
                return p.status == .on || p.status == .ahead
            }
            if goal.kind == .doIt, let i = care.planItemIDs.firstIndex(of: goal.id) { return lbPlanStatus(i).met }
            return GoalProgress.today(goal, self).met
        }.count
    }
}
