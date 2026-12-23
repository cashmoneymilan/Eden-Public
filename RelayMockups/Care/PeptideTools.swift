import Foundation

extension ToolRunner {
    func peptideState() -> [[String: Any]] {
        store.care.peptides.map { plan in
            let care = store.care
            var row: [String: Any] = ["product": plan.product, store.settings.doseCalculator ? "dose_mg" : "amount": plan.doseMg, "unit": plan.unit, "days": plan.weekdays,
                                      "timing": plan.timing, "due_today": PeptideSchedule.isDue(plan, doses: care.peptideDoses, today: store.todayKey),
                                      "suggested_site": PeptideSites.next(after: care.peptideDoses)]
            row["next_due"] = PeptideSchedule.nextDue(plan, doses: care.peptideDoses, today: store.todayKey)
            if let last = care.peptideDoses.filter({ $0.product == plan.product }).max(by: { $0.time < $1.time }) {
                var dose: [String: Any] = ["date": last.day, "time": PeptideSchedule.format(last.time, "HH:mm"), store.settings.doseCalculator ? "amount_mg" : "amount": last.amountMg, "unit": last.unit]
                dose["site"] = last.site
                row["last_dose"] = dose
            }
            if !store.settings.doseCalculator {
                row["doses_left"] = plan.remainingDoses(in: care.peptideDoses)
                row["notes"] = plan.notes
            } else if let vial = care.activeVial(plan.product) {
                var value: [String: Any] = ["strength_mg": vial.strengthMg, "water_ml": vial.waterML, "mixed_on": vial.mixedOn,
                                            "doses_left": PeptideMath.dosesLeft(vial, doses: care.peptideDoses, doseMg: plan.doseMg)]
                if let draw = PeptideMath.drawML(plan.doseMg, vial) {
                    value["draw_ml_per_dose"] = draw; value["syringe_units_per_dose"] = PeptideMath.syringeUnits(draw)
                }
                row["vial"] = value
            }
            return row
        }
    }

    func proposePeptideDose(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        let name = (args["product"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let plan = store.care.peptides.first(where: { $0.product.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw EngineSpecError.invalid("Unknown peptide. Plan products: " + store.care.peptides.map(\.product).joined(separator: ", "))
        }
        guard let statement = args["user_statement"] as? String, !statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EngineSpecError.missing("user_statement")
        }
        let unit = args["unit"] as? String ?? plan.unit
        guard PeptideUnits.all.contains(unit), !store.settings.doseCalculator || unit == "mg" else {
            throw EngineSpecError.invalid("Choose a supported unit. The calculator uses mg.")
        }
        guard args["amount_mg"] == nil || unit == "mg" else { throw EngineSpecError.invalid("Use amount and unit for non-mg doses.") }
        let rawAmount = args["amount"] ?? args["amount_mg"]
        let amount = rawAmount == nil ? plan.doseMg : (rawAmount as? Double ?? .nan)
        guard rawAmount != nil || unit == plan.unit else { throw EngineSpecError.invalid("State an amount for the selected unit.") }
        guard amount.isFinite, amount > 0 else { throw EngineSpecError.invalid("Enter the amount the person reported.") }
        let rawSite = args["site"] as? String
        let site = rawSite.flatMap { raw in PeptideSites.all.first { $0.caseInsensitiveCompare(raw) == .orderedSame } }
            ?? (rawSite == nil ? PeptideSites.next(after: store.care.peptideDoses) : "")
        guard !site.isEmpty else { throw EngineSpecError.invalid("Choose a site: " + PeptideSites.all.joined(separator: ", ")) }
        var lines: [Proposal.LogLine] = [.init(name: plan.product, amount: "\(FoodDef.fmt(amount)) \(unit)"), .init(name: "Site", amount: site)]
        if store.settings.doseCalculator, let vial = store.care.activeVial(plan.product), let draw = PeptideMath.drawML(amount, vial) {
            lines.append(.init(name: "Draw", amount: String(format: "%.2f mL (%.0f units)", draw, PeptideMath.syringeUnits(draw))))
        }
        let proposal = Proposal(kind: .log, title: "Log \(plan.product)", lines: lines, note: statement,
                                payload: .logPeptide(product: plan.product, amountMg: amount, site: site, unit: args["unit"] as? String, notes: args["notes"] as? String))
        return proposed(proposal, [:], label)
    }

    func proposePeptidePlan(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        guard let raw = args["action"] as? String, let action = PeptidePlanChange.Action(rawValue: raw) else { throw EngineSpecError.missing("action") }
        let change = PeptidePlanChange(action: action, product: args["product"] as? String ?? "",
                                      doseMg: (args["amount"] ?? args["dose_mg"]) as? Double, weekdays: args["weekdays"] as? [Int], timing: args["timing"] as? String,
                                      unit: args["unit"] as? String, notes: args["notes"] as? String)
        if (args["dose_mg"] != nil || args["amount"] != nil) && change.doseMg == nil || args["weekdays"] != nil && change.weekdays == nil {
            throw EngineSpecError.invalid("Use a dose in mg and ISO weekdays 1 through 7.")
        }
        let plan = try ActionRegistry(store: store).resolvedPeptidePlan(change)
        guard args["dose_mg"] == nil || plan.unit == "mg" else { throw EngineSpecError.invalid("Use amount and unit for non-mg doses.") }
        let old = store.care.peptides.first { $0.id == plan.id }
        let detail = "\(FoodDef.fmt(plan.doseMg)) \(plan.unit) · \(plan.weekdays.map(String.init).joined(separator: ", ")) · \(plan.timing)"
        let proposal = Proposal(kind: .plan, title: action == .remove ? "Remove \(plan.product)" : "Set up \(plan.product)",
                                rows: [.init(label: plan.product, old: old.map { "\(FoodDef.fmt($0.doseMg)) \($0.unit) · \($0.timing)" } ?? "–",
                                             new: action == .remove ? "Removed" : detail)], payload: .peptidePlan(change))
        return proposed(proposal, [:], label)
    }
}

/// Deliberately narrow: consume the entire short statement, so negation, questions and mixed logs never become injections.
enum PeptideMatcher {
    struct Match { var product: String; var amountMg: Double?; var site: String? }
    static func match(_ text: String, plans: [PeptidePlan]) -> Match? {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.contains("?"), !plans.isEmpty else { return nil }
        let words = lower.split { !$0.isLetter && !$0.isNumber && $0 != "." }.map(String.init)
        guard words.count <= 12, words.first == "took" || words.first == "injected" || Array(words.prefix(2)) == ["did", "my"] else { return nil }
        let matches = plans.filter { plan in
            let name = plan.product.lowercased()
            return lower.contains(name) || words.contains { $0.count >= 4 && name.hasPrefix($0) }
        }
        guard matches.count == 1, let plan = matches.first else { return nil }
        var rest = words
        let productWords = plan.product.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        rest.removeAll { productWords.contains($0) || ($0.count >= 4 && plan.product.lowercased().hasPrefix($0)) }
        let sites = PeptideSites.all.filter { lower.contains($0.lowercased()) }
        guard sites.count <= 1 else { return nil }
        let siteWords = Set((sites.first ?? "").lowercased().split(separator: " ").map(String.init))
        rest.removeAll { siteWords.contains($0) || ["took", "injected", "did", "my", "in", "the"].contains($0) }
        var amount: Double?
        if !rest.isEmpty {
            guard rest.count == 2, rest[1] == plan.unit.lowercased(), let n = Double(rest[0]), n.isFinite, n > 0 else { return nil }
            amount = n
        }
        return Match(product: plan.product, amountMg: amount, site: sites.first)
    }
}
