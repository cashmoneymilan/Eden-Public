import Foundation

extension ActionRegistry {
    func addPantry(_ inputs: [GroceryInput]) throws -> Applied {
        guard !inputs.isEmpty, inputs.count <= 60 else { throw Failure(message: "Add between 1 and 60 pantry items.") }
        let items = try inputs.map { try $0.validated() }
        var rows: [GroceryModel.Pantry] = [], writes: [LiveWrite] = []
        for item in items {
            var row = GroceryModel.Pantry(id: "local:" + UUID().uuidString, name: item.name, foodID: item.foodID,
                                          remaining: item.quantity ?? 1, unit: item.unit ?? "each")
            var lot = LiveWrite(target: "pantry:" + row.id, content: .record(resource: "grocery-lots", payload: row.lotPayload))
            row.requestID = lot.requestID; lot.pantryAfter = row
            let count = pantryCount(row, quantity: row.remaining!, before: nil)
            rows.append(row); writes += [lot, count]
        }
        store.groceries.pantry.append(contentsOf: rows)
        return Applied(summary: "Added \(rows.count) \(rows.count == 1 ? "item" : "items") to pantry", writes: store.usesLiveData ? writes : [],
                       canUndo: { [store] in rows.allSatisfy { expected in store.groceries.pantryRow(expected)?.sameContent(as: expected) == true } }) { [store] in
            for row in rows { store.groceries.removePantry(row) }
        }
    }

    func editPantry(_ id: String, name: String?, remaining: Double?, unit: String?) throws -> Applied {
        guard let before = store.groceries.pantry.first(where: { $0.id == id }) else { throw Failure(message: "That pantry item changed. Reopen it.") }
        var after = before
        if let name { after.name = try GroceryInput(name: name).validated().name }
        if let remaining {
            guard remaining.isFinite, remaining >= 0 else { throw Failure(message: "Enter zero or a positive amount left.") }
            after.remaining = remaining; after.toCheck = false
        }
        if let unit {
            let value = unit.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw Failure(message: "Enter a unit.") }; after.unit = value
        }
        guard !after.sameContent(as: before) else { throw Failure(message: "Nothing changed yet.") }
        var writes: [LiveWrite] = []
        if after.name != before.name || after.unit != before.unit {
            var write = pantryLot(after, before: before)
            after.requestID = write.requestID; write.pantryAfter = after; writes.append(write)
        }
        if let amount = after.remaining, remaining != nil || after.unit != before.unit {
            writes.append(pantryCount(after, quantity: amount, before: before))
        }
        if after.remaining == 0 { store.groceries.removePantry(before) } else { store.groceries.replacePantry(after) }
        return pantryApplied("Updated \(after.name)", before: before, after: after, writes: writes)
    }

    func deletePantry(_ id: String) throws -> Applied {
        guard let before = store.groceries.pantry.first(where: { $0.id == id }) else { throw Failure(message: "That pantry item is already gone.") }
        var write = pantryLot(before, before: before); write.removal = true; write.pantryAfter = nil
        store.groceries.removePantry(before)
        return pantryApplied("Deleted \(before.name)", before: before, after: nil, writes: [write])
    }

    func pantryCount(_ item: GroceryModel.Pantry, quantity: Double, before: GroceryModel.Pantry?) -> LiveWrite {
        // A pending lot is resolved to its receipt before LiveWriter sends this event.
        let lotID = item.serverID ?? (item.id.hasPrefix("local:") ? "pending:" + (item.requestID ?? "") : item.id)
        var after = item; after.remaining = quantity; after.toCheck = false
        return LiveWrite(target: "pantry-count:" + item.id + ":" + UUID().uuidString,
                         content: .record(resource: "grocery-events", payload: .object([
                            "lot_id": .string(lotID), "action": .string("count"), "quantity": .number(quantity),
                            "unit": .string(item.unit ?? "each"), "date": .string(store.todayKey), "actual": .bool(true),
                            "decision_note": .string("Counted by the user"), "evidence": .string("Counted by the user in the app")])),
                         pantryBefore: before, pantryAfter: after)
    }

    private func pantryLot(_ item: GroceryModel.Pantry, before: GroceryModel.Pantry) -> LiveWrite {
        LiveWrite(target: "pantry:" + item.id, content: .record(resource: "grocery-lots", payload: item.lotPayload),
                  serverID: before.serverID ?? (before.id.hasPrefix("local:") ? nil : before.id), revision: before.revision,
                  previousRequestID: before.requestID, previous: .record(resource: "grocery-lots", payload: before.lotPayload),
                  pantryBefore: before, pantryAfter: item)
    }
    private func pantryApplied(_ summary: String, before: GroceryModel.Pantry, after: GroceryModel.Pantry?, writes: [LiveWrite]) -> Applied {
        Applied(summary: summary, writes: store.usesLiveData ? writes : [], canUndo: { [store] in
            let current = store.groceries.pantryRow(before)
            return after.map { $0.remaining == 0 ? current == nil : current?.sameContent(as: $0) == true } ?? (current == nil)
        }) { [store] in
            var restored = before
            if let current = store.groceries.pantryRow(before) {
                restored.serverID = current.serverID; restored.revision = current.revision
            }
            store.groceries.replacePantry(restored)
        }
    }

    func editGrocery(_ id: String, item: GroceryInput) throws -> Applied {
        guard let i = store.groceries.shopping.firstIndex(where: { $0.id == id }) else { throw Failure(message: "That shopping item is gone.") }
        let before = store.groceries.shopping[i]
        var after = before; after.item = try item.validated()
        guard after.item != before.item else { throw Failure(message: "Nothing changed yet.") }
        let write = shoppingEdit(after, before: before)
        store.groceries.shopping[i] = after
        return Applied(summary: "Updated \(after.item.name)", writes: store.usesLiveData ? [write] : [], canUndo: { [store] in
            store.groceries.shopping.contains { $0.id == id && $0.item == after.item && $0.status == after.status }
        }) { [store] in
            if let i = store.groceries.shopping.firstIndex(where: { $0.id == id }) { store.groceries.shopping[i].item = before.item }
        }
    }
    func reorderGroceries(_ ids: [String]) throws -> Applied {
        let before = store.groceries.needed
        guard Set(ids) == Set(before.map(\.id)), ids.count == before.count else { throw Failure(message: "The list changed. Try moving the item again.") }
        var writes: [LiveWrite] = []
        for (position, id) in ids.enumerated() {
            guard let i = store.groceries.shopping.firstIndex(where: { $0.id == id }) else { continue }
            var old = store.groceries.shopping[i]
            // The server's previous implicit order must also survive Undo after a refresh sorts the rows.
            old.position = before.firstIndex { $0.id == id }
            store.groceries.shopping[i].position = position
            writes.append(shoppingEdit(store.groceries.shopping[i], before: old))
        }
        return Applied(summary: "Shopping order updated", writes: store.usesLiveData ? writes : [], canUndo: { [store] in
            store.groceries.needed.map(\.id) == ids
        }) { [store] in
            let restored = before.compactMap { row -> GroceryModel.Shopping? in
                guard var current = store.groceries.shopping.first(where: { $0.id == row.id }) else { return nil }
                current.position = row.position; return current
            }
            let affected = Set(before.map(\.id))
            store.groceries.shopping = restored + store.groceries.shopping.filter { !affected.contains($0.id) }
        }
    }
    private func shoppingEdit(_ row: GroceryModel.Shopping, before: GroceryModel.Shopping) -> LiveWrite {
        var previous = before.payload.object
        // Corrections must explicitly clear fields that were absent before the edit, including a first reorder.
        for key in ["quantity", "unit", "food_id", "position"] where previous[key] == nil { previous[key] = .null }
        return LiveWrite(target: "shopping:" + row.id, content: .record(resource: "shopping", payload: row.payload),
                         serverID: before.serverID, revision: before.revision, previousRequestID: before.requestID,
                         previous: .record(resource: "shopping", payload: .object(previous)))
    }
}

extension GroceryModel {
    func pantryRow(_ row: Pantry) -> Pantry? {
        pantry.first { $0.id == row.id || (row.serverID != nil && ($0.id == row.serverID || $0.serverID == row.serverID))
            || (row.requestID != nil && $0.requestID == row.requestID) }
    }
    mutating func removePantry(_ row: Pantry) {
        if let current = pantryRow(row) { pantry.removeAll { $0.id == current.id } }
    }
    mutating func replacePantry(_ row: Pantry) {
        if let current = pantryRow(row), let i = pantry.firstIndex(where: { $0.id == current.id }) { pantry[i] = row }
        else { pantry.append(row) }
    }
}
