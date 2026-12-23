import Foundation

extension AppAction {
    /// The guardrail areas a Coach change touches. Empty = not covered by guardrails (always the Approve card).
    var grAreas: [GRArea] {
        switch self {
        case .log(let l):
            var out: [GRArea] = []
            if !l.foods.isEmpty { out.append(.food) }
            if !l.sets.isEmpty { out.append(.workouts) }
            if !l.supplements.isEmpty { out.append(.plan) }
            if l.weight != nil || !l.feelings.isEmpty { out.append(.checkIns) }
            return out
        case .addGroceries, .addPantry, .editPantry, .deletePantry, .editGrocery, .reorderGroceries, .buyGrocery, .removeGrocery, .checkPantry: return [.food]
        case .removeFoodEntry, .editFoodEntry: return [.food]
        case .workout, .toggleSet: return [.workouts]
        case .goal, .logGoalValue, .dismissGoalSuggestion, .peptidePlan, .logPeptide, .removePeptideDose, .mixVial, .supplement, .plan, .tickPlan: return [.plan]
        case .saveCheckIn, .journal: return [.checkIns]
        default: return []
        }
    }

    /// Consequential changes never apply on their own, whatever the mode: targets, deleting or removing anything,
    /// and lightening a session by more than 10%.
    var grAlwaysAsks: Bool {
        switch self {
        case .peptidePlan(let c): return c.action == .remove
        case .logPeptide: return true // Injection proposals always retain an explicit Approve card.
        case .goal, .logGoalValue: return true
        case .target, .removeFoodEntry, .editFoodEntry, .removeGrocery, .deletePantry, .removePeptideDose: return true
        case .log(let log): return log.foods.contains { $0.source == .search || $0.source == .estimate }
        case .plan(let c): return c.action == .remove
        case .supplement(let c): return c.action == .remove
        case .workout(let c): return c.action == .discard || c.action == .move_to_tomorrow || (c.action == .lighter && c.percent > 10)
        default: return false
        }
    }
}

extension ChatEngine {
    /// The mode that applies to an action: the strictest of the areas it touches. nil = not covered.
    func grMode(for a: AppAction) -> (GRArea, GRMode)? {
        a.grAreas.map { ($0, guardrails.mode($0)) }.max { $0.1.strictness < $1.1.strictness }
    }

    /// Runs a model-proposed change through the user's guardrails before it becomes a card.
    /// Ask first: the pending Approve card, unchanged. Tell me after: applied now with source `.coach` (the card shows
    /// it applied, with Undo, and it's in What Coach did). Off: no card; the model is told the area is off.
    func guarded(_ outcome: ToolOutcome, source: ActivityEntry.Source = .coach) -> ToolOutcome {
        guard outcome.ok, outcome.blocks.count == 1, var p = outcome.blocks[0].proposal, p.status == .pending,
              let (area, mode) = grMode(for: p.payload) else { return outcome }
        switch mode {
        case .ask:
            return outcome
        case .off:
            let msg = "You turned off Eden changes for \(area.title). Nothing was changed and no card was shown. "
                + "Tell him plainly; he can turn it back on in Settings, Eden's guardrails."
            return ToolOutcome(output: ToolRunner.json(["ok": false, "error": msg]), ok: false, label: "\(area.title) · off for Eden")
        case .tell:
            guard !p.payload.grAlwaysAsks else { return outcome }
            var out = ((try? JSONSerialization.jsonObject(with: Data(outcome.output.utf8))) as? [String: Any]) ?? [:]
            do {
                let applied = try registry.perform(p.payload, source: source)
                keepUndo(p.id, applied)
                p.status = .applied
                p.result = applied.summary
                if case .addGroceries = p.payload {
                    p.title = "Shopping list"
                    p.lines = store.groceries.needed.map { .init(name: $0.item.name, amount: $0.item.amount) }
                    out["shopping"] = store.groceries.needed.map { ["name": $0.item.name, "amount": $0.item.amount] }
                }
                out["ok"] = true
                out["status"] = "Already applied: The person lets Eden make \(area.title.lowercased()) changes and tell them after. "
                    + "Say it's done; he can undo it from the card or What Eden did."
                out["applied"] = applied.summary
            } catch {
                let reason = (error as? LocalizedError)?.errorDescription ?? "something changed."
                p.status = .failed
                p.result = "Couldn't apply: " + reason
                out = ["ok": false, "error": "Couldn't apply: \(reason)"]
            }
            return ToolOutcome(output: ToolRunner.json(out), ok: p.status == .applied, blocks: [.proposal(p)], label: outcome.label)
        }
    }
}
