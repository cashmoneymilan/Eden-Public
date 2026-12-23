import Foundation

extension LiveMapper {
    nonisolated static func peptidePlan(_ row: JSONValue) -> PeptidePlan? {
        guard let product = LiveCatalog.text(row["product_id"]) ?? LiveCatalog.text(row["title"]) else { return nil }
        let parts = row["detail"].string.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let parsedDose = parts.first?.split(separator: " ").first.flatMap { Double($0) }
        let dose = parsedDose ?? 0
        let timing = parts.count > 1 ? parts[1] : (parsedDose == nil ? (parts.first ?? "") : "")
        let days = row["schedule"]["type"].string == "daily" ? Array(1...7) : row["schedule"]["days"].array.compactMap { value -> Int? in
            guard let n = value.number, (1...7).contains(n), n.rounded() == n else { return nil }
            return Int(n)
        }
        return PeptidePlan(id: product, product: product, doseMg: dose.isFinite && dose > 0 ? dose : 0,
                           weekdays: Array(Set(days)).sorted(), timing: timing,
                           serverID: LiveCatalog.text(row["id"]), revision: peptideRevision(row),
                           unit: parsedDose == nil ? "mg" : (parts.first?.split(separator: " ").dropFirst().first.map(String.init) ?? "mg"),
                           dosesLeft: row["schedule"]["doses_left"].number.flatMap { $0.isFinite && $0 >= 0 && $0 < Double(Int.max) && $0.rounded() == $0 ? Int($0) : nil },
                           doseIDsAtRefill: row["schedule"]["dose_ids_at_refill"] == .null ? nil : row["schedule"]["dose_ids_at_refill"].array.compactMap { $0.string.isEmpty ? nil : $0.string },
                           notes: LiveCatalog.text(row["schedule"]["notes"]))
    }

    nonisolated static func peptideVial(_ row: JSONValue) -> PeptideVial? {
        guard row["state"].string != "void", let id = LiveCatalog.text(row["id"]),
              let product = LiveCatalog.text(row["product"]), date(row["mixed_on"].string) != nil,
              let strength = row["strength_mg"].number, strength.isFinite, strength > 0,
              let water = row["water_ml"].number, water.isFinite, water > 0 else { return nil }
        let before = row["doses_before_tracking"].number ?? 0
        return PeptideVial(id: id, serverID: id, revision: peptideRevision(row), requestID: LiveCatalog.text(row["request_id"]),
                           product: product, strengthMg: strength, waterML: water, mixedOn: row["mixed_on"].string,
                           finishedOn: LiveCatalog.text(row["finished_on"]), dosesBeforeTracking: before.isFinite ? max(0, before) : 0)
    }

    nonisolated static func peptideDose(_ row: JSONValue, vials: [PeptideVial], doseCalculator: Bool = true) -> PeptideDose? {
        peptideDose(row, vial: vials.first {
            let id = LiveCatalog.text(row["vial_id"])
            return $0.id == id || ($0.serverID != nil && $0.serverID == id)
        }, doseCalculator: doseCalculator)
    }

    private nonisolated static func peptideDose(_ row: JSONValue, vial: PeptideVial?, doseCalculator: Bool) -> PeptideDose? {
        guard row["state"].string != "void", row["consumed"].bool, let product = LiveCatalog.text(row["product"]),
              let time = date(row["date"].string + " " + row["time"].string) ?? date(row["date"].string + " 12:00"),
              let amount = row["amount"].number, amount.isFinite, amount > 0 else { return nil }
        let vialID = LiveCatalog.text(row["vial_id"])
        let reportedUnit = LiveCatalog.text(row["unit"]) ?? "mg"
        let mg: Double
        if !doseCalculator {
            guard PeptideUnits.all.contains(reportedUnit) else { return nil }
            mg = amount
        } else {
            switch reportedUnit {
            case "mg": mg = amount
            case "mcg": mg = amount / 1000
            case "mL":
                guard let vial, PeptideMath.concentration(vial) > 0 else { return nil }
                mg = amount * PeptideMath.concentration(vial)
            default: return nil
            }
        }
        guard mg.isFinite else { return nil }
        let draw = row["draw_ml"].number.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        return PeptideDose(id: id("peptide", row["id"].string), serverID: LiveCatalog.text(row["id"]),
                           revision: peptideRevision(row), requestID: LiveCatalog.text(row["request_id"]),
                           product: product, amountMg: mg, site: LiveCatalog.text(row["site"]), vialID: vialID,
                           drawML: draw, day: row["date"].string, time: time, unit: doseCalculator ? "mg" : reportedUnit, notes: LiveCatalog.text(row["notes"]))
    }

    nonisolated static func applyPeptides(_ records: JSONValue, to model: inout Care, doseCalculator: Bool = true) {
        if case .array(let rows) = records["peptide-vials"] {
            let requests = Set(rows.compactMap { LiveCatalog.text($0["request_id"]) })
            model.vials = rows.compactMap(peptideVial) + model.vials.filter {
                $0.serverID == nil && $0.requestID != nil && !requests.contains($0.requestID!)
            }
        }
        if case .array(let rows) = records["peptides"] {
            let old = model.peptideDoses
            let localIndex = RecordIndex(old, serverID: \.serverID, requestID: \.requestID)
            let vialIndex = RecordIndex(model.vials, serverID: \.serverID, requestID: \.id)
            let requests = Set(rows.compactMap { LiveCatalog.text($0["request_id"]) })
            model.peptideDoses = rows.compactMap { row in
                let id = LiveCatalog.text(row["vial_id"])
                return peptideDose(row, vial: vialIndex.first(serverID: id, requestID: id), doseCalculator: doseCalculator)
            }.map { row in
                var row = row
                if let local = localIndex.first(serverID: row.serverID, requestID: row.requestID) { row.id = local.id }
                return row
            } + old.filter { $0.serverID == nil && $0.requestID != nil && !requests.contains($0.requestID!) }
        }
    }

    private nonisolated static func peptideRevision(_ row: JSONValue) -> Int? {
        row["revision"].number.flatMap { $0.isFinite && $0 >= 0 && $0 < Double(Int.max) ? Int($0) : nil }
    }
}

extension PeptidePlan {
    private var schedulePayload: [String: JSONValue] {
        var result: [String: JSONValue] = ["type": .string("weekdays"), "days": .array(weekdays.map { .number(Double($0)) })]
        if let dosesLeft { result["doses_left"] = .number(Double(dosesLeft)) }
        if let doseIDsAtRefill { result["dose_ids_at_refill"] = .array(doseIDsAtRefill.map(JSONValue.string)) }
        if let notes, !notes.isEmpty { result["notes"] = .string(notes) }
        return result
    }
    var payload: JSONValue { .object([
        "title": .string(product), "kind": .string("peptide"), "product_id": .string(product),
        "schedule": .object(schedulePayload),
        "detail": .string("\(FoodDef.fmt(doseMg)) \(unit) · \(timing)"), "confirmed_by_user": .bool(true), "evidence": .string("Set up in Life")
    ]) }
}
extension PeptideVial {
    var payload: JSONValue { .object([
        "product": .string(product), "strength_mg": .number(strengthMg), "water_ml": .number(waterML),
        "mixed_on": .string(mixedOn), "finished_on": finishedOn.map(JSONValue.string) ?? .null,
        "doses_before_tracking": .number(dosesBeforeTracking), "evidence": .string("Mixed in Life")
    ]) }
}
extension PeptideDose {
    var payload: JSONValue {
        var row: [String: JSONValue] = [
        "date": .string(day), "time": .string(PeptideSchedule.format(time, "HH:mm")), "product": .string(product),
        "amount": .number(amountMg), "unit": .string(unit), "route": .string("subcutaneous"),
        "site": site.map(JSONValue.string) ?? .null, "vial_id": vialID.map(JSONValue.string) ?? .null,
        "consumed": .bool(true), "evidence": .string("Logged in Life")
        ]
        if let drawML { row["draw_ml"] = .number(drawML) }
        if let notes, !notes.isEmpty { row["notes"] = .string(notes) }
        return .object(row)
    }
}

/// Keep record receipts, refresh overlays and Undo on the same local identities.
extension CareModel {
    func stampPeptide(_ w: LiveWrite, serverID: String?, revision: Int?) {
        if w.resource == "peptides" {
            for i in peptideDoses.indices where peptideDoses[i].id.uuidString == w.peptideLocalID || peptideDoses[i].requestID == w.requestID || (serverID != nil && peptideDoses[i].serverID == serverID) {
                peptideDoses[i].serverID = serverID; peptideDoses[i].revision = revision; peptideDoses[i].requestID = w.requestID
            }
        } else if w.resource == "peptide-vials" {
            for i in vials.indices where vials[i].id == w.peptideLocalID || vials[i].requestID == w.requestID || (serverID != nil && vials[i].serverID == serverID) {
                let oldID = vials[i].id
                vials[i].serverID = serverID; vials[i].revision = revision; vials[i].requestID = w.requestID
                if let serverID {
                    vials[i].id = serverID
                    for j in peptideDoses.indices where peptideDoses[j].vialID == oldID { peptideDoses[j].vialID = serverID }
                }
            }
        } else if case .record(_, let p) = w.content, let i = peptides.firstIndex(where: { $0.product == p["product_id"].string }) {
            peptides[i].serverID = serverID ?? "pending:" + w.requestID; peptides[i].revision = revision
        }
    }
    func removePeptide(_ w: LiveWrite, serverID: String?) {
        switch w.resource {
        case "peptides": peptideDoses.removeAll { $0.id.uuidString == w.peptideLocalID || $0.requestID == w.requestID || (serverID != nil && $0.serverID == serverID) }
        case "peptide-vials": vials.removeAll { $0.id == w.peptideLocalID || $0.requestID == w.requestID || (serverID != nil && $0.serverID == serverID) }
        default:
            if case .record(_, let p) = w.content { peptides.removeAll { $0.product == p["product_id"].string } }
        }
    }
    func restorePeptide(_ w: LiveWrite, doseCalculator: Bool = true) {
        guard case .record(_, let p) = w.content else { return }
        removePeptide(w, serverID: w.serverID)
        var row = p.object
        row["id"] = .string(w.serverID ?? w.peptideLocalID)
        row["request_id"] = .string(w.requestID)
        row["revision"] = w.revision.map { .number(Double($0)) } ?? .null
        if w.resource == "peptides", var dose = LiveMapper.peptideDose(.object(row), vials: vials, doseCalculator: doseCalculator) {
            dose.id = UUID(uuidString: w.peptideLocalID) ?? dose.id; dose.serverID = w.serverID
            peptideDoses.append(dose)
        } else if w.resource == "peptide-vials", var vial = LiveMapper.peptideVial(.object(row)) {
            vial.serverID = w.serverID; vials.append(vial)
        } else if w.resource == "plan-items", var plan = LiveMapper.peptidePlan(.object(row)) {
            plan.serverID = w.serverID ?? "pending:" + w.requestID; peptides.append(plan)
        }
    }
}
extension LiveWrite {
    var peptideLocalID: String { target.firstIndex(of: ":").map { String(target[target.index(after: $0)...]) } ?? target }
    var isPeptide: Bool {
        guard case .record(let resource, let p) = content else { return false }
        return resource == "peptides" || resource == "peptide-vials" || (resource == "plan-items" && p["kind"].string == "peptide")
    }
}
