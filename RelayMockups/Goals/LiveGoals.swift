import Foundation

extension LiveMapper {
    nonisolated static func goal(_ row: JSONValue) -> Goal? {
        guard let id = LiveCatalog.text(row["id"]), let title = LiveCatalog.text(row["title"]), row["state"].string != "void" else { return nil }
        let target = try? JSONDecoder().decode(GoalTarget.self, from: JSONEncoder().encode(row["target"]))
        // Malformed targets must not silently become tap-to-tick habits.
        if row["kind"].string == "target" && target == nil { return nil }
        let days = row["schedule"]["days"].array.compactMap { $0.number.flatMap(Int.init(exactly:)) }
        return Goal(id: id, title: title, kind: target == nil ? .doIt : target?.period == .by_date ? .byDate : .number,
            schedule: days.isEmpty ? Array(1...7) : days, target: target,
            startsOn: LiveCatalog.text(row["starts_on"]) ?? String(row["created_at"].string.prefix(10)).nonEmptyGoalDay,
            endsOn: LiveCatalog.text(row["ends_on"]), backing: target?.metric.backing ?? PlanBacking.infer(title),
            revision: row["revision"].number.flatMap(Int.init(exactly:)), requestID: LiveCatalog.text(row["request_id"]))
    }
    nonisolated static func goalValue(_ row: JSONValue) -> GoalValueCheck? {
        guard row["state"].string != "void", row["status"].string == "done", let value = row["value"].number,
              value.isFinite, value >= 0, let id = LiveCatalog.text(row["id"]),
              let goalID = LiveCatalog.text(row["plan_item_id"]), let date = GoalProgress.date(row["date"].string) else { return nil }
        return GoalValueCheck(id: id, goalID: goalID, day: row["date"].string,
            time: LiveMapper.date(row["created_at"].string) ?? date, value: value, serverID: id,
            revision: row["revision"].number.flatMap(Int.init(exactly:)), requestID: LiveCatalog.text(row["request_id"]))
    }
}
private extension String { nonisolated var nonEmptyGoalDay: String { GoalProgress.date(self) == nil ? "1970-01-01" : self } }

extension CareModel {
    func stampGoal(_ w: LiveWrite, serverID: String?, revision: Int?) {
        if w.resource == "plan-items" {
            for i in goals.indices where goals[i].id == serverID || goals[i].id == "pending:" + w.requestID || goals[i].requestID == w.requestID {
                let old = goals[i].id
                if let serverID { goals[i].id = serverID }
                goals[i].revision = revision; goals[i].requestID = w.requestID
                for j in goalValues.indices where goalValues[j].goalID == old { goalValues[j].goalID = goals[i].id }
            }
        } else if w.resource == "checkins" {
            for i in goalValues.indices where goalValues[i].serverID == serverID && serverID != nil || goalValues[i].requestID == w.requestID || w.target == "goal-value:" + goalValues[i].id {
                goalValues[i].serverID = serverID; goalValues[i].revision = revision; goalValues[i].requestID = w.requestID
            }
        }
    }
    /// The local Undo already restored the old row. Re-key it in place for the server's replacement record.
    func recreateGoal(_ removed: LiveWrite, as inverse: LiveWrite) -> Bool {
        guard removed.target.hasPrefix("goal:"), let old = goal(removed.serverID ?? "pending:" + (removed.previousRequestID ?? removed.requestID)),
              let gi = goals.firstIndex(where: { $0.id == old.id }), let pi = planItemIDs.firstIndex(of: old.id) else { return false }
        var restored = old
        restored.localID = old.localID ?? old.id
        restored.historyIDs = Array(Set((old.historyIDs ?? []) + [old.id]))
        restored.planPosition = pi
        restored.id = "pending:" + inverse.requestID; restored.requestID = inverse.requestID; restored.revision = nil
        goals[gi] = restored; planItemIDs[pi] = restored.id
        return true
    }
    func removeGoalWrite(_ w: LiveWrite, serverID: String?) {
        if w.resource == "plan-items" {
            goals.removeAll { $0.id == serverID || $0.id == "pending:" + w.requestID || $0.requestID == w.requestID }
        } else if w.resource == "checkins" {
            goalValues.removeAll { ($0.serverID == serverID && serverID != nil) || $0.requestID == w.requestID || w.target == "goal-value:" + $0.id }
        }
    }
    func restoreGoalWrite(_ w: LiveWrite) {
        guard case .record(let resource, let payload) = w.content else { return }
        var row = payload.object
        row["id"] = .string(w.serverID ?? "pending:" + w.requestID); row["state"] = .string("confirmed")
        row["request_id"] = .string(w.requestID); row["revision"] = w.revision.map { .number(Double($0)) } ?? .null
        row["created_at"] = .string(ISO8601DateFormatter().string(from: w.createdAt ?? Date.distantPast))
        if resource == "plan-items", ["habit", "target"].contains(payload["kind"].string), let goal = LiveMapper.goal(.object(row)) {
            if let i = goals.firstIndex(where: { $0.id == goal.id || $0.requestID == w.requestID || (w.previousRequestID != nil && $0.requestID == w.previousRequestID) }) {
                var restored = goal; restored.localID = goals[i].localID
                restored.historyIDs = goals[i].historyIDs; restored.planPosition = goals[i].planPosition; goals[i] = restored
            } else { var restored = goal; restored.localID = "pending:" + (w.previousRequestID ?? w.requestID); goals.append(restored) }
        } else if resource == "checkins", let check = LiveMapper.goalValue(.object(row)) {
            goalValues.removeAll { $0.id == check.id || $0.serverID == check.id || $0.requestID == w.requestID || (w.previousRequestID != nil && $0.requestID == w.previousRequestID) }
            var local = check
            if let resolved = goal(local.goalID) { local.goalID = resolved.id }
            if w.target.hasPrefix("goal-value:") { local.id = String(w.target.dropFirst(11)) }
            goalValues.append(local)
        }
    }
}
