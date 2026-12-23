import Foundation

extension ActionRegistry {
    func livePlan(_ change: PlanChange) throws -> [LiveWrite] {
        let care = store.care
        if change.action == .add {
            guard let title = change.newText else { throw Failure(message: "No wording for the new item.") }
            return [LiveWrite(target: "plan:" + UUID().uuidString, content: .record(resource: "plan-items", payload: planPayload(title)))]
        }
        guard let i = change.index, care.commandments.indices.contains(i), care.commandments[i] == change.oldText else {
            throw Failure(message: "That plan item changed since this card was made.")
        }
        guard care.planItemIDs.indices.contains(i), let id = care.planItemIDs[i] else {
            throw Failure(message: "That plan item lives in your Life workbook. This app can't change it yet.")
        }
        let previous = store.liveWrites.last { $0.serverID == id || "pending:" + $0.requestID == id }
        let row = store.liveExtras.care?["planItems"].array.first { $0["id"].string == id }
        let oldPayload = previous.flatMap { write -> JSONValue? in
            if case .record(_, let p) = write.content { return p }; return nil
        } ?? planPayload(care.commandments[i], row: row)
        var payload = oldPayload.object
        if change.action == .edit {
            guard let title = change.newText else { throw Failure(message: "No wording for the new item.") }
            payload["title"] = .string(title)
        }
        return [LiveWrite(target: "plan:" + id, content: .record(resource: "plan-items", payload: .object(payload)),
            serverID: id.hasPrefix("pending:") ? nil : id, revision: row?["revision"].number.map(Int.init) ?? previous?.revision,
            previousRequestID: id.hasPrefix("pending:") ? String(id.dropFirst(8)) : previous?.requestID,
            previous: .record(resource: "plan-items", payload: oldPayload), removal: change.action == .remove)]
    }

    func liveSupplement(_ change: SupplementChange) throws -> [LiveWrite] {
        if change.action == .add {
            var writes: [LiveWrite] = []
            let known = store.live?.cache.context["supplements"].array.first(where: {
                $0.array.count > 1 && $0.array[1].string.caseInsensitiveCompare(change.name) == .orderedSame
            })?.array.first?.string ?? ""
            var product = known
            if product.isEmpty {
                // The original owner's inventory is his workbook; everyone else registers products in the app.
                guard store.live?.me?.legacyOwner == false, let slug = SupplementProduct.slug(change.name) else {
                    throw Failure(message: "That supplement isn't in your inventory yet, so I can't add it here.")
                }
                product = slug
                writes.append(LiveWrite(target: "supplement-product:" + slug, content: .record(
                    resource: "supplement-products", payload: SupplementProduct.payload(id: slug, name: change.name, dose: change.dose))))
            }
            var payload = planPayload(change.name).object
            payload["kind"] = .string("supplement"); payload["product_id"] = .string(product)
            payload["schedule"] = LiveCommands.schedule(dose: change.dose, timing: change.timing)
            writes.append(LiveWrite(target: "supplement:" + product, content: .record(resource: "plan-items", payload: .object(payload))))
            return writes
        }
        guard let supplement = store.care.supplements.first(where: { $0.id == change.supplementID }) else {
            throw Failure(message: "\(change.name) is no longer in your plan.")
        }
        let row = store.liveExtras.care?["planItems"].array.first {
            $0["kind"].string == "supplement" && $0["product_id"].string == supplement.id && $0["state"].string != "void"
        }
        let prior = store.liveWrites.last { $0.target == "supplement:" + supplement.id && !$0.reverted }
        guard supplement.serverID != nil || prior != nil || row != nil else {
            throw Failure(message: "That supplement has no saved Life plan item to change.")
        }
        var old = planPayload(supplement.name, row: row).object
        old["kind"] = .string("supplement"); old["product_id"] = .string(supplement.id)
        if row == nil { old["schedule"] = LiveCommands.schedule(dose: supplement.dose, timing: supplement.timing) }
        var payload = old
        payload["schedule"] = LiveCommands.schedule(dose: change.dose, timing: change.timing)
        return [LiveWrite(target: "supplement:" + supplement.id, content: .record(resource: "plan-items", payload: .object(payload)),
            serverID: supplement.serverID ?? LiveCatalog.text(row?["id"] ?? .null), revision: supplement.revision ?? row?["revision"].number.map(Int.init),
            previousRequestID: prior?.requestID ?? supplement.requestID,
            previous: .record(resource: "plan-items", payload: .object(old)), removal: change.action == .remove)]
    }

    func liveTick(index: Int, on: Bool) -> [LiveWrite] {
        guard store.care.planItemIDs.indices.contains(index), let planID = store.care.planItemIDs[index] else { return [] }
        let day = LiveCommands.format(store.clock.now, "yyyy-MM-dd")
        let payload: JSONValue = .object(["kind": .string("habit"), "plan_item_id": .string(planID),
                                          "status": .string("done"), "date": .string(day)])
        let target = "habit:\(planID):\(day)"
        if on { return [LiveWrite(target: target, content: .record(resource: "checkins", payload: payload))] }
        let previous = store.liveWrites.last { $0.target == target && !$0.reverted && !$0.removal }
        let row = store.liveExtras.care?["habitChecks"].array.first {
            $0["plan_item_id"].string == planID && $0["date"].string == day && $0["state"].string != "void"
        }
        guard row != nil || previous != nil else { return [] }
        return [LiveWrite(target: target, content: .record(resource: "checkins", payload: payload),
            serverID: LiveCatalog.text(row?["id"] ?? .null) ?? previous?.serverID,
            revision: row?["revision"].number.map(Int.init) ?? previous?.revision, previousRequestID: previous?.requestID,
            previous: .record(resource: "checkins", payload: payload), removal: true)]
    }

    private func planPayload(_ title: String, row: JSONValue? = nil) -> JSONValue {
        var payload: [String: JSONValue] = ["title": .string(title), "kind": .string("habit"),
            "source_status": .string("confirmed"), "confirmed_by_user": .bool(true), "evidence": .string("Confirmed by the user in \(Variant.current.appName)")]
        for key in ["kind", "schedule", "detail", "source_status", "source_ref", "product_id", "target", "starts_on", "ends_on"] {
            if let value = row?[key], value != .null { payload[key] = value }
        }
        return .object(payload)
    }
}

extension ActionRegistry {
    func liveFoodEdit(_ entry: FoodEntry, before: FoodEntry) -> LiveWrite {
        var write = LiveWrite.food(entry)
        write.previous = .food(before)
        return write
    }

    func liveDoseRemoval(_ dose: SupplementDose) -> LiveWrite {
        LiveWrite(target: "dose:\(dose.id)", content: .dose(dose), serverID: dose.serverID, revision: dose.revision,
                  previousRequestID: dose.requestID, previous: .dose(dose), removal: true)
    }

    func liveJournalRemoval(_ entry: JournalEntry) -> LiveWrite {
        LiveWrite(target: "journal:\(entry.id)", content: .journal(entry), serverID: entry.serverID, revision: entry.revision,
                  previousRequestID: entry.requestID, previous: .journal(entry), removal: true)
    }
}

/// A supplement someone registers in the app (server resource `supplement-products`), for people without a workbook.
nonisolated enum SupplementProduct {
    /// "Vitamin D3 (2000 IU)" → "vitamin-d3-2000-iu"
    static func slug(_ name: String) -> String? {
        let parts = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !($0.isLetter || $0.isNumber) || !$0.isASCII }
        let slug = parts.joined(separator: "-")
        return slug.isEmpty ? nil : String(slug.prefix(60))
    }

    /// "2 capsules" → "capsule"; anything unrecognised is a "serving".
    static func unit(_ dose: String) -> String {
        let words = dose.lowercased().split { !$0.isLetter }.map(String.init)
        let known = ["capsule", "tablet", "softgel", "gummy", "scoop", "drop", "spray", "ml", "g", "mg", "serving", "packet"]
        for word in words {
            let singular = word.hasSuffix("ies") ? String(word.dropLast(3)) + "y" : word.hasSuffix("s") ? String(word.dropLast()) : word
            if known.contains(singular) { return singular }
        }
        return "serving"
    }

    static func payload(id: String, name: String, dose: String) -> JSONValue {
        .object(["product_id": .string(id), "name": .string(name.trimmingCharacters(in: .whitespaces)),
                 "unit": .string(unit(dose))])
    }
}
