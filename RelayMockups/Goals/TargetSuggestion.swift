import SwiftUI

/// Starting targets for someone with no history: Mifflin-St Jeor resting energy × activity, then the goal.
/// Protein 0.8 g per lb of body weight (floor 0.6), fat 27% of calories, carbs the rest. A first guess he can change.
struct TargetSuggestion: Equatable {
    enum Sex: String, CaseIterable, Identifiable { case female, male; var id: String { rawValue }; var title: String { rawValue.capitalized } }
    enum Activity: Double, CaseIterable, Identifiable {
        case low = 1.2, light = 1.375, moderate = 1.55, high = 1.725
        var id: Double { rawValue }
        var title: String {
            switch self {
            case .low: "Mostly sitting"
            case .light: "Light · 1–3 workouts a week"
            case .moderate: "Active · 3–5 workouts a week"
            case .high: "Very active · daily training or a physical job"
            }
        }
    }
    enum Aim: String, CaseIterable, Identifiable {
        case lose, maintain, gain
        var id: String { rawValue }
        var title: String { switch self { case .lose: "Lose fat"; case .maintain: "Maintain"; case .gain: "Build muscle" } }
        var factor: Double { switch self { case .lose: 0.8; case .maintain: 1; case .gain: 1.1 } }
    }

    var sex: Sex = .male
    var age: Double = 30
    var heightCm: Double = 175
    var weightLb: Double = 180
    var activity: Activity = .light
    var aim: Aim = .lose

    var maintenance: Double {
        let kg = weightLb / 2.20462
        let resting = 10 * kg + 6.25 * heightCm - 5 * age + (sex == .male ? 5 : -161)
        return resting * activity.rawValue
    }

    var targets: DayTargets {
        let kcal = max(sex == .male ? 1500 : 1200, Self.round(maintenance * aim.factor, to: 50))
        let protein = Self.round(weightLb * 0.8, to: 5)
        let fat = Self.round(kcal * 0.27 / 9, to: 5)
        let carbs = max(0, Self.round((kcal - protein * 4 - fat * 9) / 4, to: 5))
        return DayTargets(FoodModel.Targets(kcal: kcal, protein: protein, proteinFloor: Self.round(weightLb * 0.6, to: 5),
                                            carbs: carbs, fat: fat))
    }

    static func round(_ value: Double, to step: Double) -> Double { (value / step).rounded() * step }
}

/// The form behind "Suggest targets for me". Hands back targets to fill the editor; nothing is saved here.
struct TargetSuggestSheet: View {
    @Environment(AppStore.self) private var store
    var use: (DayTargets) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var s = TargetSuggestion()
    @State private var feet = 5.0
    @State private var inches = 9.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Sex", selection: $s.sex) { ForEach(TargetSuggestion.Sex.allCases) { Text($0.title).tag($0) } }
                    Stepper("Age \(Int(s.age))", value: $s.age, in: 18...90)
                    Stepper("Height \(Int(feet)) ft \(Int(inches)) in", onIncrement: { step(1) }, onDecrement: { step(-1) })
                    HStack {
                        Text("Weight")
                        Spacer()
                        TextField(store.weightUnit.symbol, value: Binding(get: { store.weightUnit.value(s.weightLb) }, set: { s.weightLb = store.weightUnit.toPounds($0) }), format: .number).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).frame(width: 80)
                        Text(store.weightUnit.symbol).foregroundStyle(.secondary)
                    }
                } footer: { Text("Used once to work out a starting point. Only the targets are saved.") }
                Section("How active you are") {
                    Picker("Activity", selection: $s.activity) {
                        ForEach(TargetSuggestion.Activity.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.inline).labelsHidden()
                }
                Section("Your aim") {
                    Picker("Aim", selection: $s.aim) { ForEach(TargetSuggestion.Aim.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                }
                Section {
                    let t = s.targets
                    LabeledContent("Calories", value: "\(Int(t.kcal)) kcal")
                    LabeledContent("Protein", value: "\(Int(t.protein)) g")
                    LabeledContent("Carbs", value: "\(Int(t.carbs)) g")
                    LabeledContent("Fat", value: "\(Int(t.fat)) g")
                } header: { Text("Suggested") } footer: {
                    Text("Maintenance is about \(Int(TargetSuggestion.round(s.maintenance, to: 50))) kcal. It's a starting point: change it any time in Goals, or ask Eden after a couple of weeks of logging.")
                }
            }
            .navigationTitle("Suggest targets").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Use these") { use(s.targets); dismiss() } }
            }
        }
    }

    private func step(_ by: Double) {
        var total = feet * 12 + inches + by
        total = min(max(total, 48), 90)
        feet = (total / 12).rounded(.down); inches = total - feet * 12
        s.heightCm = total * 2.54
    }
}
