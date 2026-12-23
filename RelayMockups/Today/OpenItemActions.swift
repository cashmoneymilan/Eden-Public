import Foundation

extension ActionRegistry {
    func resolveHalfSaved(ids: [String], void: Bool) throws -> Applied {
        let ids = Set(ids)
        let drafts = OpenItems.drafts(store).filter { ids.contains($0.id) && !store.openItemPrefs.left.contains($0.id) }
        guard !ids.isEmpty, drafts.count == ids.count else { throw Failure(message: "Those unfinished items changed. Refresh the list and try again.") }
        let writes: [LiveWrite] = try void ? drafts.map { draft in
            guard let revision = draft.record["revision"].number.flatMap(Int.init(exactly:)), revision > 0 else {
                throw Failure(message: "Refresh \(draft.record["name"].string.isEmpty ? "this item" : draft.record["name"].string) before removing it; Life needs its latest revision.")
            }
            var payload = draft.record.object
            for key in ["id", "revision", "state", "questions", "request_id", "created_at", "updated_at"] { payload[key] = nil }
            var write = LiveWrite(target: "half-saved:" + draft.id, content: .record(resource: draft.resource, payload: .object(payload)),
                                  serverID: draft.id, revision: revision,
                                  previous: draft.resource == "foods" ? nil : .record(resource: draft.resource, payload: .object(payload)), removal: true)
            write.cancelOnlyUndo = draft.resource == "foods"
            write.commands = [LiveCommands.void(requestID: write.requestID, resource: draft.resource, id: draft.id,
                                                revision: revision, reason: "Cleared in Fresh start", test: false)]
            return write
        } : []
        let local = HalfSavedLocalSnapshot(store: store, ids: ids)
        if void { store.hideHalfSavedLocally(ids) }
        store.openItemPrefs.left.formUnion(ids)
        // Catalog foods cannot be un-voided. Their Undo is available only before the request leaves the
        // queue; LiveWriter's queued-cancel path cancels it instead of trying to recreate a catalog food.
        return Applied(summary: void ? "Cleared \(ids.count) unfinished items" : "Kept \(ids.count) unfinished items",
                       writes: store.usesLiveData ? writes : [], canUndo: { [store] in
            ids.isSubset(of: store.openItemPrefs.left) && writes.filter { $0.cancelOnlyUndo == true }.allSatisfy {
                store.liveWriter?.canCancelUnsent($0) ?? true
            }
        }) { [store] in
            store.openItemPrefs.left.subtract(ids)
            if void { local.restore(store) }
        }
    }

    /// The existing pantry writer caps each batch at 60. Fresh start may cover several deliveries.
    private func checkOpenPantry(_ ids: [String], stillHave: Bool) throws -> Applied {
        var parts: [Applied] = []
        do {
            for start in stride(from: 0, to: ids.count, by: 60) {
                parts.append(try checkPantry(Array(ids[start..<min(start + 60, ids.count)]), stillHave: stillHave))
            }
        } catch { parts.reversed().forEach { $0.undo() }; throw error }
        let after = store.groceries.pantry
        return Applied(summary: "Checked groceries", writes: parts.flatMap(\.writes),
                       canUndo: { [store] in GroceryModel.samePantry(store.groceries.pantry, after) }) { parts.reversed().forEach { $0.undo() } }
    }

    /// Validate the whole selection before applying anything. One activity entry and one Undo, including Clear the rest.
    func resolveOpenItems(_ selections: [ResolvedItem]) throws -> Applied {
        guard !selections.isEmpty, Set(selections).count == selections.count else { throw Failure(message: "Choose the open items to resolve.") }
        let current = OpenItems.compute(store: store, now: store.now)
        for selection in selections {
            guard let item = current.first(where: { $0.id == selection.id }) else { throw Failure(message: "An item has changed. Read the open items again.") }
            let allowed = item.actions.map(\.effect) + (item.kind == .groceries ? OpenItems.groceryActions(store: store, now: store.now).map(\.effect) : [])
            guard allowed.contains(selection.effect) else { throw Failure(message: "That answer has changed. Read the open items again.") }
            switch selection.effect {
            case .perform, .resolveHalfSaved: break
            default: throw Failure(message: "This answer opens a screen. Use open_screen instead.")
            }
        }
        var parts: [Applied] = []
        do {
            for selection in selections {
                switch selection.effect {
                case .perform(.checkPantry(let ids, let stillHave)):
                    parts.append(try checkOpenPantry(ids, stillHave: stillHave))
                case .perform(let action): parts.append(try performLocal(action))
                case .resolveHalfSaved(let ids, let how): parts.append(try resolveHalfSaved(ids: ids, void: how == .void))
                default: break
                }
            }
        } catch { parts.reversed().forEach { $0.undo() }; throw error }
        let suggestion = selections.contains { selection in current.contains { $0.id == selection.id && $0.kind == .goalSuggestion } }
        let day = store.todayKey, wasAnswered = store.goalSuggestionPrefs.answered.contains(day)
        if suggestion { store.goalSuggestionPrefs.answered.insert(day) }
        let pantryAfter = store.groceries.pantry
        let nonGroceryParts = zip(selections, parts).filter { $0.0.id != "groceries" }.map(\.1)
        let count = selections.reduce(0) { count, selection in
            switch selection.effect {
            case .resolveHalfSaved(let ids, _), .perform(.checkPantry(let ids, _)): count + ids.count
            default: count + 1
            }
        }
        return Applied(summary: "Closed \(count) open items", writes: parts.flatMap(\.writes), canUndo: { [store] in
            GroceryModel.samePantry(store.groceries.pantry, pantryAfter) && nonGroceryParts.allSatisfy { $0.canUndo() }
        }) {
            parts.reversed().forEach { $0.undo() }
            if suggestion && !wasAnswered { store.goalSuggestionPrefs.answered.remove(day) }
        }
    }
}


extension AppStore {
    /// Called on receipt changes and after refresh; the link survives relaunch/offline capture.
    func resolveSavedLabels() {
        guard let live else { return }
        for (request, draft) in pendingLabelResolutions {
            let confirmed = live.records("foods").contains { $0["request_id"].string == request && $0["state"].string == "confirmed" }
            let saved: Bool
            if case .saved = live.requestState(for: request) { saved = true } else { saved = confirmed }
            guard saved else { continue }
            if openItemPrefs.left.contains(draft) { pendingLabelResolutions[request] = nil; continue }
            do {
                _ = try chat.registry.perform(.resolveHalfSaved(ids: [draft], void: true), source: .you)
                pendingLabelResolutions[request] = nil
            } catch { live.issue = "The label saved. The unfinished item still needs clearing: " + error.localizedDescription }
        }
    }
}


/// Only the affected local rows are restored, so Undo cannot roll back unrelated logs made meanwhile.
private struct HalfSavedLocalSnapshot {
    var foods: [(Int, FoodEntry)]
    var workouts: [(Int, Workout)]
    var supplements: [(Int, SupplementDose)]
    var peptides: [(Int, PeptideDose)]
    var weights: [(Int, WeighIn)]
    var catalog: [(Int, JSONValue)]
    init(store: AppStore, ids: Set<String>) {
        catalog = (store.liveExtras.foods ?? []).enumerated().filter { ids.contains($0.element["id"].string) }.map { ($0.offset, $0.element) }
        foods = store.food.entries.enumerated().filter { ids.contains($0.element.serverID ?? "") }.map { ($0.offset, $0.element) }
        workouts = store.training.history.enumerated().filter { ids.contains($0.element.serverID ?? "") }.map { ($0.offset, $0.element) }
        supplements = store.care.doses.enumerated().filter { ids.contains($0.element.serverID ?? "") }.map { ($0.offset, $0.element) }
        peptides = store.care.peptideDoses.enumerated().filter { ids.contains($0.element.serverID ?? "") }.map { ($0.offset, $0.element) }
        weights = store.body.weighIns.enumerated().filter { ids.contains($0.element.serverID ?? "") }.map { ($0.offset, $0.element) }
    }
    func restore(_ store: AppStore) {
        func restored<T: Identifiable>(_ saved: [(Int, T)], into current: [T]) -> [T] {
            var rows = current
            for (index, value) in saved where !rows.contains(where: { $0.id == value.id }) {
                rows.insert(value, at: min(index, rows.count))
            }
            return rows
        }
        if !catalog.isEmpty {
            var records = store.liveExtras.foods ?? []
            for (index, record) in catalog where !records.contains(where: { $0["id"] == record["id"] }) {
                records.insert(record, at: min(index, records.count))
            }
            store.liveExtras.foods = records; LiveCatalog.register(records)
        }
        store.food.entries = restored(foods, into: store.food.entries)
        store.training.history = restored(workouts, into: store.training.history)
        store.care.doses = restored(supplements, into: store.care.doses)
        store.care.peptideDoses = restored(peptides, into: store.care.peptideDoses)
        store.body.weighIns = restored(weights, into: store.body.weighIns)
    }
}

extension AppStore {
    func hideHalfSavedLocally(_ ids: Set<String>) {
        if let catalog = liveExtras.foods, catalog.contains(where: { ids.contains($0["id"].string) }) {
            liveExtras.foods = catalog.filter { !ids.contains($0["id"].string) }
            LiveCatalog.register(liveExtras.foods ?? [])
        }
        food.entries.removeAll { ids.contains($0.serverID ?? "") }
        training.history.removeAll { ids.contains($0.serverID ?? "") }
        care.doses.removeAll { ids.contains($0.serverID ?? "") }
        care.peptideDoses.removeAll { ids.contains($0.serverID ?? "") }
        body.weighIns.removeAll { ids.contains($0.serverID ?? "") }
    }
}
