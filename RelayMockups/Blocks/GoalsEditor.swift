import SwiftUI

/// One target editor for Fresh start and the Goals sheet. Saves use the ordinary approval card.
struct GoalsEditorPanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var mode = TargetSchedule.Mode.same
    @State private var drafts: [String: TargetFields] = [:]
    @State private var base = FoodModel.Targets()
    @State private var proposalID: UUID?
    @State private var error: String?
    @State private var loaded = false
    @State private var adding = false
    @State private var selected: Goal?
    @State private var suggesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Daily targets")
            Picker("Target schedule", selection: $mode) {
                ForEach(TargetSchedule.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
                .onChange(of: mode) { _, _ in seedVariants() }
            Text(mode.explanation).font(typeScale.label).foregroundStyle(look.mute)
            Button { suggesting = true } label: {
                Label(base.kcal == 0 ? "Suggest targets for me" : "Work them out again", systemImage: "wand.and.stars")
            }
            .buttonStyle(RelayButton(kind: base.kcal == 0 ? .accent : .ghost, full: base.kcal == 0))
            ForEach(mode.keys, id: \.self) { key in
                Panel(padding: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        if mode != .same {
                            Text(TargetSchedule.title(key)).font(typeScale.bodyMedium).foregroundStyle(look.ink).padding(.bottom, 6)
                        }
                        TargetRow(label: "Calories", unit: "kcal", text: field(key, \.kcal))
                        TargetRow(label: "Protein", unit: "g", text: field(key, \.protein))
                        TargetRow(label: "Protein floor", unit: "g", text: field(key, \.floor))
                        TargetRow(label: "Carbs", unit: "g", text: field(key, \.carbs))
                        TargetRow(label: "Fat", unit: "g", text: field(key, \.fat), last: true)
                    }
                }
            }
            Button("Save targets", action: save).buttonStyle(RelayButton(kind: .primary, full: true))
            if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
            if let proposal = store.chat.goalProposal(proposalID) {
                ProposalCardView(proposal: proposal, approvalSource: .you)
            }
            Rule()
            SectionHeader(title: "Your goals")
            ForEach(store.care.goals) { goal in
                GoalRow(goal: goal) { selected = goal }
                Rule()
            }
            Button("Add goal") { adding = true }.buttonStyle(RelayButton(kind: .secondary, full: true))
        }
        .onAppear {
            guard !loaded else { return }; loaded = true
            base = store.food.targets; mode = base.schedule?.mode ?? .same
            drafts["same"] = TargetFields(DayTargets(base))
            for (key, value) in base.schedule?.variants ?? [:] { drafts[key] = TargetFields(value) }
            seedVariants()
        }
        .onChange(of: store.food.targets) { _, targets in
            if store.chat.goalProposal(proposalID)?.status == .applied { base = targets }
        }
        .sheet(isPresented: $suggesting) {
            TargetSuggestSheet { t in for key in mode.keys { drafts[key] = TargetFields(t) } }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $adding) { AddGoalSheet().protoSheet(look, store: store).presentationDetents([.large]) }
        .sheet(item: $selected) { GoalSheet(goalID: $0.id).protoSheet(look, store: store).presentationDetents([.large]) }
    }
    private func seedVariants() {
        for key in mode.keys where drafts[key] == nil { drafts[key] = drafts["same"] ?? TargetFields(DayTargets(base)) }
    }
    private func field(_ key: String, _ path: WritableKeyPath<TargetFields, String>) -> Binding<String> {
        Binding(get: { drafts[key, default: TargetFields(DayTargets(base))][keyPath: path] },
                set: { drafts[key, default: TargetFields(DayTargets(base))][keyPath: path] = $0 })
    }
    private func save() {
        do {
            var variants: [String: DayTargets] = [:]
            for key in mode.keys { variants[key] = try drafts[key, default: TargetFields(DayTargets(base))].targets() }
            // Top-level targets represent rest/default, preserving older clients' interpretation.
            let defaultKey = mode == .training_rest ? "rest" : mode.keys[0]
            var new = variants[defaultKey]!.applying(to: base)
            new.schedule = mode == .same ? nil : TargetSchedule(mode: mode, variants: variants)
            guard new != store.food.targets else { error = "Nothing changed yet."; return }
            guard store.food.targets == base else { error = "Targets changed while you were editing. Reopen the editor."; return }
            let rows = mode.keys.map { key in
                Proposal.Row(label: TargetSchedule.title(key),
                             old: summary(base.schedule?.variants[key] ?? DayTargets(base)), new: summary(variants[key]!))
            }
            let proposal = Proposal(kind: .target, title: "Save targets", rows: rows,
                                    note: mode.title + ". Applies from today; past days keep their targets.",
                                    payload: .target(.init(old: base, new: new)))
            store.chat.offerTargets(proposal); proposalID = proposal.id; error = nil
        } catch { self.error = error.localizedDescription }
    }
    private func summary(_ t: DayTargets) -> String {
        "\(GoalPresentation.n(t.kcal)) kcal · \(GoalPresentation.n(t.protein)) g protein · \(GoalPresentation.n(t.proteinFloor)) g floor · \(GoalPresentation.n(t.carbs)) g carbs · \(GoalPresentation.n(t.fat)) g fat"
    }
}

private struct TargetFields {
    var kcal: String; var protein: String; var floor: String; var carbs: String; var fat: String
    init(_ t: DayTargets) {
        // Editable fields use plain decimals, never FoodDef's display fractions.
        kcal = FoodDef.fmt(t.kcal); protein = FoodDef.fmt(t.protein); floor = FoodDef.fmt(t.proteinFloor)
        carbs = FoodDef.fmt(t.carbs); fat = FoodDef.fmt(t.fat)
    }
    func targets() throws -> DayTargets {
        func number(_ text: String) throws -> Double {
            guard let n = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")), n.isFinite else {
                throw ActionRegistry.Failure(message: "Enter a number in each target field.")
            }
            return n
        }
        let t = try FoodModel.Targets(kcal: number(kcal), protein: number(protein), proteinFloor: number(floor), carbs: number(carbs), fat: number(fat))
        let value = DayTargets(t); try value.validate(); return value
    }
}


/// One target as a compact row: name on the left, the number (editable) and unit on the right.
private struct TargetRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var label: String
    var unit: String
    @Binding var text: String
    var last = false
    @Environment(\.look) private var look
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(label).font(typeScale.body).foregroundStyle(look.ink)
                Spacer(minLength: 12)
                TextField("0", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    .font(typeScale.body.monospacedDigit()).foregroundStyle(look.ink).frame(width: 84)
                    .accessibilityLabel("\(label) in \(unit)")
                Text(unit).font(typeScale.label).foregroundStyle(look.mute).frame(width: 32, alignment: .leading)
            }.frame(minHeight: 44)
            if !last { Rule() }
        }
    }
}
