import Foundation
import CoreFoundation

/// A source result retained on the runner. The model can select an ID, never supply a source payload.
struct CoachFoodCandidate {
    let id: String
    let payload: JSONValue

    init?(id: String, row: JSONValue) {
        let basis = row["basis_quantity"].number ?? row["basis_g"].number
        let unit = row["basis_unit"].string.isEmpty ? "g" : row["basis_unit"].string
        guard !row["name"].string.isEmpty, let basis, basis.isFinite, basis > 0,
              ["g", "mL"].contains(unit), LiveCatalog.macros(row["nutrients"]) != nil,
              ["off", "usda", "cnf"].contains(row["provider"].string) else { return nil }
        self.id = id
        // Search responses include index metadata that the foods command does not accept.
        let fields = ["name", "brand", "barcode", "preparation", "nutrients", "evidence", "references", "provider", "licence"]
        var payload = row.object.filter { fields.contains($0.key) && $0.value != .null }
        payload["basis_quantity"] = .number(basis)
        payload["basis_unit"] = .string(unit)
        payload["verification_status"] = .string("source_documented")
        self.payload = .object(payload)
    }

    var summary: [String: Any] {
        let n = payload["nutrients"]
        return ["candidate_id": id, "name": payload["name"].string, "brand": payload["brand"].string,
                "basis_quantity": payload["basis_quantity"].number!, "basis_unit": payload["basis_unit"].string,
                "kcal": n["kcal"].number!, "protein_g": n["protein_g"].number!,
                "carbs_g": n["carbs_g"].number!, "fat_g": n["fat_g"].number!, "provider": payload["provider"].string]
    }
}

extension ToolRunner {
    /// Only the network read is async; other tools keep their synchronous callers (capture/voice/tests).
    func runAsync(name: String, arguments: String) async -> ToolOutcome {
        if Self.bareName(name) == "what_can_i_make" { return await kitchen() }
        guard Self.bareName(name) == "find_food" else { return run(name: name, arguments: arguments) }
        do {
            let args = (try JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any] ?? [:]
            guard let query = args["query"] as? String, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  query.count <= 150 else { throw EngineSpecError.invalid("find_food needs a query of 1–150 characters.") }
            let rows: [JSONValue]
            if store.usesLiveData {
                guard let live = store.live else { throw EngineSpecError.invalid("Food search is unavailable.") }
                rows = try await live.searchFoods(query)
             } else if store.personal {
                throw EngineSpecError.invalid("No verified product lookup is connected. Ask for the nutrition label or barcode entry.")
            } else { rows = DemoFoodSearch.candidates(query: query) }
            try Task.checkCancellation()
            var found: [[String: Any]] = []
            for row in rows {
                let id = "candidate-\(foodCandidates.count + 1)"
                guard let candidate = CoachFoodCandidate(id: id, row: row) else { continue }
                foodCandidates[id] = candidate
                found.append(candidate.summary)
                if found.count == 5 { break }
            }
            var pick: [String: Any] = [:]
            if !found.isEmpty, store.usesLiveData, let best = store.live?.lastFoodSearchBest,
               best["source"].string == "jev", !best["none"].bool,
               rows.first.flatMap({ CoachFoodCandidate(id: "", row: $0) }) != nil {
                pick = ["first_is_likely_match": true, "match_confidence": best["confidence"].number ?? 0,
                        "how_to_use": "match_confidence ≥ 0.6: propose the first candidate. Below 0.6: ask which one in one short question, offering the top 2–3 by name."]
            }
            return ToolOutcome(output: Self.json(["ok": true, "candidates": found, "pick": pick,
                "next": "Use the matching candidate ID and amount in its basis unit in propose_log or propose_replace_food. Never infer g/mL density. If nothing fits, propose a clearly labelled Estimate. Ask at most one size question, offering a common size such as a 355 mL can."]), ok: true, label: "Searched foods")
        } catch is CancellationError {
            return ToolOutcome(output: Self.json(["ok": false, "error": "Search cancelled."]), ok: false, label: "Search cancelled")
        } catch {
            return ToolOutcome(output: Self.json(["ok": false, "error": "Food search is unavailable. Offer a clearly labelled Estimate for approval; nothing has been logged."]), ok: false, label: "Food search unavailable")
        }
    }

    func proposeReplaceFood(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        try requirePantryChoice()
        guard let id = (args["entry_id"] as? String).flatMap(UUID.init(uuidString:)),
              let entry = store.food.entries.first(where: { $0.id == id }) else {
            throw EngineSpecError.invalid("No meal with that entry_id. Call get_food_diary first.")
        }
        let replacements = try explicitFoods(args["items"] ?? NSNull())
        var items = replacements
        var title = entry.displayTitle
        if let rawItemID = args["item_id"] {
            guard let itemID = (rawItemID as? String).flatMap(UUID.init(uuidString:)),
                  let index = entry.items.firstIndex(where: { $0.id == itemID }) else {
                throw EngineSpecError.invalid("That item_id is not in this meal. Call get_food_diary first.")
            }
            title = entry.items[index].shortName
            items = entry.items
            items.replaceSubrange(index...index, with: replacements)
        }
        func totals(_ macros: Macros) -> String { "\(Fmt.n(macros.kcal)) kcal · \(Fmt.n(macros.protein)) g P" }
        let proposal = Proposal(kind: .replaceFood, title: "Correct \(title)",
                                rows: [.init(label: "\(entry.meal.title) · \(dayLabel(entry.day))",
                                             old: totals(entry.macros), new: totals(items.macros))],
                                lines: replacements.map {
                                    .init(name: $0.name, amount: $0.amount, kcal: Self.r0($0.kcal),
                                          protein: Self.r0($0.protein), badge: $0.source.badge.1)
                                },
                                payload: .editFoodEntry(id: id, items: items, meal: entry.meal, title: entry.title,
                                                        expectedItems: entry.items))
        return proposed(proposal, ["entry_id": id.uuidString], label)
    }

    func explicitFoods(_ raw: Any) throws -> [FoodItem] {
        guard let items = raw as? [[String: Any]], !items.isEmpty, items.count <= 20 else {
            throw EngineSpecError.invalid("items must contain 1–20 foods.")
        }
        return try items.map { item in
            guard let name = item["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw EngineSpecError.missing("item name")
            }
            if item["source"] as? String == "search" {
                guard item["estimate"] == nil, let id = item["candidate_id"] as? String, let candidate = foodCandidates[id] else {
                    throw EngineSpecError.invalid("Unknown candidate_id. Call find_food again before proposing this food.")
                }
                let amount = try Self.foodNumber(item["amount_g_or_ml"], positive: true)
                let capture = try CapturedFood(requestID: "lifeproto-search-" + UUID().uuidString.lowercased(), payload: candidate.payload)
                return try capture.item(quantity: amount, source: .search)
            }
            guard item["source"] == nil, item["candidate_id"] == nil,
                  let estimate = item["estimate"] as? [String: Any],
                  let confidence = item["confidence"] as? String, ["low", "medium"].contains(confidence) else {
                throw EngineSpecError.invalid("Use a search candidate, or estimate macros with low/medium confidence.")
            }
            let kcal = try Self.foodNumber(estimate["kcal"]), protein = try Self.foodNumber(estimate["protein_g"])
            let carbs = try Self.foodNumber(estimate["carbs_g"]), fat = try Self.foodNumber(estimate["fat_g"])
            let amount: String
            if let value = item["amount"] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                amount = value
            } else { amount = "\(FoodDef.fmt(try Self.foodNumber(item["amount"], positive: true))) g" }
            var food = FoodItem(name: name, amount: amount, kcal: kcal, protein: protein, carbs: carbs, fat: fat, source: .estimate)
            food.estimateConfidence = confidence
            if let raw = item["source_url"] as? String, raw.count <= 300, let url = URL(string: raw),
               url.scheme == "https", let host = url.host() {
                food.sourceURL = raw
                food.amount += " · from \(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)"
            }
            return food
        }
    }

    private static func foodNumber(_ value: Any?, positive: Bool = false) throws -> Double {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
              n.doubleValue >= 0, n.doubleValue <= 1_000_000, !positive || n.doubleValue > 0 else {
            throw EngineSpecError.invalid("Food amounts must be positive and nutrition values nonnegative finite numbers (at most 1,000,000).")
        }
        return n.doubleValue
    }
}
