import Foundation

// The tools Coach can call. Three families:
//   get_*      read the sample store and return JSON the model answers from
//   show_*     return a block spec the app renders from the store (the model never draws numbers)
//   propose_*  build a proposal card; nothing changes until the user taps Approve
// Every output is JSON text. Failures come back as {"ok": false, "error": "..."} so the model can recover.

struct ToolOutcome {
    var output: String
    var ok: Bool
    var blocks: [BlockSpec] = []
    /// Short label for the activity line ("Read strain · 30 days").
    var label: String
}

enum EngineTools {
    static let namespace = "life"
    static let namespaceDescription = "The app's sample health data on this iPhone (food, training, body, care), charts and change proposals."

    static let readNames = ["get_open_items", "get_today_summary", "get_food_diary", "get_nutrition", "get_training_history", "get_exercise_stats", "find_exercises",
                            "get_active_workout", "get_body_series", "get_recovery_drivers", "get_care", "get_trends", "get_groceries", "match_pantry_food", "what_can_i_make", "total_grocery_meal"]
    static var showNames: [String] { BlockCatalog.names }
    static let proposeNames = ["propose_goal", "propose_goal_value", "propose_resolve_items", "propose_peptide_dose", "propose_peptide_plan", "propose_log", "propose_supplement_change", "propose_plan_change", "propose_target_change",
                               "propose_workout_change", "propose_pin_chart", "propose_remove_food", "propose_replace_food", "propose_check_in",
                               "propose_journal_entry", "propose_plan_tick", "propose_memory"]
    static var allNames: [String] { readNames + ["open_screen", "find_food", "add_to_shopping_list", "add_to_pantry"] + showNames + proposeNames }

    static let appleOnDeviceTools: [String] = [
        "get_today_summary", "get_nutrition", "get_open_items", "get_food_diary", "match_pantry_food", "find_food",
        "find_exercises", "propose_log", "propose_replace_food",
        "add_to_pantry", "add_to_shopping_list", "propose_resolve_items", "open_screen", "show_chart"
    ]

    private static let metricEnum: [String] = Metric.allCases.map(\.rawValue)

    private static func obj(_ props: [String: Any], required: [String] = []) -> [String: Any] {
        ["type": "object", "properties": props, "required": required, "additionalProperties": false]
    }
    private static func str(_ d: String, _ e: [String]? = nil) -> [String: Any] {
        var s: [String: Any] = ["type": "string", "description": d]
        if let e { s["enum"] = e }
        return s
    }
    private static func int(_ d: String) -> [String: Any] { ["type": "integer", "description": d] }
    private static func num(_ d: String) -> [String: Any] { ["type": "number", "description": d] }

    private static var logItemsSchema: [String: Any] {
        let search = obj(["name": str("Food name"),
                          "amount_g_or_ml": num("Amount in the candidate basis unit; never convert g/mL without density"),
                          "source": str("Source", ["search"]), "candidate_id": str("ID returned by find_food")],
                         required: ["name", "amount_g_or_ml", "source", "candidate_id"])
        let nutrients = obj(["kcal": num("Total kcal"), "protein_g": num("Total protein"),
                             "carbs_g": num("Total carbs"), "fat_g": num("Total fat")],
                            required: ["kcal", "protein_g", "carbs_g", "fat_g"])
        let estimate = obj(["name": str("Food name"),
                            "amount": ["anyOf": [["type": "string"], ["type": "number"]]],
                            "estimate": nutrients, "confidence": str("Estimate confidence", ["low", "medium"]),
                            "source_url": str("https URL of the page the numbers came from (web lookup); omit for your own estimate")],
                           required: ["name", "amount", "estimate", "confidence"])
        return ["type": "array", "minItems": 1, "maxItems": 20, "items": ["anyOf": [search, estimate]]]
    }

    static let dayHelp = "\"today\", \"yesterday\", a weekday like \"monday\" (the most recent one), or YYYY-MM-DD."

    static var specs: [FunctionToolSpec] {
        [
            FunctionToolSpec(name: "get_open_items", description: "Read unfinished items, including backlog, and their available answers.", parameters: obj([:])),
            FunctionToolSpec(name: "propose_resolve_items", description: "Propose answers to open items in one Approve card. Screen-opening answers require open_screen instead.",
                             parameters: obj(["ids": ["type": "array", "items": ["type": "string"]],
                                              "answer": str("Which answer to apply", ["primary", "secondary", "clear"])], required: ["ids", "answer"])),
            FunctionToolSpec(name: "open_screen", description: "Open an app screen immediately, or start a requested workout locally.",
                             parameters: obj(["screen": str("Screen to open.", AppCapabilities.all.map(\.rawValue)),
                                              "routine": str("Optional routine for start_workout."),
                                              "day": str("Optional food diary day. " + dayHelp)], required: ["screen"])),
            FunctionToolSpec(name: "get_groceries", description: "Read the shopping list, pantry (including pack_size when known) and grocery suggestions.", parameters: obj([:])),
            FunctionToolSpec(name: "match_pantry_food", description: "Match a reported food against the pantry and recent delivered groceries. Results include pack_size when known. If needs_clarification is true, ask which product they ate before proposing a log or correction.",
                             parameters: obj(["query": str("Reported food or product name, without the eaten portion."),
                                              "pack_size": str("Optional package size the person explicitly chose.")], required: ["query"])),
            FunctionToolSpec(name: "what_can_i_make", description: "Read kitchen JSON, pantry food labels and today's remaining calories/protein. Suggest 1–3 pantry-only meals with amounts; use total_grocery_meal for nutrition, never invent numbers. Offer to log or add missing items.", parameters: obj([:])),
            FunctionToolSpec(name: "total_grocery_meal", description: "Calculate a suggested meal from gram-based pantry food labels. Required before quoting meal calories or macros; missing labels fail rather than estimate.",
                             parameters: obj(["items": ["type": "array", "items": obj(["food_id": str("Pantry food ID"), "grams": num("Grams to use")], required: ["food_id", "grams"])]], required: ["items"])),
            FunctionToolSpec(name: "add_to_shopping_list", description: "Add requested groceries, respecting food guardrails. Tell me after applies immediately with Undo and shows the list; Ask first shows approval; Off changes nothing.",
                             parameters: obj(["items": ["type": "array", "items": obj(["name": str("Item name"), "quantity": num("Optional positive quantity"), "unit": str("Optional unit")], required: ["name"])]], required: ["items"])),
            FunctionToolSpec(name: "add_to_pantry", description: "Add foods the person owns to their pantry as lots and owner counts, respecting food guardrails. Defaults to 1 each. Never log these as eaten. Use one call with every item when the person lists several.",
                             parameters: obj(["items": ["type": "array", "items": obj(["name": str("Item name"), "quantity": num("Optional positive quantity"), "unit": str("Optional unit")], required: ["name"])]], required: ["items"])),
            FunctionToolSpec(name: "get_today_summary",
                             description: "Today so far: food totals vs targets, last night's sleep, recovery, HRV and resting heart rate vs normal, strain and steps so far, weight, training (running workout, next routine, sessions this week), plan ticks and supplements.",
                             parameters: obj([:])),
            FunctionToolSpec(name: "get_food_diary",
                             description: "Every meal and item logged on one day with calories and macros, plus the day's totals and targets.",
                             parameters: obj(["day": str("Which day: " + dayHelp)], required: ["day"])),
            FunctionToolSpec(name: "get_nutrition",
                             description: "Daily calorie and macro totals over a range (the sample diary holds 14 days), averages over logged days, protein-floor hits and targets.",
                             parameters: obj(["range_days": int("Days back including today, 3–14.")], required: ["range_days"])),
            FunctionToolSpec(name: "get_training_history",
                             description: "Finished workouts over a range: routine, duration, sets, volume and top sets; sessions per week; the rotation and next routine.",
                             parameters: obj(["range_days": int("Days back, 7–30.")], required: ["range_days"])),
            FunctionToolSpec(name: "find_exercises",
                             description: "Find up to eight exercises by primary muscle/group, equipment and name. Read-only. Use for alternatives when equipment is busy or planning a routine. Use muscle Mobility for stretches and cardio.",
                             parameters: obj(["muscle": str("Optional muscle or group, such as chest, back, legs or shoulders."),
                                              "equipment": str("Optional equipment, such as dumbbell, barbell, cable or body only."),
                                              "query": str("Optional exercise name or search words.")])),
            FunctionToolSpec(name: "get_exercise_stats",
                             description: "One exercise's sessions (top set, sets, volume, estimated 1RM) and records.",
                             parameters: obj(["exercise": str("Exercise name, e.g. \"Bench Press\".")], required: ["exercise"])),
            FunctionToolSpec(name: "get_active_workout",
                             description: "The running workout (exercises, sets done and to do) if any, and the next routine with last time's numbers.",
                             parameters: obj([:])),
            FunctionToolSpec(name: "get_body_series",
                             description: "Daily values of one body or food metric with mean, min, max, latest, the previous period's mean, the normal range and the target.",
                             parameters: obj(["metric": str("Metric.", metricEnum), "range_days": int("Days back including today, 3–60.")],
                                             required: ["metric", "range_days"])),
            FunctionToolSpec(name: "get_recovery_drivers",
                             description: "Which logged habits go with higher or lower next-morning WHOOP recovery? Up to five exploratory patterns over the last 90 days, with group means and counts. Associations only, not causes or medical advice. Do not recommend supplement or dose changes from these patterns.",
                             parameters: obj([:])),
            FunctionToolSpec(name: "get_care",
                             description: "The plan (commandments) with today's ticks and what the data says, supplements with today's doses, recent evening check-ins, journal entries, peptide plans, injections and vials. Logs doses the person reports; never calculates or recommends doses.",
                             parameters: obj([:])),
            FunctionToolSpec(name: "get_trends",
                             description: "Weekly averages of a metric and its change; with a second metric, the day-by-day pairs and their correlation (same day, or metric_b the next day).",
                             parameters: obj(["metric_a": str("First metric.", metricEnum),
                                              "metric_b": str("Optional second metric, or empty.", [""] + metricEnum),
                                              "lag_days": int("0 = same day, 1 = metric_b the day after metric_a."),
                                              "range_days": int("Days back, 7–60.")],
                                             required: ["metric_a", "metric_b", "lag_days", "range_days"])),

            FunctionToolSpec(name: "find_food", description: "Look up documented nutrition in Life's food databases (Open Food Facts, USDA, Canadian Nutrient File). Returns up to five candidates with nutrients, basis units and candidate IDs for food proposals.",
                             parameters: obj(["query": str("Food or brand to find.")], required: ["query"])),
            FunctionToolSpec(name: "propose_log",
                             description: "Propose a log for approval. Use text for local matches, or items for search candidates/estimates. Estimate nutrients are TOTALS for the stated amount. Never claim it is saved.",
                             parameters: obj(["text": str("The user's words, e.g. \"2 eggs and toast\" or \"bench 185 for 8\"."),
                                              "meal": str("Meal for food, or empty to pick by time.", ["", "breakfast", "lunch", "snack", "dinner"]),
                                              "items": logItemsSchema], required: [])),
            FunctionToolSpec(name: "propose_peptide_dose",
                             description: "Propose recording an injection with an Approve card. Logs doses the person reports; never calculates or recommends doses.",
                             parameters: obj(["product": str("Product in the peptide plan"), "amount_mg": num("Reported amount in mg; omit to use the plan"),
                                              "amount": num("Amount the person reported in the selected unit"), "unit": str("Reported unit", PeptideUnits.all), "notes": str("Notes the person reported"),
                                              "site": str("Injection site", PeptideSites.all), "user_statement": str("the person's exact words")], required: ["product", "user_statement"])),
            FunctionToolSpec(name: "propose_peptide_plan",
                             description: "Propose adding, changing or removing the person's peptide plan with an Approve card. Logs doses the person reports; never calculates or recommends doses.",
                             parameters: obj(["action": str("Change", PeptidePlanChange.Action.allCases.map(\.rawValue)), "product": str("Product name"),
                                              "dose_mg": num("Reported amount in mg"),
                                              "amount": num("Amount the person reported in the selected unit"), "unit": str("Reported unit", PeptideUnits.all), "notes": str("Notes the person reported"), "weekdays": ["type": "array", "items": ["type": "integer", "minimum": 1, "maximum": 7]],
                                              "timing": str("Time of day the person stated")], required: ["action", "product"])),
            FunctionToolSpec(name: "propose_supplement_change",
                             description: "Propose adding a supplement, changing its dose or time, or removing it. Shows an Approve card.",
                             parameters: obj(["action": str("Change.", SupplementChange.Action.allCases.map(\.rawValue)),
                                              "name": str("Supplement name."),
                                              "dose": str("New dose like \"500 mg\", or empty."),
                                              "timing": str("When, like \"With dinner\", or empty.")],
                                             required: ["action", "name", "dose", "timing"])),
            FunctionToolSpec(name: "propose_goal", description: "Propose adding, editing or removing a custom goal, always with an Approve card and Undo. Life never adds goals by itself: only when the person asks or approves a suggestion. Read get_care first for existing goal IDs.",
                parameters: obj(["action": str("Change", ["add", "edit", "remove"]), "goal": str("Existing goal ID or exact title for edit/remove"),
                    "kind": str("Kind", ["do_it", "number", "by_date"]), "title": str("Goal title"), "value": num("Nonnegative target"), "unit": str("Unit"),
                    "direction": str("Direction", ["at_least", "at_most"]), "period": str("Period", ["day", "week", "by_date"]), "start_value": num("Starting value"),
                    "deadline": str("Required for by_date: YYYY-MM-DD"), "metric": str("Tracking", GoalTarget.Metric.allCases.map(\.rawValue)),
                    "exercise": str("Exercise name required for exercise_1rm"), "days": ["type": "array", "items": ["type": "integer", "minimum": 1, "maximum": 7]]], required: ["action"])),
            FunctionToolSpec(name: "propose_goal_value", description: "Propose logging a nonnegative value for a manual goal. Number goals add this amount; by-date goals record an absolute observation. Always show Approve.",
                parameters: obj(["goal": str("Goal ID or exact title"), "value": num("Value to record")], required: ["goal", "value"])),
            FunctionToolSpec(name: "propose_plan_change",
                             description: "Propose adding, rewording or removing a plan item (commandment). Data-backed items tick themselves from data; manual ones are tapped. Shows an Approve card.",
                             parameters: obj(["action": str("Change.", PlanChange.Action.allCases.map(\.rawValue)),
                                              "item": str("For edit/remove: the item's number (1-based) or words from it. Else empty."),
                                              "new_text": str("For add/edit: the item as a short imperative sentence, e.g. \"Stretch 10 minutes.\" Else empty."),
                                              "backing": str("What ticks it.", PlanBacking.allCases.map(\.rawValue))],
                                             required: ["action", "item", "new_text", "backing"])),
            FunctionToolSpec(name: "propose_target_change",
                             description: "Propose new daily targets. Always ask for approval using the Approve card with old and new values. Approved changes in live variants are saved to the Life server. Pass 0 for any value that should stay.",
                             parameters: obj(["kcal": num("Calories, or 0 to keep."),
                                              "protein": num("Protein target in g, or 0 to keep."),
                                              "protein_floor": num("Protein floor in g, or 0 to keep."),
                                              "carbs": num("Carbs target in g, or 0 to keep."),
                                              "fat": num("Fat target in g, or 0 to keep."),
                                              "reason": str("One short sentence, from the data.")],
                                             required: ["kcal", "protein", "protein_floor", "carbs", "fat", "reason"])),
            FunctionToolSpec(name: "propose_workout_change",
                             description: "Propose starting a routine (shows its workout card with Start), moving today's workout to tomorrow, making it lighter by a percent, or finishing / discarding the running one. Shows an Approve card.",
                             parameters: obj(["action": str("Change.", WorkoutChange.Action.allCases.map(\.rawValue)),
                                              "routine": str("Routine, or empty for the running or next one."),
                                              "percent": int("For lighter: 5–30. Else 0.")],
                                             required: ["action", "routine", "percent"])),
            FunctionToolSpec(name: "propose_pin_chart",
                             description: "Propose pinning a chart to Eden's home so it shows every time.",
                             parameters: obj(["metric": str("Metric.", metricEnum), "range_days": int("Days, 7–60.")], required: ["metric", "range_days"])),
            FunctionToolSpec(name: "propose_remove_food",
                             description: "Propose deleting one logged meal (entry_id from get_food_diary).",
                             parameters: obj(["entry_id": str("The entry_id.")], required: ["entry_id"])),
            FunctionToolSpec(name: "propose_replace_food",
                             description: "Show an approval card to correct an already-saved diary entry in place. Read get_food_diary for IDs first. Pass item_id to replace one item and keep the others, or omit it only when replacing the entire entry. Use find_food candidate IDs or clearly labelled estimates.",
                             parameters: obj(["entry_id": str("The diary entry ID."), "item_id": str("Optional diary item ID to replace."),
                                              "items": logItemsSchema], required: ["entry_id", "items"])),
            FunctionToolSpec(name: "propose_check_in",
                             description: "Propose saving tonight's check-in from the user's words about sleep, energy, soreness, mood or stress (the app scores them).",
                             parameters: obj(["text": str("The user's words, e.g. \"slept badly, legs sore\"."), "note": str("Optional note, or empty.")],
                                             required: ["text", "note"])),
            FunctionToolSpec(name: "propose_journal_entry",
                             description: "Propose adding the user's words to the journal, as they said them.",
                             parameters: obj(["text": str("The entry.")], required: ["text"])),
            FunctionToolSpec(name: "propose_memory",
                             description: "Propose remembering a lasting fact the person told you (a goal, an injury or health note, their schedule, a preference) so you know it in future conversations. Only when they ask you to remember it or clearly state something lasting. Always shows an Approve card. Never store passwords, account numbers or other people's details.",
                             parameters: obj(["text": str("The fact in one short sentence, in the person's terms, e.g. \"Left knee: no deep squats\"."),
                                              "kind": str("goal, health, schedule, preference or other", ["goal", "health", "schedule", "preference", "other"])],
                                             required: ["text", "kind"])),
            FunctionToolSpec(name: "propose_plan_tick",
                             description: "Propose ticking or unticking a plan item for today (for manual items).",
                             parameters: obj(["item": str("Item number (1-based) or words from it."), "on": ["type": "boolean", "description": "true = tick."]],
                                             required: ["item", "on"])),
        ] + BlockCatalog.specs
    }

    /// Tools in the Responses request shape (namespaced by default, flat as a fallback).
    static func toolsJSON(format: ToolFormat) -> [[String: Any]] {
        ResponsesRequest.toolsJSON(specs, format: format, namespace: namespace, namespaceDescription: namespaceDescription)
    }

    static func label(_ name: String, _ args: [String: Any]) -> String {
        let m = (args["metric"] as? String).flatMap(Metric.init(loose:))?.title
        switch name {
        case "get_open_items": return "Read open items"
        case "propose_resolve_items": return "Close open items"
        case "get_groceries": return "Read groceries"
        case "what_can_i_make": return "Read your kitchen"
        case "total_grocery_meal": return "Total pantry food labels"
        case "add_to_shopping_list": return "Add groceries"
        case "add_to_pantry": return "Add to pantry"
        case "get_today_summary": return "Read today"
        case "get_food_diary": return "Read the food diary"
        case "get_nutrition": return "Read nutrition"
        case "get_training_history": return "Read training history"
        case "get_exercise_stats": return "Read \((args["exercise"] as? String) ?? "exercise") history"
        case "get_active_workout": return "Read the workout"
        case "get_body_series": return "Read \(m ?? "body data")"
        case "get_recovery_drivers": return "Read recovery patterns"
        case "propose_memory": return "Remember"
        case "get_care": return "Read the plan"
        case "get_trends": return "Compared trends"
        case "show_chart": return "\(m ?? "Metric") chart"
        case "show_metric_row": return "Metric tiles"
        case "show_table": return "Table"
        case "show_workout_card": return "Workout card"
        case "show_page": return "Page link"
        case "show_goals": return "Goals"
        case "open_screen": return "Open screen"
        case "match_pantry_food": return "Match pantry food"
        case "find_food": return "Search foods"
        case "propose_replace_food": return "Propose food correction"
        case "find_exercises": return "Find exercises"
        default: return name.hasPrefix("propose_") ? "Proposal" : name
        }
    }
}

// MARK: Runner

/// Reads data and builds proposals; open_screen alone routes immediate UI actions.
@MainActor
final class ToolRunner {
    let store: AppStore
    /// Where plan items get their ticks (owned by the chat engine; defaults inferred from the wording).
    var backing: @MainActor (String) -> PlanBacking = { PlanBacking.infer($0) }

    var kitchenLabels: [JSONValue] = []
    var foodCandidates: [String: CoachFoodCandidate] = [:]
    var pantryMatchNeedsClarification = false

    init(store: AppStore, backing: @escaping @MainActor (String) -> PlanBacking = { PlanBacking.infer($0) }) {
        self.store = store
        self.backing = backing
    }

    func run(name raw: String, arguments: String) -> ToolOutcome {
        let name = Self.bareName(raw)
        let args = ((try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any]) ?? [:]
        let label = EngineTools.label(name, args)
        if name.hasPrefix("show_") { return show(name, args, label) }
        do {
            switch name {
            case "open_screen":
                guard let raw = args["screen"] as? String, let screen = AppCapabilities.Screen(rawValue: raw) else { throw EngineSpecError.missing("screen") }
                let day = (args["day"] as? String).flatMap(resolveDay)
                if args["day"] != nil && day == nil { throw EngineSpecError.invalid("Unrecognised day.") }
                guard let router = store.chat.openScreen else { throw EngineSpecError.invalid("That screen is not available here.") }
                return ok(["opened": try router(AppScreenRequest(screen: screen, routine: args["routine"] as? String, day: day))], label)
            case "get_open_items": return ok(openItemsJSON(), label)
            case "propose_resolve_items": return try proposeResolveItems(args, label)
            case "get_groceries": return ok(grocerySummary(), label)
            case "match_pantry_food": return ok(try matchPantryFood(args), label)
            case "add_to_shopping_list": return try groceryProposal(args, label)
            case "add_to_pantry": return try groceryProposal(args, label, pantry: true)
            case "total_grocery_meal": return ok(try groceryMealTotal(args), label)
            case "what_can_i_make": throw EngineSpecError.invalid("Kitchen reads require runAsync.")
            case "get_today_summary": return ok(todaySummary(), label)
            case "get_food_diary": return ok(try foodDiary(args), label)
            case "get_nutrition": return ok(nutrition(args), label)
            case "get_training_history": return ok(trainingHistory(args), label)
            case "get_exercise_stats": return ok(try exerciseStats(args), label)
            case "find_exercises":
                let matches = ExerciseLibrary.shared.filter(muscle: args["muscle"] as? String,
                    equipment: args["equipment"] as? String, query: args["query"] as? String ?? "")
                return ok(["matches": matches.prefix(8).map { e -> [String: Any] in
                    ["id": e.id, "name": e.name, "equipment": e.equipmentLabel,
                     "primary_muscles": e.primaryMuscles, "secondary_muscles": e.secondaryMuscles, "level": e.level]
                }], label)
            case "get_active_workout": return ok(activeWorkout(), label)
            case "get_body_series": return ok(try bodySeries(args), label)
            case "get_recovery_drivers": return ok(recoveryDrivers(), label)
            case "get_care": return ok(care(), label)
            case "get_trends": return ok(try trends(args), label)
            case "propose_log": return try proposeLog(args, label)
            case "propose_peptide_dose": return try proposePeptideDose(args, label)
            case "propose_peptide_plan": return try proposePeptidePlan(args, label)
            case "propose_supplement_change": return try proposeSupplement(args, label)
            case "propose_goal": return try proposeGoal(args, label)
            case "propose_goal_value": return try proposeGoalValue(args, label)
            case "propose_plan_change": return try proposePlan(args, label)
            case "propose_target_change": return try proposeTargets(args, label)
            case "propose_workout_change": return try proposeWorkout(args, label)
            case "propose_pin_chart": return try proposePin(args, label)
            case "propose_remove_food": return try proposeRemoveFood(args, label)
            case "propose_replace_food": return try proposeReplaceFood(args, label)
            case "propose_check_in": return try proposeCheckIn(args, label)
            case "propose_journal_entry": return try proposeJournal(args, label)
            case "propose_memory": return try proposeMemory(args, label)
            case "propose_plan_tick": return try proposePlanTick(args, label)
            default: throw EngineSpecError.invalid("Unknown tool \(name).")
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? "\(error)"
            return ToolOutcome(output: Self.json(["ok": false, "error": message]), ok: false, label: label)
        }
    }

    /// Namespaced tools may come back qualified (`life.get_today_summary`).
    static func bareName(_ name: String) -> String {
        var n = name
        for sep in [".", "__", "/"] { if let r = n.range(of: sep, options: .backwards) { n = String(n[r.upperBound...]) } }
        return n
    }

    // MARK: Helpers

    private func ok(_ payload: [String: Any], _ label: String) -> ToolOutcome {
        var p = weightDisplays(payload); p["ok"] = true
        return ToolOutcome(output: Self.json(p), ok: true, label: label)
    }

    /// Preserve existing pound fields and add a display companion for every named pound quantity.
    func weightDisplays(_ payload: [String: Any]) -> [String: Any] {
        var result = payload
        for (key, value) in payload {
            if let nested = value as? [String: Any] { result[key] = weightDisplays(nested) }
            else if let rows = value as? [[String: Any]] { result[key] = rows.map(weightDisplays) }
            if key.hasSuffix("_lb") || key.contains("_lb_"), let pounds = (value as? Double) ?? (value as? Int).map(Double.init) {
                result[key.replacingOccurrences(of: "_lb", with: "_display")] = store.weightUnit.show(pounds)
            }
        }
        return result
    }

    func weightFields(_ pounds: Double) -> [String: Any] {
        ["weight_lb": pounds, "weight_display": store.weightUnit.show(pounds)]
    }

    func setFields(_ set: WorkoutSet) -> [String: Any] {
        var fields: [String: Any] = ["reps": set.reps, "text": set.text(unit: store.weightUnit)]
        if let weight = set.weight { fields.merge(weightFields(weight)) { _, new in new } }
        return fields
    }

    static func json(_ o: Any) -> String {
        guard JSONSerialization.isValidJSONObject(o),
              let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return #"{"ok":false,"error":"encoding"}"# }
        return String(decoding: d, as: UTF8.self)
    }

    static func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    static func r0(_ v: Double) -> Int { Int(v.rounded()) }

    var clock: Clock { store.clock }

    /// "today", "yesterday", "monday", "2026-10-05", "-2".
    func resolveDay(_ raw: String) -> DayKey? {
        let s = raw.lowercased().trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s == "today" { return store.todayKey }
        if s == "yesterday" { return clock.key(-1) }
        if let o = Int(s), o <= 0, o > -60 { return clock.key(o) }
        if Clock.date(fromKey: s) != nil { return s }
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let w = names.firstIndex(where: { s.hasPrefix($0) || $0.hasPrefix(s) && s.count >= 3 }) {
            for o in 0...7 where clock.calendar.component(.weekday, from: clock.day(-o)) == w + 1 { return clock.key(-o) }
        }
        return nil
    }

    func dayLabel(_ key: DayKey) -> String {
        guard let d = Clock.date(fromKey: key) else { return key }
        let rel = clock.relativeDay(d)
        return rel == "Today" || rel == "Yesterday" ? "\(rel) (\(Clock.format(d, "EEE MMM d")))" : Clock.format(d, "EEE MMM d")
    }

    func metricJSON(_ m: Metric, _ v: Double) -> Any {
        switch m {
        case .sleep: return ["hours": (v * 100).rounded() / 100, "text": Fmt.hm(v)]
        case .weight, .strain, .spo2, .respRate, .skinTemp: return Self.r1(v)
        default: return Self.r0(v)
        }
    }

    // MARK: get_*

    func todaySummary() -> [String: Any] {
        let key = store.todayKey
        let t = store.totalsSoFar(key)
        let g = store.todayTargets
        var out: [String: Any] = [
            "date": clock.dayTitle, "time": clock.timeText,
            "food": [
                "kcal": Self.r0(t.kcal), "protein_g": Self.r0(t.protein), "carbs_g": Self.r0(t.carbs), "fat_g": Self.r0(t.fat),
                "targets": ["kcal": Self.r0(g.kcal), "protein_g": Self.r0(g.protein), "protein_floor_g": Self.r0(g.proteinFloor),
                            "carbs_g": Self.r0(g.carbs), "fat_g": Self.r0(g.fat)],
                "kcal_left": Self.r0(g.kcal - t.kcal), "protein_left_to_target_g": Self.r0(max(0, g.protein - t.protein)),
                "protein_left_to_floor_g": Self.r0(max(0, g.proteinFloor - t.protein)),
                "meals_logged": store.foodSoFar(key).map { "\($0.meal.title) \(Clock.time($0.time)): \($0.displayTitle)" },
                "meals_not_logged_yet": store.mealsToCome.map(\.title),
            ] as [String: Any],
        ]
        if let d = store.body.today {
            // WHOOP scores today only after you wake, so this can be an earlier day: say which.
            out["body_day"] = d.day == key ? "today" : d.day
            let hrv = store.normal { $0.hrv }, rhr = store.normal { $0.rhr }
            out["sleep_last_night"] = ["hours": (d.sleepHours * 100).rounded() / 100, "text": Fmt.hm(d.sleepHours),
                                       "bedtime": Clock.time(d.bedtime), "wake": Clock.time(d.wake),
                                       "deep": Fmt.hm(d.deep), "rem": Fmt.hm(d.rem), "target_hours": PlanTargets.sleepHours]
            out["recovery_pct"] = Self.r0(d.recovery)
            out["hrv_ms"] = Self.r0(d.hrv)
            out["hrv_normal_range_ms"] = [Self.r0(hrv.lo), Self.r0(hrv.hi)]
            out["rhr_bpm"] = Self.r0(d.rhr)
            out["rhr_normal_range_bpm"] = [Self.r0(rhr.lo), Self.r0(rhr.hi)]
            out["strain_so_far"] = Self.r1(d.strain)
            out["steps_so_far"] = d.steps
            if let v = d.burnedKcal { out[d.day == key && d.dayComplete != true ? "burned_kcal_so_far" : "burned_kcal"] = Self.r0(v) }
            if let v = d.spo2 { out["spo2_pct"] = v }
            if let v = d.respRate { out["breathing_rate_per_min"] = v }
            if let v = store.body.skinTempDelta(on: key) { out["skin_temp_delta_celsius"] = Self.r1(v) }
            if let v = d.sleepNeedHours { out["sleep_need_vs_slept_hours"] = ["needed": v, "slept": d.sleepHours] }
            if let v = d.sleepDebtHours { out["sleep_debt_hours"] = v }
        }
        let watchOnly = store.unmatchedTrackedWorkouts(on: key).filter { $0.source != nil }
        if !watchOnly.isEmpty {
            out["apple_watch_workouts_whoop_missed"] = watchOnly.map { w -> [String: Any] in
                var item: [String: Any] = ["sport": w.sport, "minutes": Self.r0(w.end.timeIntervalSince(w.start) / 60)]
                if let v = w.kcal { item["kcal"] = Self.r0(v) }
                if let v = w.avgHR { item["avg_hr"] = v }
                if let v = w.maxHR { item["max_hr"] = v }
                return item
            }
        }
        if let v = store.healthSteps.vo2Max { out["vo2_max_apple_watch"] = ["value": Self.r1(v.value), "measured": Clock.key(v.at)] }
        let whoop = store.whoopWorkouts(on: key)
        if !whoop.isEmpty {
            out["whoop_workouts"] = whoop.map { w -> [String: Any] in
                var item: [String: Any] = ["sport": w.sport, "minutes": w.end.timeIntervalSince(w.start) / 60]
                if let v = w.strain { item["strain"] = v }
                if let v = w.kcal { item["kcal"] = v }
                if let v = w.avgHR { item["avg_hr"] = v }
                if let v = w.maxHR { item["max_hr"] = v }
                return item
            }
        }
        if store.weighedToday, let weight = store.todayWeight { out.merge(weightFields(weight)) { _, new in new } }
        out["weight_today_lb"] = store.weighedToday ? (store.todayWeight.map(Self.r1) as Any) : "not weighed yet today"
        if let avg = store.weightAverage() { out["weight_7day_avg_lb"] = Self.r1(avg) }
        var training: [String: Any] = ["sessions_last_7_days": store.sessionsThisWeek, "sessions_target_per_week": PlanTargets.sessionsPerWeek,
                                       "done_today": store.workoutsSoFar(key).map(\.name)]
        if let a = store.training.active { training["active_workout"] = "\(a.name), \(a.doneSets) of \(a.totalSets) sets done" }
        if let n = store.training.nextRoutine { training["next_routine"] = n.name }
        if let moved = store.movedWorkoutToday { training["moved_to_tomorrow"] = moved }
        out["training"] = training
        let care = store.care
        let done = care.done[key] ?? []
        out["plan"] = ["ticked": done.count, "items": care.commandments.count]
        out["supplements_taken_today"] = care.doses(on: key).compactMap { care.supplement($0.supplementID)?.name }
        out["supplements_not_taken_yet"] = care.supplements.filter { care.taken($0.id, on: key) == nil }.map { "\($0.name) (\($0.timing))" }
        if clock.isPretending { out["note"] = "The app is pretending it's \(clock.pretend.title.lowercased())." }
        return out
    }

    func foodDiary(_ args: [String: Any]) throws -> [String: Any] {
        let raw = (args["day"] as? String) ?? "today"
        guard let key = resolveDay(raw) else { throw EngineSpecError.invalid("I can't read the day \"\(raw)\". Use " + EngineTools.dayHelp) }
        let entries = store.foodSoFar(key)
        let t = store.totalsSoFar(key)
        let g = store.targets(for: key)
        var out: [String: Any] = ["day": key, "label": dayLabel(key)]
        out["entries"] = entries.map { e -> [String: Any] in
            ["entry_id": e.id.uuidString, "meal": e.meal.title, "time": Clock.time(e.time), "title": e.displayTitle,
             "kcal": Self.r0(e.macros.kcal), "protein_g": Self.r0(e.macros.protein),
             "items": e.items.map { i -> [String: Any] in
                 ["item_id": i.id.uuidString, "name": i.name, "amount": i.amount, "kcal": Self.r0(i.kcal), "protein_g": Self.r0(i.protein),
                  "carbs_g": Self.r0(i.carbs), "fat_g": Self.r0(i.fat), "source": i.source.badge.1]
             }]
        }
        out["totals"] = ["kcal": Self.r0(t.kcal), "protein_g": Self.r0(t.protein), "carbs_g": Self.r0(t.carbs), "fat_g": Self.r0(t.fat)]
        out["targets"] = ["kcal": Self.r0(g.kcal), "protein_g": Self.r0(g.protein), "protein_floor_g": Self.r0(g.proteinFloor)]
        if entries.isEmpty { out["note"] = "Nothing logged on this day." }
        else if key == store.todayKey { out["note"] = "Today is still being logged." }
        let missing = Set(Meal.allCases).subtracting(entries.map(\.meal))
        if !missing.isEmpty && !entries.isEmpty { out["meals_not_logged"] = Meal.diaryOrder.filter(missing.contains).map(\.title) }
        if store.clock.offset(of: Clock.date(fromKey: key) ?? clock.today) < -13 { out["note"] = "The sample diary only holds the last 14 days." }
        return out
    }

    func nutrition(_ args: [String: Any]) -> [String: Any] {
        let n = min(14, RangeArg.days(args["range_days"], default: 7))
        let g = store.todayTargets
        var days: [[String: Any]] = []
        var logged: [Macros] = []
        var floorHits = 0
        var noLog: [String] = []
        for o in stride(from: -(n - 1), through: 0, by: 1) {
            let key = clock.key(o)
            let es = store.foodSoFar(key)
            if es.isEmpty { noLog.append(dayLabel(key)); continue }
            let t = store.totalsSoFar(key)
            let complete = store.food.isComplete(key)
            days.append(["day": key, "label": dayLabel(key), "kcal": Self.r0(t.kcal), "protein_g": Self.r0(t.protein),
                         "carbs_g": Self.r0(t.carbs), "fat_g": Self.r0(t.fat), "meals": Set(es.map(\.meal)).count,
                         "complete": complete, "today_so_far": o == 0])
            if o != 0 { logged.append(t); if t.protein >= g.proteinFloor { floorHits += 1 } }
        }
        var out: [String: Any] = ["range_days": n, "days": days,
                                  "targets": ["kcal": Self.r0(g.kcal), "protein_g": Self.r0(g.protein), "protein_floor_g": Self.r0(g.proteinFloor)]]
        if !logged.isEmpty {
            let c = Double(logged.count)
            out["averages_excluding_today"] = ["days": logged.count, "kcal": Self.r0(logged.map(\.kcal).reduce(0, +) / c),
                                               "protein_g": Self.r0(logged.map(\.protein).reduce(0, +) / c),
                                               "carbs_g": Self.r0(logged.map(\.carbs).reduce(0, +) / c),
                                               "fat_g": Self.r0(logged.map(\.fat).reduce(0, +) / c)]
            out["protein_floor_hit_days"] = floorHits
        }
        if !noLog.isEmpty { out["days_with_nothing_logged"] = noLog }
        out["note"] = "Days missing a meal read low; 'complete' means breakfast, lunch and dinner were logged."
        return out
    }

    func trainingHistory(_ args: [String: Any]) -> [String: Any] {
        let n = max(7, min(30, RangeArg.days(args["range_days"], default: 30)))
        let from = clock.day(-(n - 1))
        let ws = store.training.finished.filter { $0.start >= from && $0.start <= store.now }
        var out: [String: Any] = ["range_days": n, "sessions": ws.filter { $0.name != TrainingModel.looseName }.count]
        out["workouts"] = ws.map { w -> [String: Any] in
            var o: [String: Any] = ["day": Clock.key(w.start), "label": dayLabel(Clock.key(w.start)), "routine": w.name,
                                    "sets": w.doneSets, "volume_lb": Self.r0(w.volume)]
            if let m = w.durationMinutes { o["minutes"] = m }
            o["top_sets_weights"] = w.exercises.compactMap { $0.topSet.map(setFields) }
            o["top_sets"] = w.exercises.compactMap { e in e.topSet.map { "\(e.name) \($0.text)" } }
            return o
        }
        out["sessions_last_7_days"] = store.sessionsThisWeek
        out["target_per_week"] = PlanTargets.sessionsPerWeek
        out["rotation"] = store.training.routines.map(\.name)
        if let next = store.training.nextRoutine { out["next_routine"] = next.name }
        return out
    }

    func matchExercise(_ raw: String) -> String? {
        let q = raw.lowercased().trimmingCharacters(in: .whitespaces)
        let names = store.training.exerciseLibrary.map(\.name)
        if let exact = names.first(where: { $0.lowercased() == q }) { return exact }
        if let m = Matcher.exerciseName(in: Matcher.tokenize(q), before: .max) { return m }
        return names.first { $0.lowercased().contains(q) || q.contains($0.lowercased()) }
    }

    func exerciseStats(_ args: [String: Any]) throws -> [String: Any] {
        let raw = (args["exercise"] as? String) ?? ""
        guard let name = matchExercise(raw) else {
            throw EngineSpecError.invalid("No exercise called \"\(raw)\". Known: \(store.training.exerciseLibrary.prefix(20).map(\.name).joined(separator: ", ")).")
        }
        let sessions = store.training.sessions(of: name)
        var out: [String: Any] = ["exercise": name, "sessions_count": sessions.count]
        out["sessions"] = sessions.prefix(10).map { s -> [String: Any] in
            var o: [String: Any] = ["day": Clock.key(s.date), "label": dayLabel(Clock.key(s.date)), "routine": s.workout.name,
                                    "sets": s.exercise.doneWorking.map(\.text), "volume_lb": Self.r0(s.exercise.volume)]
            o["sets_weights"] = s.exercise.doneWorking.map(setFields)
            if let t = s.exercise.topSet { o["top_set"] = t.text }
            if let e = s.exercise.doneWorking.compactMap(\.e1RM).max() { o["est_1rm_lb"] = Self.r0(e) }
            return o
        }
        let r = store.training.records(of: name)
        var rec: [String: Any] = [:]
        if let h = r.heaviest { rec["heaviest_weight"] = setFields(h.set); rec["heaviest"] = "\(h.set.text) on \(dayLabel(Clock.key(h.date)))" }
        if let e = r.bestE1RM { rec["best_est_1rm_lb"] = Self.r0(e.value) }
        if let v = r.bestVolume { rec["best_volume_lb"] = Self.r0(v.value) }
        out["records"] = rec
        out["in_routines"] = store.training.routines.filter { $0.exercises.contains { $0.name == name } }.map(\.name)
        if sessions.isEmpty { out["note"] = "No finished sessions of this exercise in the sample history." }
        return out
    }

    func activeWorkout() -> [String: Any] {
        var out: [String: Any] = [:]
        if let w = store.training.active {
            out["active"] = [
                "routine": w.name, "started": Clock.time(w.start), "sets_done": w.doneSets, "sets_total": w.totalSets,
                "current_exercise": w.currentExerciseIndex.map { w.exercises[$0].name } ?? "all done",
                "exercises": w.exercises.map { e -> [String: Any] in
                    ["name": e.name, "sets_weights": e.sets.map(setFields), "done": e.sets.filter { $0.done && !$0.warmup }.map(\.text),
                     "to_do": e.sets.filter { !$0.done && !$0.warmup }.map(\.text)]
                },
            ] as [String: Any]
        } else {
            out["active"] = "No workout running."
        }
        if let r = store.training.nextRoutine {
            out["next_routine"] = ["name": r.name, "minutes_estimate": r.minutes,
                                   "exercises": r.exercises.map { t -> [String: Any] in
                                       var o: [String: Any] = ["name": t.name, "planned": "\(t.sets) × \(t.reps) at \(Fmt.load(t.weight))"]
                                       if let weight = t.weight { o.merge(weightFields(weight)) { _, new in new } }
                                       if let last = store.training.lastPerformance(of: t.name)?.1.topSet { o["last_top_set"] = last.text }
                                       return o
                                   }] as [String: Any]
        }
        out["routines"] = store.training.routines.map(\.name)
        out["trained_today"] = store.trainedToday
        return out
    }

    func recoveryDrivers() -> [String: Any] {
        let drivers = store.recoveryDrivers()
        var output: [String: Any] = [
            "drivers": drivers.map { driver -> [String: Any] in
                ["behaviour": driver.behaviour, "label": driver.label,
                 "withMean": driver.withMean, "withoutMean": driver.withoutMean, "diff": driver.diff,
                 "nWith": driver.nWith, "nWithout": driver.nWithout]
            },
            "range_days": 90,
            "footer": RecoveryDrivers.footer,
            "method": "Behaviours on D-1 paired with recovery on D; at least 6 nights per group, absolute mean difference at least 4, two-sided Welch p < 0.1. Exploratory comparisons, without adjustment for multiple habits or confounders.",
            "logging": "Missing food days are excluded. Without a supplement or training means no logged dose or workout; it does not prove absence. Late training compares training days only. Alcohol is matched by item-name words."
        ]
        if drivers.isEmpty { output["message"] = RecoveryDrivers.emptyMessage }
        return output
    }

    func bodySeries(_ args: [String: Any]) throws -> [String: Any] {
        guard let raw = args["metric"] as? String else { throw EngineSpecError.missing("metric") }
        guard let m = Metric(loose: raw) else { throw EngineSpecError.unknownMetric(raw) }
        let n = RangeArg.days(args["range_days"], default: 30)
        return seriesSummary(m, days: n, includeDays: true)
    }

    /// Shared by get_body_series and show_* outputs, so the numbers the model sees match the block.
    func seriesSummary(_ m: Metric, days n: Int, includeDays: Bool) -> [String: Any] {
        let pts = store.metricSeries(m, days: n)
        let s = store.metricStats(pts)
        var out: [String: Any] = ["metric": m.rawValue, "unit": m.unit, "range_days": n, "days_with_data": pts.filter { $0.value != nil }.count]
        if includeDays {
            out["days"] = pts.reversed().map { p -> [String: Any] in
                var o: [String: Any] = ["day": p.day, "label": dayLabel(p.day)]
                o["value"] = p.value.map { metricJSON(m, $0) } ?? "no data"
                if m == .weight, let weight = p.value { o.merge(weightFields(weight)) { _, new in new } }
                if p.partial { o["so_far"] = true }
                return o
            }
        }
        if m == .weight {
            if s.count > 0 { out["mean_weight"] = weightFields(s.mean) }
            if let minimum = s.min { out["min_weight"] = weightFields(minimum.value) }
            if let maximum = s.max { out["max_weight"] = weightFields(maximum.value) }
            if let latest = s.latest { out["latest_weight"] = weightFields(latest.value) }
        }
        if s.count > 0 {
            var st: [String: Any] = ["mean": metricJSON(m, s.mean), "days_counted": s.count]
            if let x = s.min { st["min"] = ["day": dayLabel(x.day), "value": metricJSON(m, x.value)] }
            if let x = s.max { st["max"] = ["day": dayLabel(x.day), "value": metricJSON(m, x.value)] }
            out["stats_excluding_partial_today"] = st
        }
        if let l = s.latest { out["latest"] = ["day": dayLabel(l.day), "value": metricJSON(m, l.value), "so_far": l.partial] }
        let prev = store.metricStats(store.metricSeries(m, days: n, endingOffset: -n))
        if prev.count > 0 {
            out["previous_period_mean"] = metricJSON(m, prev.mean)
            if s.count > 0 { out["change_vs_previous_period"] = metricJSON(m, s.mean - prev.mean) }
        }
        if let nr = store.metricNormal(m) {
            out["normal_range"] = [metricJSON(m, nr.lo), metricJSON(m, nr.hi)]
        }
        if let t = store.metricTarget(m) { out["target"] = metricJSON(m, t) }
        if m.isFood && n > 14 { out["note"] = "The sample diary only holds 14 days; earlier days have no data." }
        if m == .weight, let a = store.weightAverage() { out["weight_7day_avg_lb"] = Self.r1(a) }
        return out
    }

    func care() -> [String: Any] {
        let key = store.todayKey
        let c = store.care
        let done = c.done[key] ?? []
        var out: [String: Any] = [:]
        out["plan"] = c.commandments.enumerated().map { i, text -> [String: Any] in
            let b = backing(text)
            var o: [String: Any] = ["number": i + 1, "text": text, "ticked_today": done.contains(i),
                                    "days_ticked_last_30": c.count(i, clock: clock), "ticks": b.rawValue]
            if let met = dataMet(b) { o["data_says_met_today"] = met }
            return o
        }
        out["goals"] = goalsState()
        out["peptides"] = peptideState()
        out["supplements"] = c.supplements.map { s -> [String: Any] in
            let last7 = (0..<7).filter { c.taken(s.id, on: clock.key(-$0)) != nil }.count
            return ["name": s.name, "dose": s.dose, "timing": s.timing, "taken_today": c.taken(s.id, on: key) != nil, "days_taken_last_7": last7]
        }
        out["check_ins"] = c.checkIns.sorted { $0.day > $1.day }.prefix(7).map { ci -> [String: Any] in
            var o: [String: Any] = ["day": dayLabel(ci.day)]
            for s in ci.scores { o[s.kind.rawValue] = "\(s.value)/5" + (s.quote.map { " (\"\($0)\")" } ?? "") }
            return o
        }
        if let d = c.draft { out["tonight_draft"] = d.scores.map { "\($0.kind.title) \($0.value)/5" } }
        out["evening_check_in_due"] = c.eveningCheckInDue
        out["journal_recent"] = c.journal.sorted { $0.date > $1.date }.prefix(3).map { ["day": dayLabel(Clock.key($0.date)), "text": $0.text] }
        return out
    }

    /// Whether today's data meets a data-backed plan item. nil for manual items.
    func dataMet(_ b: PlanBacking) -> Bool? {
        switch b {
        case .manual: return nil
        case .protein: return store.totalsSoFar(store.todayKey).protein >= store.todayTargets.proteinFloor
        case .sleep: return store.body.today.map { $0.sleepHours >= PlanTargets.sleepHours }
        case .steps: return store.body.today.map { Double($0.steps) >= PlanTargets.steps }
        case .training: return store.trainedToday
        case .weigh_in: return store.weighedToday
        }
    }

    func trends(_ args: [String: Any]) throws -> [String: Any] {
        guard let ra = args["metric_a"] as? String, let a = Metric(loose: ra) else { throw EngineSpecError.unknownMetric((args["metric_a"] as? String) ?? "") }
        let rb = (args["metric_b"] as? String) ?? ""
        let b = rb.isEmpty ? nil : Metric(loose: rb)
        if !rb.isEmpty && b == nil { throw EngineSpecError.unknownMetric(rb) }
        let n = RangeArg.days(args["range_days"], default: 30)
        let lag = max(0, min(1, (args["lag_days"] as? Int) ?? 0))
        var out: [String: Any] = ["metric_a": a.rawValue, "range_days": n]
        // Weekly means, newest last.
        let pts = store.metricSeries(a, days: n)
        var weeks: [[String: Any]] = []
        var i = pts.count
        while i > 0 {
            let chunk = pts[max(0, i - 7)..<i].filter { $0.value != nil && !$0.partial }
            if !chunk.isEmpty {
                let mean = chunk.map { $0.value! }.reduce(0, +) / Double(chunk.count)
                var week: [String: Any] = ["week_ending": dayLabel(pts[i - 1].day), "mean": metricJSON(a, mean), "days": chunk.count]
                if a == .weight { week.merge(weightFields(mean)) { _, new in new } }
                weeks.insert(week, at: 0)
            }
            i -= 7
        }
        out["weekly_means_a"] = weeks
        if a == .weight {
            let avg = store.body.weightAverage
            if let last = avg.last, let first = avg.last(where: { $0.date <= clock.day(-(n - 1)) }) ?? avg.first {
                let weeksSpan = max(1, last.date.timeIntervalSince(first.date) / (7 * 86_400))
                out["weight_7day_avg_change_lb"] = Self.r1(last.value - first.value)
                out["weight_rate_lb_per_week"] = Self.r1((last.value - first.value) / weeksSpan)
            }
        }
        if let b {
            out["metric_b"] = b.rawValue
            out["lag_days"] = lag
            let pb = store.metricSeries(b, days: n + lag)
            var pairs: [(Double, Double)] = []
            var rows: [[String: Any]] = []
            for (idx, p) in pts.enumerated() {
                let q = pb[idx + lag]
                guard let x = p.value, let y = q.value, !p.partial, !q.partial else { continue }
                pairs.append((x, y))
                var row: [String: Any] = ["day_a": dayLabel(p.day), "a": metricJSON(a, x), "b": metricJSON(b, y)]
                if a == .weight { row["a_weight"] = weightFields(x) }
                if b == .weight { row["b_weight"] = weightFields(y) }
                rows.append(row)
            }
            out["pairs"] = rows
            out["pairs_count"] = pairs.count
            if pairs.count >= 5 {
                let r = Self.pearson(pairs)
                out["correlation_r"] = (r * 100).rounded() / 100
                out["reading"] = abs(r) < 0.2 ? "little or no relationship" : (abs(r) < 0.45 ? "a weak \(r > 0 ? "positive" : "negative") relationship" : "a clear \(r > 0 ? "positive" : "negative") relationship")
                out["caution"] = "Sample data over \(pairs.count) days; correlation is not cause."
            } else {
                out["note"] = "Too few days with both metrics to compare."
            }
        }
        return out
    }

    static func pearson(_ p: [(Double, Double)]) -> Double {
        let n = Double(p.count)
        let mx = p.map(\.0).reduce(0, +) / n, my = p.map(\.1).reduce(0, +) / n
        let cov = p.map { ($0.0 - mx) * ($0.1 - my) }.reduce(0, +)
        let vx = p.map { ($0.0 - mx) * ($0.0 - mx) }.reduce(0, +), vy = p.map { ($0.1 - my) * ($0.1 - my) }.reduce(0, +)
        guard vx > 0, vy > 0 else { return 0 }
        return cov / sqrt(vx * vy)
    }

    func show(_ name: String, _ args: [String: Any], _ label: String) -> ToolOutcome {
        var corrections: [String] = []
        switch BlockCatalog.validate(name: name, args: args, runner: self, corrections: &corrections) {
        case .failure(let failure):
            let errors = failure.errors.map { ["field": $0.field, "code": $0.code, "message": $0.message, "allowed": $0.allowed] as [String: Any] }
            return ToolOutcome(output: Self.json(["ok": false, "errors": errors, "error": failure.errors.map { $0.message + " Allowed: " + $0.allowed.joined(separator: ", ") }.joined(separator: " "), "closest_supported": BlockCatalog.closest(to: name), "retry": "Correct the arguments once; otherwise answer in text."]), ok: false, label: label)
        case .success(let block):
            var result: ToolOutcome
            if let calendar = block.calendarSpec {
                let data = CalendarData(store: store, spec: calendar)
                result = ToolOutcome(output: Self.json(["ok": true, "shown": data.summary, "hits": data.hits, "observed": data.observed, "days": calendar.days]), ok: true, blocks: [block], label: "Calendar")
            } else {
                switch block {
                case .chart(let s): result = showChart(s, label)
                case .metricRow(let s): result = showMetricRow(s, label)
                case .table(let s): result = showTable(s, label)
                case .workout(let s): result = showWorkout(s, label)
                case .page(let s): result = showPage(s, label)
                case .goals:
                    result = ToolOutcome(output: Self.json(["ok": true, "shown": "Goals, targets and today's plan from the store.", "today": todaySummary(), "care": care()]), ok: true, blocks: [block], label: "Goals")
                case .proposal: return ToolOutcome(output: "{}", ok: false, label: label)
                }
            }
            if !corrections.isEmpty {
                var output = (try? JSONSerialization.jsonObject(with: Data(result.output.utf8))) as? [String: Any] ?? [:]
                output["corrections"] = corrections
                result.output = Self.json(output)
            }
            if let kind = args["requested_kind"] as? String, !kind.isEmpty {
                let closest = BlockCatalog.closest(to: kind)
                let limitation = "Life can't draw a \(kind). The closest supported block is a \(closest.replacingOccurrences(of: "show_", with: "").replacingOccurrences(of: "_", with: " "))."
                if closest != name {
                    return ToolOutcome(output: Self.json(["ok": false, "error": limitation, "closest_supported": closest]), ok: false, label: label)
                }
                var output = (try? JSONSerialization.jsonObject(with: Data(result.output.utf8))) as? [String: Any] ?? [:]
                output["limitation"] = limitation
                output["closest_supported"] = closest
                result.output = Self.json(output)
            }
            return result
        }
    }

    // MARK: show_*

    func showChart(_ spec: ChartSpec, _ label: String) -> ToolOutcome {
        var out = seriesSummary(spec.metric, days: spec.days, includeDays: false)
        out["ok"] = true
        out["shown"] = "A \(spec.metric.title.lowercased()) chart over \(spec.days) days is now on screen\(spec.compare == .none ? "" : ", compared with \(spec.compare.rawValue.replacingOccurrences(of: "_", with: " "))"). Don't list its values; refer to the key ones."
        return ToolOutcome(output: Self.json(out), ok: true, blocks: [.chart(spec)], label: label)
    }

    func showMetricRow(_ spec: MetricRowSpec, _ label: String) -> ToolOutcome {
        let key = spec.day ?? store.todayKey
        var tiles: [[String: Any]] = []
        for m in spec.metrics {
            var o: [String: Any] = ["metric": m.rawValue]
            if let v = store.metricValue(m, on: key) {
                o["value"] = metricJSON(m, v.value)
                if v.partial { o["so_far"] = true }
            } else { o["value"] = "no data" }
            if let t = store.metricTarget(m) { o["target"] = metricJSON(m, t) }
            if let nr = store.metricNormal(m) { o["normal_range"] = [metricJSON(m, nr.lo), metricJSON(m, nr.hi)] }
            tiles.append(o)
        }
        let out: [String: Any] = ["ok": true, "day": dayLabel(key), "tiles": tiles, "shown": "Metric tiles are on screen; each opens its full page."]
        return ToolOutcome(output: Self.json(out), ok: true, blocks: [.metricRow(spec)], label: label)
    }

    func showTable(_ spec: TableSpec, _ label: String) -> ToolOutcome {
        var out: [String: Any] = ["ok": true, "range_days": spec.days, "shown": "A table with every daily value is on screen. Don't repeat the rows."]
        out["summaries"] = spec.metrics.map { seriesSummary($0, days: spec.days, includeDays: false) }
        return ToolOutcome(output: Self.json(out), ok: true, blocks: [.table(spec)], label: label)
    }

    func matchRoutine(_ raw: String) -> Routine? {
        let q = raw.lowercased().replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
        if q.isEmpty || q == "next" { return store.training.active.flatMap { a in store.training.routines.first { $0.name == a.name } } ?? store.training.nextRoutine }
        return store.training.routines.first { $0.name.lowercased() == q } ?? store.training.routines.first { q.contains($0.name.lowercased()) }
    }

    func showWorkout(_ spec: WorkoutCardSpec, _ label: String) -> ToolOutcome {
        var out = activeWorkout()
        out["ok"] = true
        out["shown"] = store.training.active.map { "The running \($0.name) workout is on screen; the user can tick sets in the chat." }
            ?? "A \(spec.routine) card is on screen with a Start button. It hasn't started; the user taps Start."
        return ToolOutcome(output: Self.json(out), ok: true, blocks: [.workout(spec)], label: label)
    }

    func showPage(_ spec: PageLinkSpec, _ label: String) -> ToolOutcome {
        let out: [String: Any] = ["ok": true, "shown": "An 'Open full page' link for \(DrillTitle.title(spec)) is on screen."]
        return ToolOutcome(output: Self.json(out), ok: true, blocks: [.page(spec)], label: label)
    }

    // MARK: propose_*

    func proposed(_ p: Proposal, _ extra: [String: Any], _ label: String) -> ToolOutcome {
        var out = weightDisplays(extra)
        out["ok"] = true
        out["status"] = "Shown as a card. Nothing has changed yet: it applies only if the user taps Approve."
        return ToolOutcome(output: Self.json(out), ok: true, blocks: [.proposal(p)], label: label)
    }

    func proposeLog(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        let explicit = try args["items"].map { try explicitFoods($0) }
        let text = ((args["text"] as? String) ?? explicit?.map(\.name).joined(separator: ", ") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw EngineSpecError.missing("text or items") }
        let parse = Matcher.parse(explicit == nil ? text : "", supplements: store.care.supplements, weightUnit: store.weightUnit)
        let now = store.now
        let meal = (args["meal"] as? String).flatMap { Meal(rawValue: $0.lowercased()) } ?? parse.meal ?? Meal.at(now)
        var p = LogPayload(heard: text, meal: meal)
        p.foods = explicit ?? parse.foods.map { FoodItem($0.food, qty: $0.qty) }
        if explicit != nil { p.recordApproval = false }
        if parse.mentionsUsual, let usual = store.food.usual(covering: Set(parse.foods.map(\.food.id))) {
            p.foods = usual.items.map { var i = $0; i.id = UUID(); return i }
            p.usualName = usual.name
        }
        p.sets = parse.sets.map { LogPayload.SetLine(exercise: $0.exercise, weight: $0.weight, reps: $0.reps) }
        p.supplements = parse.supplements.map { LogPayload.Dose(supplementID: $0.supplement.id, dose: $0.dose) }
        p.weight = parse.weight
        p.feelings = parse.feelings.map(\.score)
        p.leftovers = parse.leftovers
        if !p.foods.isEmpty { try requirePantryChoice() }
        guard !p.isEmpty else {
            throw EngineSpecError.invalid("Nothing in \"\(text)\" matched the sample food library, a set, a supplement or a weigh-in\(parse.leftovers.isEmpty ? "" : " (not recognised: \(parse.leftovers.joined(separator: ", ")))"). Call find_food for the unmatched food, then propose_log with a search candidate. If nothing fits, propose an Estimate. Ask at most one size question, offering a common size.")
        }
        var lines: [Proposal.LogLine] = p.foods.map {
            Proposal.LogLine(name: $0.shortName, amount: $0.amount, kcal: Self.r0($0.kcal), protein: Self.r0($0.protein), badge: $0.source.badge.1)
        }
        let active = store.training.active
        lines += p.sets.map { s in
            let ex = s.exercise ?? active.flatMap { $0.currentExerciseIndex.map { i in active!.exercises[i].name } } ?? "Set"
            return Proposal.LogLine(name: ex, amount: active == nil ? "On its own (no workout running)" : "Into \(active!.name)",
                                    trailing: "\(s.weight.map { store.weightUnit.show($0) } ?? "Bodyweight") × \(s.reps)")
        }
        lines += p.supplements.compactMap { d in
            store.care.supplement(d.supplementID).map { Proposal.LogLine(name: $0.name, amount: "Taken now", trailing: d.dose ?? $0.dose) }
        }
        if let w = p.weight { lines.append(Proposal.LogLine(name: "Weigh-in", amount: "Now", trailing: "\(store.weightUnit.show(w))")) }
        lines += p.feelings.map { f in Proposal.LogLine(name: f.kind.title, amount: f.quote.map { "\"\($0)\" · tonight's check-in" } ?? "Tonight's check-in", trailing: "\(f.value)/5") }
        let m = p.foods.macros
        var title = p.usualName ?? (p.foods.isEmpty ? "" : p.foods.summary)
        if title.isEmpty {
            title = !p.sets.isEmpty ? (p.sets.count == 1 ? "1 set" : "\(p.sets.count) sets")
                : (p.weight != nil ? "Weigh-in" : (!p.supplements.isEmpty ? "Supplements" : "Check-in"))
        }
        var note: String?
        if !p.leftovers.isEmpty { note = "Not recognised: \(p.leftovers.joined(separator: ", "))." }
        if p.foods.contains(where: { $0.source == .estimate }) { note = (note.map { $0 + " " } ?? "") + "Amber items are estimates." }
        let proposal = Proposal(kind: .log, title: title, lines: lines, note: note, payload: .log(p))
        var extra: [String: Any] = ["meal": p.foods.isEmpty ? "" : meal.title,
                                    "items": lines.map { l -> [String: Any] in
                                        var o: [String: Any] = ["name": l.name, "amount": l.amount]
                                        if let k = l.kcal { o["kcal"] = k }
                                        if let pr = l.protein { o["protein_g"] = pr }
                                        if let t = l.trailing { o["value"] = t }
                                        if let badge = l.badge { o["badge"] = badge }
                                        return o
                                    }]
        if let weight = p.weight { extra.merge(weightFields(weight)) { _, new in new } }
        if !p.sets.isEmpty {
            extra["sets_weights"] = p.sets.map { set in
                var row: [String: Any] = ["reps": set.reps]
                if let weight = set.weight { row.merge(weightFields(weight)) { _, new in new } }
                return row
            }
        }
        if !p.foods.isEmpty {
            extra["total_kcal"] = Self.r0(m.kcal); extra["total_protein_g"] = Self.r0(m.protein)
            let after = store.totalsSoFar(store.todayKey) + m
            extra["today_after_logging"] = ["kcal": Self.r0(after.kcal), "protein_g": Self.r0(after.protein)]
        }
        if !p.leftovers.isEmpty {
            extra["not_recognised"] = p.leftovers
            extra["next"] = "Search unmatched foods with find_food, then propose them separately as search results or estimates. Do not silently drop them."
        }
        return proposed(proposal, extra, label)
    }

    func matchSupplement(_ raw: String) -> Supplement? {
        let q = raw.lowercased().trimmingCharacters(in: .whitespaces)
        return store.care.supplements.first { s in
            s.id == q || s.name.lowercased() == q || s.aliases.contains(q) || s.name.lowercased().contains(q) || s.aliases.contains { q.contains($0) }
        }
    }

    func proposeSupplement(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let a = (args["action"] as? String).flatMap({ SupplementChange.Action(rawValue: $0) }) else { throw EngineSpecError.missing("action") }
        let name = ((args["name"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw EngineSpecError.missing("name") }
        let dose = ((args["dose"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let timing = ((args["timing"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let existing = matchSupplement(name)
        var rows: [Proposal.Row] = []
        let change: SupplementChange
        switch a {
        case .add:
            if let e = existing { throw EngineSpecError.invalid("\(e.name) is already in the plan (\(e.dose), \(e.timing)). Use change_dose or change_time.") }
            guard !dose.isEmpty else { throw EngineSpecError.missing("dose (ask the user for it; don't guess)") }
            let t = timing.isEmpty ? "Morning" : timing
            change = SupplementChange(action: a, supplementID: nil, name: name.capitalizedFirst, dose: dose, timing: t)
            rows = [.init(label: "Supplement", old: "–", new: change.name), .init(label: "Dose", old: "–", new: dose), .init(label: "When", old: "–", new: t)]
        case .change_dose, .change_time, .remove:
            guard let e = existing else {
                throw EngineSpecError.invalid("No supplement called \"\(name)\" in the plan. In the plan: \(store.care.supplements.map(\.name).joined(separator: ", ")).")
            }
            if a == .change_dose && dose.isEmpty { throw EngineSpecError.missing("dose") }
            if a == .change_time && timing.isEmpty { throw EngineSpecError.missing("timing") }
            change = SupplementChange(action: a, supplementID: e.id, name: e.name,
                                      dose: a == .change_dose ? dose : e.dose, timing: a == .change_time ? timing : e.timing)
            switch a {
            case .change_dose: rows = [.init(label: "Dose", old: e.dose, new: dose)]
            case .change_time: rows = [.init(label: "When", old: e.timing, new: timing)]
            default: rows = [.init(label: "In your plan", old: "\(e.dose) · \(e.timing)", new: "Removed")]
            }
        }
        let title: String = switch a {
        case .add: "Add \(change.name)"
        case .change_dose: "\(change.name) dose"
        case .change_time: "\(change.name) timing"
        case .remove: "Remove \(change.name)"
        }
        let p = Proposal(kind: .supplement, title: title, rows: rows,
                         note: a == .remove ? "Past doses stay in the history." : "Updates Care's supplement list and the checklist.",
                         payload: .supplement(change))
        return proposed(p, ["change": rows.map { "\($0.label): \($0.old) → \($0.new)" }], label)
    }

    func planIndex(_ raw: String) -> Int? {
        let c = store.care.commandments
        let q = raw.lowercased().trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        if let n = Int(q), (1...c.count).contains(n) { return n - 1 }
        if let i = c.firstIndex(where: { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) == q }) { return i }
        let words = Set(q.split(separator: " ").map(String.init).filter { $0.count > 2 })
        let scored = c.enumerated().map { i, t in (i, words.filter { t.lowercased().contains($0) }.count) }.filter { $0.1 > 0 }
        return scored.max { $0.1 < $1.1 }?.0
    }

    func proposePlan(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let a = (args["action"] as? String).flatMap({ PlanChange.Action(rawValue: $0) }) else { throw EngineSpecError.missing("action") }
        var newText = ((args["new_text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !newText.isEmpty && !newText.hasSuffix(".") { newText += "." }
        let item = (args["item"] as? String) ?? ""
        let requested = (args["backing"] as? String).flatMap(PlanBacking.init(rawValue:))
        let change: PlanChange
        var rows: [Proposal.Row]
        switch a {
        case .add:
            guard !newText.isEmpty else { throw EngineSpecError.missing("new_text") }
            if store.care.commandments.contains(where: { $0.lowercased() == newText.lowercased() }) { throw EngineSpecError.invalid("That item is already in the plan.") }
            let b = requested ?? PlanBacking.infer(newText)
            change = PlanChange(action: a, index: nil, oldText: nil, newText: newText, backing: b)
            rows = [.init(label: "Plan item \(store.care.commandments.count + 1)", old: "–", new: newText), .init(label: "Ticks", old: "–", new: b.title)]
        case .edit, .remove:
            guard let i = planIndex(item) else {
                throw EngineSpecError.invalid("No plan item matches \"\(item)\". Items: " + store.care.commandments.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: " "))
            }
            let old = store.care.commandments[i]
            if a == .edit {
                guard !newText.isEmpty else { throw EngineSpecError.missing("new_text") }
                let b = requested ?? backing(old)
                change = PlanChange(action: a, index: i, oldText: old, newText: newText, backing: b)
                rows = [.init(label: "Item \(i + 1)", old: old, new: newText)]
                if b != backing(old) { rows.append(.init(label: "Ticks", old: backing(old).title, new: b.title)) }
            } else {
                change = PlanChange(action: a, index: i, oldText: old, newText: nil, backing: backing(old))
                rows = [.init(label: "Item \(i + 1)", old: old, new: "Removed")]
            }
        }
        let title: String = switch a { case .add: "Add to your plan"; case .edit: "Reword a plan item"; case .remove: "Remove a plan item" }
        let note = a == .remove ? "Its past ticks stay in the history." : (change.backing == .manual ? "You tick it on Care." : "It ticks itself when the data shows it's done.")
        let p = Proposal(kind: .plan, title: title, rows: rows, note: note, payload: .plan(change))
        return proposed(p, ["change": rows.map { "\($0.label): \($0.old) → \($0.new)" }], label)
    }

    func proposeTargets(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        func num(_ k: String) -> Double? { ((args[k] as? Double) ?? (args[k] as? Int).map(Double.init)).flatMap { $0 > 0 ? $0 : nil } }
        let old = store.food.targets
        var new = old
        if let k = num("kcal") { guard (1200...4500).contains(k) else { throw EngineSpecError.invalid("Calories must be 1,200–4,500.") }; new.kcal = k.rounded() }
        if let p = num("protein") { guard (60...350).contains(p) else { throw EngineSpecError.invalid("Protein must be 60–350 g.") }; new.protein = p.rounded() }
        if let f = num("protein_floor") { guard (50...350).contains(f) else { throw EngineSpecError.invalid("Protein floor must be 50–350 g.") }; new.proteinFloor = f.rounded() }
        if let c = num("carbs") { guard (20...800).contains(c) else { throw EngineSpecError.invalid("Carbs must be 20–800 g.") }; new.carbs = c.rounded() }
        if let f = num("fat") { guard (10...400).contains(f) else { throw EngineSpecError.invalid("Fat must be 10–400 g.") }; new.fat = f.rounded() }
        if num("protein") != nil && num("protein_floor") == nil && new.proteinFloor > new.protein { new.proteinFloor = new.protein }
        guard new != old else { throw EngineSpecError.invalid("Those are the current targets; nothing to change.") }
        guard new.proteinFloor <= new.protein else { throw EngineSpecError.invalid("The protein floor can't be above the protein target.") }
        var rows: [Proposal.Row] = []
        if new.kcal != old.kcal { rows.append(.init(label: "Calories", old: "\(Fmt.n(old.kcal)) kcal", new: "\(Fmt.n(new.kcal)) kcal")) }
        if new.protein != old.protein { rows.append(.init(label: "Protein", old: "\(Fmt.n(old.protein)) g", new: "\(Fmt.n(new.protein)) g")) }
        if new.proteinFloor != old.proteinFloor { rows.append(.init(label: "Protein floor", old: "\(Fmt.n(old.proteinFloor)) g", new: "\(Fmt.n(new.proteinFloor)) g")) }
        if new.carbs != old.carbs { rows.append(.init(label: "Carbs", old: "\(Fmt.n(old.carbs)) g", new: "\(Fmt.n(new.carbs)) g")) }
        if new.fat != old.fat { rows.append(.init(label: "Fat", old: "\(Fmt.n(old.fat)) g", new: "\(Fmt.n(new.fat)) g")) }
        let reason = ((args["reason"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let p = Proposal(kind: .target, title: "New daily targets", rows: rows,
                         note: (reason.isEmpty ? "" : reason + " ") + "Applies from today; past days keep their targets.",
                         payload: .target(TargetsChange(old: old, new: new)))
        return proposed(p, ["change": rows.map { "\($0.label): \($0.old) → \($0.new)" }], label)
    }

    func proposeWorkout(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let a = (args["action"] as? String).flatMap({ WorkoutChange.Action(rawValue: $0) }) else { throw EngineSpecError.missing("action") }
        let raw = (args["routine"] as? String) ?? ""
        guard let r = matchRoutine(raw) else { throw EngineSpecError.invalid("No routine called \"\(raw)\".") }
        switch a {
        case .start:
            if let w = store.training.active { throw EngineSpecError.invalid("\(w.name) is already running.") }
            return showWorkout(WorkoutCardSpec(routine: r.name), label)
        case .finish, .discard:
            guard let w = store.training.active else { throw EngineSpecError.invalid("No workout is running.") }
            let p = Proposal(kind: .workout, title: a == .finish ? "Finish \(w.name)" : "Discard \(w.name)",
                             rows: [.init(label: "Sets done", old: "\(w.doneSets) of \(w.totalSets)", new: a == .finish ? "Saved to history" : "Not saved")],
                             note: a == .finish ? "Undone sets are dropped." : "Nothing from this workout is kept.",
                             payload: .workout(WorkoutChange(action: a, routine: w.name, percent: 0)))
            return proposed(p, ["change": a == .finish ? "Finish and save \(w.name)" : "Discard \(w.name)"], label)
        case .move_to_tomorrow:
            if store.training.active != nil { throw EngineSpecError.invalid("A workout is running; finish or discard it before moving it.") }
            if store.trainedToday { throw EngineSpecError.invalid("Already trained today, so there's nothing to move.") }
            let p = Proposal(kind: .workout, title: "Move \(r.name) to tomorrow",
                             rows: [.init(label: "Today", old: r.name, new: "Rest"), .init(label: "Tomorrow", old: "–", new: r.name)],
                             note: "The rotation stays the same; \(r.name) is next whenever you start.",
                             payload: .workout(WorkoutChange(action: a, routine: r.name, percent: 0)))
            return proposed(p, ["change": "Today \(r.name) → rest; tomorrow → \(r.name)"], label)
        case .lighter:
            let pct = max(5, min(30, (args["percent"] as? Int) ?? 10))
            let source: [(String, Double?)] = store.training.active.map { w in w.exercises.map { e in (e.name, e.sets.first { !$0.done && !$0.warmup }?.weight) } }
                ?? r.exercises.map { t in (t.name, store.training.lastPerformance(of: t.name)?.1.topSet?.weight ?? t.weight) }
            let rows = source.prefix(4).compactMap { name, w -> Proposal.Row? in
                guard let w else { return nil }
                return .init(label: name, old: "\(store.weightUnit.show(w))", new: "\(store.weightUnit.show(Self.lighter(w, pct)))")
            }
            let running = store.training.active != nil
            let p = Proposal(kind: .workout, title: "\(running ? "Lighten" : "Start") \(r.name) \(pct)% lighter", rows: rows,
                             note: running ? "Changes the sets you haven't done yet." : "Approving starts \(r.name) with lighter working weights.",
                             payload: .workout(WorkoutChange(action: a, routine: r.name, percent: pct)))
            return proposed(p, ["change": rows.map { "\($0.label): \($0.old) → \($0.new)" }], label)
        }
    }

    func proposePin(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        let spec = try ChartSpec(args: args)
        let p = Proposal(kind: .pin, title: "Pin \(spec.metric.title.lowercased()) to Eden",
                         rows: [.init(label: "Chart", old: "–", new: "\(spec.metric.title), last \(spec.days) days")],
                         note: "It shows on Eden's home every time you open it.", payload: .pinChart(spec))
        return proposed(p, ["chart": "\(spec.metric.rawValue) \(spec.days) days"], label)
    }

    func proposeRemoveFood(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let id = (args["entry_id"] as? String).flatMap(UUID.init(uuidString:)),
              let e = store.food.entries.first(where: { $0.id == id }) else { throw EngineSpecError.invalid("No meal with that entry_id. Call get_food_diary first.") }
        let p = Proposal(kind: .remove, title: "Delete \(e.displayTitle)",
                         rows: [.init(label: "\(e.meal.title) · \(dayLabel(e.day))", old: "\(Fmt.n(e.macros.kcal)) kcal · \(Fmt.n(e.macros.protein)) g protein", new: "Deleted")],
                         note: "You can undo it right after.", payload: .removeFoodEntry(id))
        return proposed(p, ["remove": e.displayTitle], label)
    }

    func proposeCheckIn(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        let text = ((args["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let scores = Matcher.parse(text, supplements: store.care.supplements, weightUnit: store.weightUnit).feelings.map(\.score)
        let draft = store.care.draft?.day == store.todayKey ? store.care.draft?.scores ?? [] : []
        var merged = draft
        for s in scores { if let i = merged.firstIndex(where: { $0.kind == s.kind }) { merged[i] = s } else { merged.append(s) } }
        guard !merged.isEmpty else { throw EngineSpecError.invalid("No feelings recognised in \"\(text)\". Ask how they slept, their energy or soreness.") }
        let note = ((args["note"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let p = Proposal(kind: .checkIn, title: "Tonight's check-in",
                         lines: merged.map { Proposal.LogLine(name: $0.kind.title, amount: $0.quote.map { "\"\($0)\"" } ?? "", trailing: "\($0.value)/5") },
                         note: note.isEmpty ? nil : note, payload: .saveCheckIn(scores: scores, note: note.isEmpty ? nil : note))
        return proposed(p, ["scores": merged.map { "\($0.kind.rawValue) \($0.value)/5" }], label)
    }

    func proposeMemory(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let text = EdenMemory.clean((args["text"] as? String) ?? "") else { throw EngineSpecError.missing("text") }
        let kind = MemoryItem.Kind(rawValue: ((args["kind"] as? String) ?? "").lowercased()) ?? .other
        let item = MemoryItem(text: text, kind: kind, added: store.now, byEden: true)
        let p = Proposal(kind: .journal, title: "Remember this", lines: [Proposal.LogLine(name: text, amount: kind.singular)],
                         payload: .memory(.add(item)))
        return proposed(p, ["remember": text], label)
    }

    func proposeJournal(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        let text = ((args["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw EngineSpecError.missing("text") }
        let p = Proposal(kind: .journal, title: "Add to your journal", lines: [Proposal.LogLine(name: text, amount: Clock.time(store.now))],
                         payload: .journal(text))
        return proposed(p, ["entry": text], label)
    }

    func proposePlanTick(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let i = planIndex((args["item"] as? String) ?? "") else { throw EngineSpecError.invalid("No plan item matches.") }
        let on = (args["on"] as? Bool) ?? true
        let sup = store.care.planSupplement(store.care.commandments[i])
        let was = sup.map { store.care.taken($0.id, on: store.todayKey) != nil } ?? store.care.isDone(i, on: store.todayKey)
        let p = Proposal(kind: .plan, title: on ? "Tick a plan item" : "Untick a plan item",
                         rows: [.init(label: store.care.commandments[i], old: was ? "Ticked" : "Not ticked", new: on ? "Ticked" : "Not ticked")],
                         payload: .tickPlan(index: i, on: on))
        return proposed(p, ["item": store.care.commandments[i]], label)
    }

    /// Takes `pct` off and rounds to the nearest 5 lb (2.5 under 50 lb).
    static func lighter(_ w: Double, _ pct: Int) -> Double {
        let raw = w * (1 - Double(pct) / 100)
        let step = w < 50 ? 2.5 : 5
        return max(step, (raw / step).rounded() * step)
    }
}

/// Titles for page links and drill-down sheets.
enum DrillTitle {
    static func title(_ s: PageLinkSpec) -> String {
        switch s.page {
        case .metric: return s.metric?.title ?? "Metric"
        case .sleep: return "Sleep & recovery"
        case .body: return "Body"
        case .food_day: return "Food diary"
        case .exercise: return s.exercise ?? "Exercise"
        case .exercise_library: return "Exercises"
        case .training_history: return "Training history"
        case .supplements: return "Supplements"
        case .plan: return "Your plan"
        case .check_ins: return "Check-ins"
        case .week: return "Week story"
        }
    }
}
