import Foundation
import CoreFoundation

struct BlockAction: Codable, Hashable, Identifiable {
    var id = UUID()
    var label: String
    var action: AppAction
    /// Preserve the target wording so a reordered plan cannot redirect an old button.
    var planItem: String? = nil
}

extension BlockSpec {
    var actions: [BlockAction] {
        get {
            switch self {
            case .chart(let s): s.actions ?? []
            case .metricRow(let s): s.actions ?? []
            case .table(let s): s.actions ?? []
            case .workout(let s): s.actions ?? []
            case .page(let s): s.actions ?? []
            case .goals(let s): s.actions ?? []
            case .proposal: []
            }
        }
        set {
            let value = newValue.isEmpty ? nil : Array(newValue.prefix(2))
            switch self {
            case .chart(var s): s.actions = value; self = .chart(s)
            case .metricRow(var s): s.actions = value; self = .metricRow(s)
            case .table(var s): s.actions = value; self = .table(s)
            case .workout(var s): s.actions = value; self = .workout(s)
            case .page(var s): s.actions = value; self = .page(s)
            case .goals(var s): s.actions = value; self = .goals(s)
            case .proposal: break
            }
        }
    }
}

/// Nested argument validation owned by BlockCatalog. Never accepts model-supplied macros or arbitrary AppActions.
enum BlockActionCatalog {
    static var schema: [String: Any] {
        let string: [String: Any] = ["type": "string", "minLength": 1]
        func variant(_ kind: String, _ fields: [String: Any], required: [String]) -> [String: Any] {
            ["type": "object", "properties": fields.merging(["kind": ["type": "string", "enum": [kind]], "label": string]) { a, _ in a },
             "required": ["kind", "label"] + required, "additionalProperties": false]
        }
        return ["type": "array", "maxItems": 2, "items": ["anyOf": [
            variant("log_food", ["items": ["type": "array", "minItems": 1, "items": [
                "type": "object", "properties": ["name": string, "amount": ["type": "number", "exclusiveMinimum": 0]],
                "required": ["name", "amount"], "additionalProperties": false]]], required: ["items"]),
            variant("log_supplement", ["name": string, "dose": string], required: ["name"]),
            variant("start_workout", ["routine": string], required: ["routine"]),
            variant("tick_plan", ["item": string], required: ["item"])
        ]]]
    }

    static func decode(_ raw: Any?, store: AppStore) -> (actions: [BlockAction], corrections: [String]) {
        guard let raw else { return ([], []) }
        guard let list = raw as? [Any] else { return ([], ["actions must be an array; dropped actions."]) }
        var actions: [BlockAction] = [], corrections: [String] = []
        for (index, value) in list.enumerated() {
            do {
                guard actions.count < 2 else { throw EngineSpecError.invalid("At most two actions are supported.") }
                guard let args = value as? [String: Any] else { throw EngineSpecError.invalid("Expected an action object.") }
                let label = try text(args, "label"), kind = try text(args, "kind")
                let allowed: Set<String>
                switch kind {
                case "log_food": allowed = ["label", "kind", "items"]
                case "log_supplement": allowed = ["label", "kind", "name", "dose"]
                case "start_workout": allowed = ["label", "kind", "routine"]
                case "tick_plan": allowed = ["label", "kind", "item"]
                default: throw EngineSpecError.invalid("Unknown action kind \(kind). Use log_food, log_supplement, start_workout or tick_plan.")
                }
                guard Set(args.keys).isSubset(of: allowed) else { throw EngineSpecError.invalid("Unknown action fields. Allowed: \(allowed.sorted().joined(separator: ", ")).") }
                let action: AppAction
                var planItem: String?
                switch kind {
                case "log_food":
                    guard let items = args["items"] as? [[String: Any]], !items.isEmpty else { throw EngineSpecError.invalid("items must be a nonempty array of name and amount.") }
                    let foods = try items.map { item -> FoodItem in
                        guard Set(item.keys) == ["name", "amount"] else { throw EngineSpecError.invalid("Food items need only name and amount.") }
                        let name = try text(item, "name")
                        guard let food = FoodLibrary.available.first(where: { matches($0.name, name) || $0.aliases.contains(where: { matches($0, name) }) }) else {
                            throw EngineSpecError.invalid("Unknown food \(name); use a food library name.")
                        }
                        guard let number = item["amount"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                              number.doubleValue.isFinite, number.doubleValue > 0 else { throw EngineSpecError.invalid("amount must be a positive finite number in the food's base unit.") }
                        let result = FoodItem(food, qty: number.doubleValue)
                        guard [result.kcal, result.protein, result.carbs, result.fat].allSatisfy({ $0.isFinite && $0 < Double(Int.max) }) else {
                            throw EngineSpecError.invalid("Food amount is too large.")
                        }
                        return result
                    }
                    action = .log(LogPayload(heard: label, meal: Meal.at(store.now), foods: foods, recordApproval: false))
                case "log_supplement":
                    let name = try text(args, "name")
                    guard let supplement = store.care.supplements.first(where: { matches($0.name, name) }) else { throw EngineSpecError.invalid("Unknown supplement \(name).") }
                    let dose = try args["dose"].map { _ in try text(args, "dose") }
                    action = .log(LogPayload(heard: label, meal: Meal.at(store.now), supplements: [.init(supplementID: supplement.id, dose: dose ?? supplement.dose)]))
                case "start_workout":
                    let name = try text(args, "routine")
                    guard let routine = store.training.routines.first(where: { matches($0.name, name) }) else { throw EngineSpecError.invalid("Unknown routine \(name).") }
                    action = .workout(WorkoutChange(action: .start, routine: routine.name, percent: 0))
                default:
                    let item = try text(args, "item")
                    guard let index = store.care.commandments.firstIndex(where: { matches($0, item) }) else { throw EngineSpecError.invalid("Unknown plan item \(item). Use its exact wording.") }
                    planItem = store.care.commandments[index]
                    action = .tickPlan(index: index, on: true)
                }
                actions.append(BlockAction(label: label, action: action, planItem: planItem))
            } catch {
                corrections.append("actions[\(index)] dropped: \(error.localizedDescription)")
            }
        }
        return (actions, corrections)
    }

    private static func text(_ args: [String: Any], _ key: String) throws -> String {
        guard let value = args[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EngineSpecError.missing(key) }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func matches(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
}
