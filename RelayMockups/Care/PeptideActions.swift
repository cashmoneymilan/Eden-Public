import Foundation

extension ActionRegistry {
    func resolvedPeptidePlan(_ change: PeptidePlanChange) throws -> PeptidePlan {
        let name = change.product.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure(message: "Enter the peptide name.") }
        let old = store.care.peptides.first { $0.product.caseInsensitiveCompare(name) == .orderedSame }
        guard change.action == .add ? old == nil : old != nil else {
            throw Failure(message: change.action == .add ? "That peptide is already in your plan." : "That peptide is no longer in your plan.")
        }
        var plan = old ?? PeptidePlan(id: name, product: name, doseMg: 0, weekdays: [], timing: "")
        if change.action == .remove { return plan }
        if let dose = change.doseMg { plan.doseMg = dose }
        if let unit = change.unit { plan.unit = unit }
        guard PeptideUnits.all.contains(plan.unit), !store.settings.doseCalculator || plan.unit == "mg" else {
            throw Failure(message: "Choose a supported unit. The calculator uses mg.")
        }
        if let left = change.dosesLeft {
            guard left >= 0 else { throw Failure(message: "Enter a whole number of doses left, zero or more.") }
            plan.dosesLeft = left
            plan.doseIDsAtRefill = store.care.peptideDoses.filter { $0.product.caseInsensitiveCompare(name) == .orderedSame }.map(\.inventoryID)
        }
        if let notes = change.notes { plan.notes = notes }

        if let days = change.weekdays { plan.weekdays = Array(Set(days)).sorted() }
        if let timing = change.timing { plan.timing = timing.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard plan.doseMg.isFinite, plan.doseMg > 0, !plan.weekdays.isEmpty,
              plan.weekdays.allSatisfy({ (1...7).contains($0) }), !plan.timing.isEmpty else {
            throw Failure(message: "Enter your amount and unit, at least one day, and a time of day.")
        }
        return plan
    }

    func peptidePlan(_ change: PeptidePlanChange) throws -> Applied {
        var plan = try resolvedPeptidePlan(change)
        let before = store.care.peptides.first { $0.id == plan.id }
        let prior = store.liveWrites.last { $0.target == "peptide-plan:" + plan.id && !$0.reverted }
        let pending = before?.serverID.flatMap { $0.hasPrefix("pending:") ? String($0.dropFirst(8)) : nil }
        let write = LiveWrite(target: "peptide-plan:" + plan.id, content: .record(resource: "plan-items", payload: plan.payload),
                              serverID: pending == nil ? before?.serverID : nil, revision: before?.revision,
                              previousRequestID: pending ?? prior?.requestID,
                              previous: before.map { .record(resource: "plan-items", payload: $0.payload) }, removal: change.action == .remove)
        if store.usesLiveData, before == nil { plan.serverID = "pending:" + write.requestID }
        store.care.peptides.removeAll { $0.id == plan.id }
        if change.action != .remove { store.care.peptides.append(plan) }
        let expected = change.action == .remove ? nil : plan.payload
        return Applied(summary: change.action == .remove ? "\(plan.product) removed" : "\(plan.product) plan saved",
                       writes: store.usesLiveData ? [write] : [], canUndo: { [store] in
            let current = store.care.peptides.first { $0.id == plan.id }
            if let receipt = store.liveWrites.first(where: { $0.requestID == write.requestID }), !write.removal,
               let savedID = receipt.serverID, (current?.serverID != savedID || current?.revision != receipt.revision) { return false }
            return current?.payload == expected
        }) { [store] in
            let current = store.care.peptides.first { $0.id == plan.id }
            store.care.peptides.removeAll { $0.id == plan.id }
            if var before {
                before.serverID = current?.serverID ?? before.serverID; before.revision = current?.revision ?? before.revision
                store.care.peptides.append(before)
            }
        }
    }

    func logPeptide(product: String, amountMg: Double?, site: String?, unit: String? = nil, notes: String? = nil) throws -> Applied {
        guard let plan = store.care.peptides.first(where: { $0.product.caseInsensitiveCompare(product.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame }) else {
            throw Failure(message: "Add this peptide to your plan first.")
        }
        let unit = unit ?? plan.unit
        guard PeptideUnits.all.contains(unit), !store.settings.doseCalculator || unit == "mg" else {
            throw Failure(message: "Choose a supported unit. The calculator uses mg.")
        }
        guard amountMg != nil || unit == plan.unit else { throw Failure(message: "Enter an amount for the selected unit.") }
        let amount = amountMg ?? plan.doseMg
        let site = site ?? PeptideSites.next(after: store.care.peptideDoses)
        guard amount.isFinite, amount > 0, PeptideSites.all.contains(site) else {
            throw Failure(message: "Enter the amount and choose an injection site.")
        }
        let vial = store.settings.doseCalculator ? store.care.activeVial(plan.product) : nil
        let now = store.clock.now
        var dose = PeptideDose(product: plan.product, amountMg: amount, site: site, vialID: vial?.id,
                               drawML: vial.flatMap { PeptideMath.drawML(amount, $0) }, day: PeptideSchedule.day(now), time: now, unit: unit, notes: notes)
        let write = LiveWrite(target: "peptide:" + dose.id.uuidString, content: .record(resource: "peptides", payload: dose.payload))
        if store.usesLiveData { dose.requestID = write.requestID }
        store.care.peptideDoses.append(dose)
        return Applied(summary: "\(plan.product) logged · \(site)", writes: store.usesLiveData ? [write] : [],
                       canUndo: { [store] in
            guard let current = store.care.peptideDoses.first(where: { $0.id == dose.id && $0.amountMg == dose.amountMg && $0.site == dose.site }) else { return false }
            if let receipt = store.liveWrites.first(where: { $0.requestID == write.requestID }), let savedID = receipt.serverID {
                return current.serverID == savedID && current.revision == receipt.revision
            }
            return true
        }) { [store] in
            store.care.peptideDoses.removeAll { $0.id == dose.id }
        }
    }

    func removePeptideDose(_ id: UUID) throws -> Applied {
        guard let before = store.care.peptideDoses.first(where: { $0.id == id }) else { throw Failure(message: "That injection is already gone.") }
        let write = LiveWrite(target: "peptide:" + id.uuidString, content: .record(resource: "peptides", payload: before.payload),
                              serverID: before.serverID, revision: before.revision, previousRequestID: before.requestID,
                              previous: .record(resource: "peptides", payload: before.payload), removal: true)
        store.care.peptideDoses.removeAll { $0.id == id }
        return Applied(summary: "\(before.product) injection removed", writes: store.usesLiveData ? [write] : [],
                       canUndo: { [store] in !store.care.peptideDoses.contains { $0.id == id } }) { [store] in
            store.care.peptideDoses.append(before)
        }
    }

    func mixVial(product: String, strengthMg: Double, waterML: Double, dosesBefore: Double) throws -> Applied {
        guard store.settings.doseCalculator else { throw Failure(message: "Vial mixing is unavailable. Set doses left by hand in the plan.") }
        guard let plan = store.care.peptides.first(where: { $0.product.caseInsensitiveCompare(product.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame }) else {
            throw Failure(message: "Add this peptide to your plan first.")
        }
        guard strengthMg.isFinite, strengthMg > 0, waterML.isFinite, waterML > 0,
              dosesBefore.isFinite, dosesBefore >= 0, (strengthMg / waterML).isFinite,
              (strengthMg / waterML) > 0 else { throw Failure(message: "Enter a positive vial strength and water amount, and doses already used of zero or more.") }
        let day = PeptideSchedule.day(store.clock.now)
        let before = store.care.activeVial(plan.product)
        var writes: [LiveWrite] = []
        if let before, let index = store.care.vials.firstIndex(where: { $0.id == before.id }) {
            var finished = before; finished.finishedOn = day
            let correction = LiveWrite(target: "peptide-vial:" + before.id, content: .record(resource: "peptide-vials", payload: finished.payload),
                                      serverID: before.serverID, revision: before.revision, previousRequestID: before.requestID,
                                      previous: .record(resource: "peptide-vials", payload: before.payload))
            writes.append(correction)
            store.care.vials[index] = finished
        }
        var vial = PeptideVial(id: UUID().uuidString, product: plan.product, strengthMg: strengthMg, waterML: waterML,
                               mixedOn: day, dosesBeforeTracking: dosesBefore)
        let write = LiveWrite(target: "peptide-vial:" + vial.id, content: .record(resource: "peptide-vials", payload: vial.payload))
        if store.usesLiveData { vial.requestID = write.requestID }
        writes.append(write); store.care.vials.append(vial)
        let finishedRequestID = before == nil ? nil : writes.first?.requestID
        return Applied(summary: "Mixed a new \(plan.product) vial", writes: store.usesLiveData ? writes : [], canUndo: { [store] in
            let receipt = store.liveWrites.first { $0.requestID == write.requestID }
            let savedID = receipt?.serverID
            guard let current = store.care.vials.first(where: { $0.id == vial.id || (savedID != nil && $0.serverID == savedID) || (vial.requestID != nil && $0.requestID == vial.requestID) }),
                  current.payload == vial.payload else { return false }
            // A later correction changes the server revision even if its Undo restored these amounts.
            if let savedRevision = receipt?.revision, current.revision != savedRevision { return false }
            if var expected = before {
                expected.finishedOn = day
                guard store.care.vials.contains(where: {
                    ($0.id == expected.id || (finishedRequestID != nil && $0.requestID == finishedRequestID)) && $0.payload == expected.payload
                }) else { return false }
            }
            return !store.care.peptideDoses.contains { $0.vialID == current.id || $0.vialID == vial.id }
        }) { [store] in
            let savedID = store.liveWrites.first { $0.requestID == write.requestID }?.serverID
            store.care.vials.removeAll { $0.id == vial.id || (savedID != nil && $0.serverID == savedID) || (vial.requestID != nil && $0.requestID == vial.requestID) }
            if var before {
                let current = store.care.vials.first { $0.id == before.id || (finishedRequestID != nil && $0.requestID == finishedRequestID) || (before.requestID != nil && $0.requestID == before.requestID) }
                before.id = current?.id ?? before.id; before.serverID = current?.serverID ?? before.serverID
                before.revision = current?.revision ?? before.revision
                store.care.vials.removeAll { $0.id == before.id }
                store.care.vials.append(before)
            }
        }
    }
}
