import SwiftUI

struct AddGoalSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var goal: Goal? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Goal.Kind?
    @State private var title = ""
    @State private var days = Set(1...7)
    @State private var value = ""
    @State private var unit = ""
    @State private var direction = GoalTarget.Direction.at_least
    @State private var period = GoalTarget.Period.day
    @State private var start = ""
    @State private var deadline = Date()
    @State private var metric = GoalTarget.Metric.manual
    @State private var exercise = ""
    @State private var proposalID: UUID?
    @State private var error: String?
    @State private var loaded = false
    @State private var description = ""
    @State private var coachReplyID: UUID?
    @State private var askingCoach = false
    @State private var coachText: String?

    private var automatic: GoalTarget.Metric { metric == .manual ? .infer(title: title, unit: unit) : metric }
    private var exercises: [String] { Array(Set(store.training.routines.flatMap(\.exercises).map(\.name))).sorted() }
    var body: some View {
        LBSheet {
            Page(spacing: 18) {
                DetailHeader(title: goal == nil ? "Add goal" : "Edit goal", subtitle: kind == nil ? "What kind?" : "Review before anything changes")
                if goal == nil {
                    SectionHeader(title: "Describe it")
                    TextField("e.g. 30 g fibre a day, no takeout on weekdays, 3 L water", text: $description, axis: .vertical)
                        .font(typeScale.body).lineLimit(3...6)
                    Button(askingCoach ? "Making your goal…" : "Make it a goal", action: askCoach)
                        .buttonStyle(RelayButton(kind: .primary, full: true))
                        .disabled(store.chat.busy || description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .plusGated("Make it a goal", store: store)
                    if let coachText { Text(coachText).font(typeScale.label).foregroundStyle(look.mute) }
                    Rule()
                }
                if let proposal = store.chat.goalProposal(proposalID) {
                    ProposalCardView(proposal: proposal, approvalSource: .you)
                    if proposal.status == .pending, case .goal(let change) = proposal.payload {
                        Button("Edit") { fill(change.goal); store.chat.decline(proposal.id); proposalID = nil }
                            .buttonStyle(RelayButton(kind: .secondary, full: true))
                    }
                    Button("Done") { dismiss() }.buttonStyle(RelayButton(kind: .secondary, full: true))
                } else if let kind {
                    if goal == nil { SectionHeader(title: "Or set it up yourself") }
                    fields(kind)
                    if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
                    Button("Review") { review() }.buttonStyle(RelayButton(kind: .primary, full: true))
                    if goal == nil { Button("Back") { self.kind = nil }.buttonStyle(RelayButton(kind: .ghost, full: true)) }
                } else {
                    SectionHeader(title: "Or set it up yourself")
                    choice(.doIt, "Do it", "Any habit, every day or some days")
                    choice(.number, "Hit a number", "Water, steps, drinks, minutes…")
                    choice(.byDate, "Reach it by a date", "A weight or a lift by a deadline")
                }
            }
        }.onAppear(perform: load)
            .onChange(of: store.chat.busy) { _, busy in
                guard askingCoach, !busy else { return }
                askingCoach = false
                guard let reply = store.chat.current?.messages.first(where: { $0.id == coachReplyID }) else {
                    coachText = "Eden's reply is unavailable. You can set the goal up below."; return
                }
                if let proposal = reply.blocks.compactMap(\.proposal).first(where: { if case .goal = $0.payload { return true }; return false }) {
                    proposalID = proposal.id; coachText = nil
                } else { coachText = reply.error ?? (reply.text.isEmpty ? "Eden couldn't make a goal. Set it up below." : reply.text) }
            }
    }
    private func choice(_ kind: Goal.Kind, _ title: String, _ detail: String) -> some View {
        Button { self.kind = kind } label: {
            Panel(padding: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(typeScale.bodyMedium).foregroundStyle(look.ink)
                    Text(detail).font(typeScale.secondary).foregroundStyle(look.mute)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.buttonStyle(.plain)
    }
    @ViewBuilder private func fields(_ kind: Goal.Kind) -> some View {
        TextField("Title", text: $title).font(typeScale.body).foregroundStyle(look.ink).accessibilityLabel("Goal title")
        if kind != .byDate { dayPicker }
        if kind == .byDate {
            Picker("What tracks it", selection: $metric) {
                Text("Weight").tag(GoalTarget.Metric.weight_lb)
                Text("A lift").tag(GoalTarget.Metric.exercise_1rm)
                Text("I'll update it").tag(GoalTarget.Metric.manual)
            }.pickerStyle(.segmented).onChange(of: metric) { _, _ in prefill() }
            if metric == .exercise_1rm {
                Picker("Exercise", selection: $exercise) {
                    Text("Choose an exercise").tag("")
                    ForEach(exercises, id: \.self) { Text($0).tag($0) }
                }.onChange(of: exercise) { _, _ in prefill() }
                if exercises.isEmpty { Text("Add an exercise to a routine first.").font(typeScale.label).foregroundStyle(look.mute) }
            }
            PeptideNumberField(title: "Start value", text: $start)
            PeptideNumberField(title: "Target value", text: $value)
            TextField("Unit", text: $unit).font(typeScale.body).disabled(metric != .manual)
            DatePicker("Deadline", selection: $deadline, in: (GoalProgress.date(goal?.startsOn ?? store.todayKey) ?? store.now)..., displayedComponents: .date)
        } else if kind == .number {
            Picker("What tracks it", selection: $metric) {
                ForEach(GoalTarget.Metric.allCases.filter { ![.weight_lb, .exercise_1rm].contains($0) }, id: \.self) {
                    Text($0.title).tag($0)
                }
            }.onChange(of: metric) { _, selected in if let value = selected.unit { unit = value } }
            PeptideNumberField(title: "Value", text: $value)
            TextField("Unit · L, steps, g, kcal…", text: $unit).font(typeScale.body)
            Picker("Direction", selection: $direction) {
                Text("At least").tag(GoalTarget.Direction.at_least); Text("At most").tag(GoalTarget.Direction.at_most)
            }.pickerStyle(.segmented)
            Picker("Period", selection: $period) {
                Text("Per day").tag(GoalTarget.Period.day); Text("Per week").tag(GoalTarget.Period.week)
            }.pickerStyle(.segmented)
            Text(automatic.isManual ? "Log updates with + / − or tell Eden." : "Tracks itself from \(automatic.source)")
                .font(typeScale.label).foregroundStyle(look.mute)
        }
    }
    private var dayPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Days").font(typeScale.label).foregroundStyle(look.mute)
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { day in
                    Button { if days.contains(day) { days.remove(day) } else { days.insert(day) } } label: {
                        Text(["M", "T", "W", "T", "F", "S", "S"][day - 1]).font(typeScale.label)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(days.contains(day) ? look.onAccent : look.ink)
                            .background(days.contains(day) ? look.accent : .clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(days.contains(day) ? .clear : look.faint))
                    }.buttonStyle(.plain)
                        .accessibilityLabel(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][day - 1])
                        .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
                }
            }
        }
    }
    private func load() {
        guard !loaded else { return }; loaded = true
        deadline = GoalProgress.date(GoalProgress.adding(30, to: store.todayKey)) ?? store.now
        guard let goal else { return }
        fill(goal)
    }
    private func fill(_ goal: Goal) {
        kind = goal.kind; title = goal.title; days = Set(goal.schedule)
        if let t = goal.target {
            value = String(t.displayValue(t.value, unit: store.weightUnit)); unit = t.displayUnit(store.weightUnit); direction = t.direction; period = t.period
            metric = t.metric; exercise = t.exercise ?? ""; start = t.startValue.map { String(t.displayValue($0, unit: store.weightUnit)) } ?? ""
        }
        if let end = goal.endsOn.flatMap(GoalProgress.date) { deadline = end }
    }
    private func askCoach() {
        guard !store.chat.busy else { return }
        if let proposal = store.chat.goalProposal(proposalID), proposal.status == .pending { store.chat.decline(proposal.id) }
        proposalID = nil; coachText = nil; askingCoach = true
        store.chat.startHidden("Turn this into one goal with propose_goal; ask nothing unless impossible. Water targets use water_ml in mL (convert litres to mL). the person's description: " + description)
        coachReplyID = store.chat.current?.messages.last?.id
    }
    private func prefill() {
        if metric != .manual { unit = store.weightUnit.symbol }
        let probe = Goal(title: title, kind: .byDate, target: .init(value: 0, unit: unit, metric: metric, exercise: exercise), startsOn: store.todayKey)
        start = GoalProgress.latest(probe, store, through: goal?.startsOn ?? store.todayKey).map { String(metric == .manual ? $0 : store.weightUnit.value($0)) } ?? ""
    }
    private func review() {
        guard let kind else { return }
        var args: [String: Any] = ["action": goal == nil ? "add" : "edit", "title": title, "kind": kind.rawValue, "days": days.sorted()]
        if let goal { args["goal"] = goal.id }
        if kind != .doIt {
            guard let value = Double(value.replacingOccurrences(of: ",", with: ".")), value.isFinite else { error = "Enter a target number."; return }
            args["value"] = value; args["unit"] = unit
            args["direction"] = direction.rawValue; args["period"] = period.rawValue
            args["metric"] = (kind == .number ? automatic : metric).rawValue
            if kind == .byDate {
                guard let start = Double(start.replacingOccurrences(of: ",", with: ".")), start.isFinite else { error = "Enter a starting value."; return }
                args["start_value"] = start; args["deadline"] = GoalProgress.key(deadline); args["exercise"] = exercise
                args["direction"] = (value < start ? GoalTarget.Direction.at_most : .at_least).rawValue
            }
        }
        do {
            let outcome = try ToolRunner(store: store).proposeGoal(args)
            if let proposal = outcome.blocks.first?.proposal { store.chat.offerTargets(proposal); proposalID = proposal.id; error = nil }
        } catch { self.error = error.localizedDescription }
    }
}
