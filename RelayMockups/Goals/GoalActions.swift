import Foundation

struct GoalChange: Codable, Hashable {
    enum Action: String, Codable { case add, edit, remove }
    var action: Action
    var goal: Goal
    var previous: Goal? = nil
}

extension Goal {
    func validate() throws {
        func invalid(_ text: String) throws { throw ActionRegistry.Failure(message: text) }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return try invalid("Give the goal a title.") }
        guard GoalProgress.date(startsOn) != nil, !schedule.isEmpty, schedule.allSatisfy({ (1...7).contains($0) }), Set(schedule).count == schedule.count else { return try invalid("Choose valid days for this goal.") }
        if let endsOn, GoalProgress.date(endsOn) == nil || endsOn < startsOn { return try invalid("The deadline must be on or after the start.") }
        if kind == .doIt { guard target == nil else { return try invalid("A do-it goal has no number target.") }; return }
        guard let t = target, t.value.isFinite, t.value >= 0, !t.unit.trimmingCharacters(in: .whitespaces).isEmpty else { return try invalid("Enter a nonnegative target and its unit.") }
        if kind == .byDate {
            guard t.period == .by_date, endsOn != nil, let start = t.startValue, start.isFinite, start >= 0 else { return try invalid("A by-date goal needs a deadline and start value.") }
            guard [.manual, .weight_lb, .exercise_1rm].contains(t.metric) else { return try invalid("Track a by-date goal with weight, a lift or manual updates.") }
        } else if t.period == .by_date || [.weight_lb, .exercise_1rm].contains(t.metric) { return try invalid("Use Reach it by a date for weight or a lift.") }
        if t.metric == .water_ml && t.unit.lowercased() != "ml" { return try invalid("Water goals use mL.") }
        if t.metric == .exercise_1rm && (t.exercise?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) { return try invalid("Choose an exercise for this goal.") }
    }
    var payload: JSONValue {
        var p: [String: JSONValue] = ["title": .string(title), "kind": .string(kind == .doIt ? "habit" : "target"),
            "schedule": .object(["type": .string("weekdays"), "days": .array(schedule.map { .number(Double($0)) })]),
            "starts_on": .string(startsOn), "ends_on": endsOn.map(JSONValue.string) ?? .null,
            "source_status": .string("confirmed"), "confirmed_by_user": .bool(true),
            "evidence": .string("Approved by the user in the app"), "target": .null]
        if let target, let data = try? JSONEncoder().encode(target), let json = try? JSONDecoder().decode(JSONValue.self, from: data) { p["target"] = json }
        return .object(p)
    }
}

extension CareModel {
    func goal(_ id: String) -> Goal? { goals.first { $0.id == id || $0.localID == id || ($0.historyIDs ?? []).contains(id) || "pending:" + ($0.requestID ?? "") == id } }
}

extension ActionRegistry {
    func goal(_ change: GoalChange) throws -> Applied {
        var goal = change.goal
        if change.action != .remove { try goal.validate() }
        let care = store.care
        let before = (care.goals, care.commandments, care.planItemIDs, care.done)
        let existing = care.goal(goal.id)
        if change.action == .add {
            guard existing == nil, !care.commandments.contains(where: { $0.caseInsensitiveCompare(goal.title) == .orderedSame }) else { throw Failure(message: "That goal is already in the plan.") }
        } else {
            guard let existing, let previous = change.previous, existing.sameContent(as: previous) else { throw Failure(message: "That goal changed. Open it again before editing.") }
            goal.id = existing.id; goal.requestID = existing.requestID; goal.revision = existing.revision
            goal.localID = existing.localID; goal.historyIDs = existing.historyIDs; goal.planPosition = existing.planPosition
        }
        if goal.localID == nil { goal.localID = existing?.localID ?? goal.id }
        let oldBacking = store.chat.planBacking[goal.title]
        var writes: [LiveWrite] = []
        if store.usesLiveData {
            var write = LiveWrite(target: "goal:" + (existing?.requestID ?? goal.id), content: .record(resource: "plan-items", payload: goal.payload),
                serverID: existing.flatMap { $0.id.hasPrefix("pending:") || $0.id.hasPrefix("local:") ? nil : $0.id },
                revision: existing?.revision, previousRequestID: existing?.requestID,
                previous: existing.map { .record(resource: "plan-items", payload: $0.payload) }, removal: change.action == .remove)
            if let old = existing, old.id.hasPrefix("pending:") { write.previousRequestID = String(old.id.dropFirst(8)) }
            writes = [write]
            if change.action == .add { goal.id = "pending:" + write.requestID; goal.localID = goal.id }
            goal.requestID = write.requestID
        }
        // Keep the compatibility list in its original order, including all index-based history.
        while care.planItemIDs.count < care.commandments.count { care.planItemIDs.append(nil) }
        switch change.action {
        case .add: care.goals.append(goal); care.commandments.append(goal.title); care.planItemIDs.append(goal.id)
        case .edit:
            if let i = care.goals.firstIndex(where: { $0.id == goal.id }) { care.goals[i] = goal }
            if let i = care.planItemIDs.firstIndex(of: goal.id) { care.commandments[i] = goal.title }
        case .remove:
            care.goals.removeAll { $0.id == goal.id }
            if let i = care.planItemIDs.firstIndex(of: goal.id) {
                care.commandments.remove(at: i); care.planItemIDs.remove(at: i)
                care.done = care.done.mapValues { Set($0.compactMap { $0 == i ? nil : ($0 > i ? $0 - 1 : $0) }) }
            }
        }
        if change.action != .remove, goal.kind == .doIt { setBacking(goal.title, goal.backing) }
        let after = care.goals, titlesAfter = care.commandments, ticksAfter = care.done
        return Applied(summary: "\(goal.title) \(change.action == .remove ? "removed" : change.action == .add ? "added" : "updated")", writes: writes,
            canUndo: { care.goals.count == after.count && zip(care.goals, after).allSatisfy { $0.sameContent(as: $1) } && care.commandments == titlesAfter && care.done == ticksAfter }) {
                let liveWrites = store.liveWrites
                func resolved(_ id: String) -> String {
                    guard id.hasPrefix("pending:") else { return id }
                    return liveWrites.first { "pending:" + $0.requestID == id }?.serverID ?? id
                }
                care.goals = before.0.map { var g = $0; g.id = resolved(g.id); return g }
                care.commandments = before.1; care.planItemIDs = before.2.map { $0.map(resolved) }; care.done = before.3
                if goal.kind == .doIt { setBacking(goal.title, oldBacking) }
            }
    }

    /// Positive values append a check. A negative row adjustment reduces today's most recent checks;
    /// it never sends a negative value to the server. By-date values are absolute observations.
    func logGoalValue(_ id: String, value: Double) throws -> Applied {
        guard let goal = store.care.goal(id), goal.kind != .doIt, goal.target?.metric.isManual == true,
              value.isFinite, goal.kind != .byDate || value >= 0 else { throw Failure(message: "Choose a manual goal and a valid value.") }
        let day = GoalProgress.key(store.now), care = store.care
        var writes: [LiveWrite] = [], before: [GoalValueCheck] = [], added: [GoalValueCheck] = []
        if value >= 0 {
            var check = GoalValueCheck(goalID: goal.id, day: day, time: store.now, value: value)
            let write = goalValueWrite(check)
            if store.usesLiveData { check.requestID = write.requestID; writes.append(write) }
            care.goalValues.append(check); added.append(check)
        } else {
            let checks = care.goalValues.filter { goal.ownsCheck($0.goalID) && $0.day == day && $0.value > 0 }.sorted { $0.time > $1.time }
            guard checks.reduce(0, { $0 + $1.value }) >= -value else { throw Failure(message: "There isn't that much logged today to subtract.") }
            var remaining = -value
            for check in checks where remaining > 0 {
                before.append(check)
                var changed = check; let subtract = min(remaining, check.value); changed.value -= subtract; remaining -= subtract
                let write = goalValueWrite(changed, before: check, removal: changed.value == 0)
                care.goalValues.removeAll { $0.id == check.id }
                if store.usesLiveData { changed.requestID = write.requestID; writes.append(write) }
                if changed.value > 0 { care.goalValues.append(changed); added.append(changed) }
            }
        }
        let affected = Set(before.map(\.id) + added.map(\.id)), expected = added
        return Applied(summary: "\(goal.title): \(FoodDef.fmt(value)) \(goal.target?.unit ?? "")", writes: writes,
            canUndo: { care.goalValues.filter { affected.contains($0.id) }.map { ($0.id, $0.value) }.sorted { $0.0 < $1.0 }.elementsEqual(expected.map { ($0.id, $0.value) }.sorted { $0.0 < $1.0 }, by: ==) }) {
                care.goalValues.removeAll { affected.contains($0.id) }; care.goalValues.append(contentsOf: before)
            }
    }
    func goalValueWrite(_ check: GoalValueCheck, before: GoalValueCheck? = nil, removal: Bool = false) -> LiveWrite {
        LiveWrite(target: "goal-value:" + check.id, content: .record(resource: "checkins", payload: check.payload),
            serverID: before?.serverID, revision: before?.revision, previousRequestID: before?.requestID,
            previous: before.map { .record(resource: "checkins", payload: $0.payload) }, removal: removal)
    }
}

extension GoalValueCheck {
    var payload: JSONValue { .object(["kind": .string("habit"), "plan_item_id": .string(goalID), "date": .string(day),
        "status": .string("done"), "value": .number(value)]) }
}
