import Foundation

extension ActionRegistry {
    func addGroceries(_ inputs: [GroceryInput]) throws -> Applied {
        guard !inputs.isEmpty, inputs.count <= 30 else { throw Failure(message: "Add between 1 and 30 items.") }
        let items = try inputs.map { try $0.validated() }
        let rows = items.enumerated().map { offset, item in GroceryModel.Shopping(id: UUID().uuidString, item: item, addedAt: store.todayKey, position: store.groceries.needed.compactMap(\.position).max().map { $0 + 1 + offset }) }
        let ids = Set(rows.map(\.id))
        let writes = store.usesLiveData ? rows.map { LiveWrite(target: "shopping:" + $0.id, content: .record(resource: "shopping", payload: $0.payload)) } : []
        store.groceries.shopping.append(contentsOf: rows)
        return Applied(summary: "Added \(rows.count) \(rows.count == 1 ? "item" : "items") to your shopping list", writes: writes,
                       canUndo: { [store] in rows.allSatisfy { row in
                           store.groceries.shopping.contains { $0.id == row.id && $0.item == row.item && $0.status == row.status }
                       } }) { [store] in store.groceries.shopping.removeAll { ids.contains($0.id) } }
    }

    func changeGrocery(_ id: String, remove: Bool) throws -> Applied {
        guard let index = store.groceries.shopping.firstIndex(where: { $0.id == id }) else {
            throw Failure(message: "That item is no longer on the list.")
        }
        let before = store.groceries.shopping[index]
        guard remove || before.status == "needed" else { throw Failure(message: "That item is already bought.") }
        var after = before; after.status = "bought"; after.boughtDay = store.todayKey
        let write = LiveWrite(target: "shopping:" + id, content: .record(resource: "shopping", payload: remove ? before.payload : after.payload),
                              serverID: before.serverID, revision: before.revision, previousRequestID: before.requestID,
                              previous: .record(resource: "shopping", payload: before.payload), removal: remove)
        if remove { store.groceries.shopping.remove(at: index) } else { store.groceries.shopping[index] = after }
        return Applied(summary: remove ? "Removed \(before.item.name)" : "Bought \(before.item.name)", writes: store.usesLiveData ? [write] : [],
                       canUndo: { [store] in
                           let current = store.groceries.shopping.first { $0.id == id }
                           return remove ? current == nil : current?.item == after.item && current?.status == after.status
                       }) { [store] in
            // Keep receipt metadata that may have arrived while the Undo was visible.
            let current = store.groceries.shopping.first { $0.id == id }
            var restored = before
            restored.serverID = current?.serverID ?? before.serverID
            restored.revision = current?.revision ?? before.revision
            store.groceries.shopping.removeAll { $0.id == id }
            store.groceries.shopping.insert(restored, at: min(index, store.groceries.shopping.count))
        }
    }
}

extension ActionRegistry {
    func checkPantry(_ ids: [String], stillHave: Bool) throws -> Applied {
        let items = ids.compactMap { id in store.groceries.pantry.first { $0.id == id } }
        guard !items.isEmpty, items.count == ids.count, Set(ids).count == ids.count else {
            throw Failure(message: "Those items are no longer in your pantry.")
        }
        let writes: [LiveWrite] = try items.map { item in
            if stillHave {
                var after = item; after.toCheck = false
                return LiveWrite(target: "pantry:" + item.id,
                    content: .record(resource: "grocery-lots", payload: .object([
                        "checked_on": .string(store.todayKey), "evidence": .string("The user still has it")])),
                    serverID: item.serverID ?? (item.id.hasPrefix("local:") ? nil : item.id), revision: item.revision,
                    previousRequestID: item.requestID,
                    previous: .record(resource: "grocery-lots", payload: .object([
                        "checked_on": item.toCheck ? .null : .string(store.todayKey), "evidence": .string("Undo pantry check")])),
                    pantryBefore: item, pantryAfter: after)
            }
            guard let remaining = item.remaining, remaining > 0, let unit = item.unit else {
                throw Failure(message: "Enter the amount left for \(item.name) in the pantry editor first.")
            }
            var write = pantryCount(item, quantity: 0, before: item)
            if case .record(let resource, let payload) = write.content {
                var p = payload.object; p["action"] = .string("consume"); p["quantity"] = .number(remaining); p["unit"] = .string(unit)
                write.content = .record(resource: resource, payload: .object(p))
            }
            return write
        }
        let before = store.groceries.pantry
        let chosen = Set(ids)
        if stillHave {
            for i in store.groceries.pantry.indices where chosen.contains(store.groceries.pantry[i].id) {
                store.groceries.pantry[i].toCheck = false
            }
        } else {
            store.groceries.pantry.removeAll { chosen.contains($0.id) }
        }
        let after = store.groceries.pantry
        let what = items.count == 1 ? items[0].name : "\(items.count) items"
        return Applied(summary: stillHave ? "Kept \(what)" : "\(what) used up", writes: store.usesLiveData ? writes : [],
                       canUndo: { [store] in store.groceries.pantry.count == after.count && zip(store.groceries.pantry, after).allSatisfy { $0.sameContent(as: $1) } }) { [store] in
            store.groceries.pantry = before
        }
    }
}

extension LiveWrite {
    var groceryID: String { String(target.dropFirst("shopping:".count)) }
}

extension GroceryModel {
    mutating func stamp(_ w: LiveWrite, serverID: String?, revision: Int?) {
        for i in shopping.indices where shopping[i].id == w.groceryID || shopping[i].requestID == w.requestID
            || (serverID != nil && shopping[i].serverID == serverID) {
            shopping[i].serverID = serverID; shopping[i].revision = revision; shopping[i].requestID = w.requestID
        }
    }
    mutating func remove(_ w: LiveWrite, serverID: String?) {
        shopping.removeAll { $0.id == w.groceryID || $0.requestID == w.requestID || (serverID != nil && $0.serverID == serverID) }
    }
    mutating func restore(_ w: LiveWrite) {
        guard case .record(_, let p) = w.content else { return }
        let old = shopping.first { $0.id == w.groceryID || (w.serverID != nil && $0.serverID == w.serverID) }
        remove(w, serverID: w.serverID)
        shopping.append(.init(id: w.groceryID, revision: w.revision,
            item: .init(name: p["name"].string, quantity: p["quantity"].number, unit: LiveCatalog.text(p["unit"]), foodID: LiveCatalog.text(p["food_id"])),
            status: p["list_status"].string, addedAt: old?.addedAt,
            boughtDay: p["list_status"].string == "bought" ? (old?.boughtDay ?? w.createdAt.map { JSONValue.personDay($0) }) : nil,
            serverID: w.serverID, requestID: w.requestID, position: p["position"].number.flatMap(Int.init(exactly:))))
    }
}
