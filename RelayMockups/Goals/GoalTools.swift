import Foundation

extension ToolRunner {
    func findGoal(_ query: String) throws -> Goal {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let goal = store.care.goal(q) { return goal }
        let matches = store.care.goals.filter { $0.title.caseInsensitiveCompare(q) == .orderedSame }
        guard matches.count == 1, let goal = matches.first else { throw EngineSpecError.invalid("No unique goal matches \"\(q)\". Read get_care for goal IDs.") }
        return goal
    }
    func proposeGoal(_ args: [String: Any], _ label: String = "Goal") throws -> ToolOutcome {
        guard let action = (args["action"] as? String).flatMap(GoalChange.Action.init(rawValue:)) else { throw EngineSpecError.missing("action") }
        let previous: Goal? = action == .add ? nil : try findGoal(args["goal"] as? String ?? "")
        var goal = previous ?? Goal(title: "", kind: .doIt, startsOn: GoalProgress.key(store.now))
        if action != .remove {
            if let title = args["title"] as? String { goal.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let raw = args["kind"] as? String {
                guard let kind = Goal.Kind(rawValue: raw) else { throw EngineSpecError.invalid("Choose do_it, number or by_date.") }
                goal.kind = kind
            } else if action == .add { throw EngineSpecError.missing("kind") }
            if let raw = args["days"] {
                guard let days = raw as? [Int], !days.isEmpty, days.allSatisfy({ (1...7).contains($0) }) else { throw EngineSpecError.invalid("Days must be Monday 1 through Sunday 7.") }
                goal.schedule = Array(Set(days)).sorted()
            }
            if goal.kind == .doIt { goal.target = nil; goal.backing = PlanBacking.infer(goal.title) }
            else {
                var target = goal.target ?? GoalTarget(value: -1, unit: "")
                if let raw = args["value"] {
                    guard let value = (raw as? Double) ?? (raw as? Int).map(Double.init) else { throw EngineSpecError.invalid("Use a numeric target.") }
                    target.value = value
                }
                if let unit = args["unit"] as? String { target.unit = unit.trimmingCharacters(in: .whitespaces) }
                if let raw = args["direction"] as? String {
                    guard let d = GoalTarget.Direction(rawValue: raw) else { throw EngineSpecError.invalid("Use at_least or at_most.") }; target.direction = d
                }
                if let raw = args["period"] as? String {
                    guard let p = GoalTarget.Period(rawValue: raw) else { throw EngineSpecError.invalid("Use day, week or by_date.") }; target.period = p
                }
                if goal.kind == .byDate { target.period = .by_date }
                if let raw = args["metric"] as? String {
                    guard let m = GoalTarget.Metric(rawValue: raw) else { throw EngineSpecError.invalid("Unknown goal metric.") }; target.metric = m
                } else if previous == nil { target.metric = goal.kind == .number ? .infer(title: goal.title, unit: target.unit) : .manual }
                if let exercise = args["exercise"] as? String { target.exercise = exercise.trimmingCharacters(in: .whitespaces) }
                if let value = (args["start_value"] as? Double) ?? (args["start_value"] as? Int).map(Double.init) { target.startValue = value }
                if let deadline = args["deadline"] as? String { goal.endsOn = deadline }
                if target.isWeight {
                    // Existing target values are already pounds; only supplied inputs use the explicit unit.
                    let enteredUnit = (args["unit"] as? String).flatMap(WeightUnit.explicit) ?? .lb
                    if args["value"] != nil { target.value = enteredUnit.toPounds(target.value) }
                    if args["start_value"] != nil { target.startValue = target.startValue.map { enteredUnit.toPounds($0) } }
                    target.unit = "lb"
                }
                goal.target = target; goal.backing = target.metric.backing
                if goal.kind == .byDate, target.startValue == nil {
                    let start = GoalProgress.latest(goal, store, through: goal.startsOn)
                    goal.target?.startValue = start
                }
            }
            try goal.validate()
            if action == .add, store.care.commandments.contains(where: { $0.caseInsensitiveCompare(goal.title) == .orderedSame }) { throw EngineSpecError.invalid("That goal is already in the plan.") }
        }
        let change = GoalChange(action: action, goal: goal, previous: previous)
        let proposal = Proposal(kind: action == .remove ? .remove : .plan,
            title: action == .add ? "Add a goal" : action == .remove ? "Remove a goal" : "Change a goal",
            rows: [.init(label: "Goal", old: previous?.summary(unit: store.weightUnit) ?? "–", new: action == .remove ? "Removed" : goal.summary(unit: store.weightUnit)),
                   .init(label: "Days", old: previous.map { $0.schedule.map { ["M", "T", "W", "T", "F", "S", "S"][$0 - 1] }.joined(separator: " · ") } ?? "–", new: goal.schedule.map { ["M", "T", "W", "T", "F", "S", "S"][$0 - 1] }.joined(separator: " · "))],
            note: goal.target.map { $0.metric.isManual ? "Log updates with the goal controls or tell Eden." : "Tracks itself from \($0.metric.source)." }, payload: .goal(change))
        return proposed(proposal, ["goal": goal.title], label)
    }
    func proposeGoalValue(_ args: [String: Any], _ label: String = "Goal update") throws -> ToolOutcome {
        let goal = try findGoal(args["goal"] as? String ?? "")
        guard goal.kind != .doIt, goal.target?.metric.isManual == true, let value = (args["value"] as? Double) ?? (args["value"] as? Int).map(Double.init), value.isFinite, value >= 0 else {
            throw EngineSpecError.invalid("Choose a manual goal and a nonnegative value.")
        }
        let p = Proposal(kind: .log, title: "Update \(goal.title)", lines: [.init(name: goal.title, amount: "\(FoodDef.fmt(value)) \(goal.target?.unit ?? "")")], payload: .logGoalValue(goal.id, value))
        return proposed(p, ["goal": goal.title, "value": value], label)
    }
    func goalsState() -> [[String: Any]] {
        store.care.goals.map { goal in
            var row: [String: Any] = ["id": goal.id, "title": goal.title, "kind": goal.kind.rawValue, "days": goal.schedule, "starts_on": goal.startsOn]
            if let t = goal.target {
                row["target"] = t.value; row["unit"] = t.unit; row["direction"] = t.direction.rawValue; row["period"] = t.period.rawValue; row["metric"] = t.metric.rawValue
                if t.isWeight { row["weight_lb"] = t.value; row["weight_display"] = store.weightUnit.show(t.value) }
                if goal.kind == .byDate {
                    let p = GoalProgress.byDate(goal, store, GoalProgress.key(store.now))
                    row["current"] = p.current as Any? ?? "no data"; row["fraction"] = p.fraction; row["pace_delta"] = p.paceDelta as Any? ?? "no data"
                    row["days_left"] = p.daysLeft; row["status"] = p.status?.rawValue ?? "no data"; row["deadline"] = goal.endsOn
                } else {
                    let p = GoalProgress.today(goal, store)
                    row["current"] = p.current as Any? ?? "no data"; row["met"] = p.met
                }
            } else if let i = store.care.planItemIDs.firstIndex(of: goal.id) { row["met"] = store.lbPlanStatus(i).met }
            return row
        }
    }
}
