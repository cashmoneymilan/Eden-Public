import Foundation

struct DayTargets: Codable, Hashable {
    var kcal: Double
    var protein: Double
    var proteinFloor: Double
    var carbs: Double
    var fat: Double
    enum CodingKeys: String, CodingKey {
        case kcal, protein = "protein_g", proteinFloor = "protein_floor_g", carbs = "carbs_g", fat = "fat_g"
    }
    init(_ targets: FoodModel.Targets) {
        kcal = targets.kcal; protein = targets.protein; proteinFloor = targets.proteinFloor
        carbs = targets.carbs; fat = targets.fat
    }
    func applying(to base: FoodModel.Targets) -> FoodModel.Targets {
        var t = base
        t.kcal = kcal; t.protein = protein; t.proteinFloor = proteinFloor; t.carbs = carbs; t.fat = fat
        t.carbsSpecified = nil; t.fatSpecified = nil
        return t
    }
    @MainActor func validate() throws {
        guard [(kcal, 800.0...6000), (protein, 0.0...500), (proteinFloor, 0.0...500),
               (carbs, 0.0...1000), (fat, 0.0...1000)].allSatisfy({ $0.0.isFinite && $0.1.contains($0.0) }),
              proteinFloor <= protein else {
            throw ActionRegistry.Failure(message: "Use 800–6000 kcal, 0–500 g protein and floor, and 0–1000 g carbs and fat. The floor cannot exceed protein.")
        }
    }
}

nonisolated struct TargetSchedule: Codable, Hashable {
    enum Mode: String, Codable, CaseIterable {
        case same, training_rest, weekday_weekend, per_weekday
        /// Short enough for a four-way segmented control on an iPhone.
        var title: String {
            switch self {
            case .same: "Every day"
            case .training_rest: "Train / rest"
            case .weekday_weekend: "Weekend"
            case .per_weekday: "By day"
            }
        }
        var explanation: String {
            switch self {
            case .same: "The same numbers every day."
            case .training_rest: "Different numbers on days you train (a workout logged, started or planned) and rest days."
            case .weekday_weekend: "One set for Monday to Friday, another for Saturday and Sunday."
            case .per_weekday: "Your own numbers for each day of the week."
            }
        }
        var keys: [String] {
            switch self {
            case .same: ["same"]
            case .training_rest: ["training", "rest"]
            case .weekday_weekend: ["weekday", "weekend"]
            case .per_weekday: (1...7).map(String.init)
            }
        }
    }
    var mode: Mode
    var variants: [String: DayTargets]
    func key(for day: DayKey, trained: Bool) -> String {
        func weekday() -> Int { GoalProgress.date(day).map { (GoalProgress.calendar.component(.weekday, from: $0) + 5) % 7 + 1 } ?? 1 }
        switch mode {
        case .same: return "same"
        case .training_rest: return trained ? "training" : "rest"
        case .weekday_weekend: return weekday() <= 5 ? "weekday" : "weekend"
        case .per_weekday: return String(weekday())
        }
    }
    static func title(_ key: String) -> String {
        switch key {
        case "same": "Every day"
        case "training": "Training days"
        case "rest": "Rest days"
        case "weekday": "Weekdays"
        case "weekend": "Weekends"
        default: Int(key).flatMap { (1...7).contains($0) ? ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][$0 - 1] : nil } ?? key
        }
    }
    var json: JSONValue { (try? JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(self))) ?? .null }
    nonisolated static func decode(_ json: JSONValue) -> Self? {
        guard json != .null, let data = try? JSONEncoder().encode(json) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    @MainActor func validate() throws {
        guard mode == .same || Set(variants.keys) == Set(mode.keys) else {
            throw ActionRegistry.Failure(message: "Enter targets for every day in this schedule.")
        }
        for value in variants.values { try value.validate() }
    }
}

extension AppStore {
    var targetTrainingDay: Bool {
        todayTrainingKind.read { trainedToday || training.active.map { Clock.key($0.start) == todayKey } == true || trainingDue }
    }
    var todayTargets: FoodModel.Targets { targets(for: todayKey) }
    func targets(for day: DayKey) -> FoodModel.Targets {
        food.targets(for: day, trained: day == todayKey ? targetTrainingDay : training.historicalTrainingDay(day))
    }
    var targetDayLabel: String? {
        guard let schedule = todayTargets.schedule, schedule.mode != .same else { return nil }
        if schedule.mode == .training_rest { return targetTrainingDay ? "Training day" : "Rest day" }
        return TargetSchedule.title(schedule.key(for: todayKey, trained: targetTrainingDay))
    }
}
