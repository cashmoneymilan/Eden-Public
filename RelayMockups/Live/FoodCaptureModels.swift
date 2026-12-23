import Foundation

nonisolated struct BarcodeResult: Sendable {
    let json: JSONValue
    init(_ json: JSONValue) throws {
        guard ["found", "not_found"].contains(json["status"].string) else {
            throw ServiceFailure(status: 502, message: "The barcode response could not be read. Try again.")
        }
        if json["status"].string == "found" {
            let code = json["barcode"].string
            guard !code.isEmpty, code.allSatisfy({ $0 >= "0" && $0 <= "9" }), !json["food"].object.isEmpty else {
                throw ServiceFailure(status: 502, message: "The product response is incomplete. Try again or photograph the label.")
            }
        }
        self.json = json
    }
    var found: Bool { json["status"].string == "found" }
    var code: String { json["barcode"].string }
    var food: JSONValue { json["food"] }
    var name: String { Self.tidy(json["product"]["name"].string) }

    /// Database names are often SHOUTED ("PROTEIN SHAKE"): title-case those. Mixed case stays as written.
    static func tidy(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 3, t == t.uppercased(), t.contains(where: \.isLetter) else { return t }
        return t.lowercased().capitalized
    }

    /// The same product with the name he chose, so the saved food (and every later scan) uses it.
    func renamed(_ newName: String) -> BarcodeResult {
        let n = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, case .object(var root) = json else { return self }
        if case .object(var product) = root["product"] ?? .null { product["name"] = .string(n); root["product"] = .object(product) }
        if case .object(var food) = root["food"] ?? .null { food["name"] = .string(n); root["food"] = .object(food) }
        return (try? BarcodeResult(.object(root))) ?? self
    }
    var brand: String { json["product"]["brand"].string }
    var unit: String { food["basis_unit"].string == "mL" ? "mL" : "g" }
    var serving: Double? {
        guard food["serving_unit"].string == unit,
              let n = food["serving_quantity"].number, n.isFinite, n > 0 else { return nil }
        return n
    }
    var requestID: String { "lifeproto-barcode-" + code }

    /// The whole package in the food's unit, from the printed quantity ("355 mL", "12 x 355 ml", "1.75 L", "500g").
    /// nil when it isn't printed or is in the other unit (g vs mL is never converted: no density guesses).
    var packageAmount: Double? {
        Self.packageAmount(json["product"]["quantity"].string, unit: unit)
    }

    static func packageAmount(_ text: String, unit: String) -> Double? {
        let s = text.lowercased().replacingOccurrences(of: ",", with: ".")
        guard let regex = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*(ml|l|cl|g|kg)\b"#) else { return nil }
        let matches = regex.matches(in: s, range: NSRange(s.startIndex..., in: s))
        guard let last = matches.last, let nr = Range(last.range(at: 1), in: s), let ur = Range(last.range(at: 2), in: s),
              let n = Double(s[nr]), n > 0 else { return nil }
        let (value, u): (Double, String) = switch String(s[ur]) {
        case "l": (n * 1000, "mL"); case "cl": (n * 10, "mL"); case "ml": (n, "mL")
        case "kg": (n * 1000, "g"); default: (n, "g")
        }
        return u == unit && value <= 5000 ? value : nil
    }
    /// Display exactly the listed column. Missing values stay missing, including per-serving gaps.
    func nutrient(_ key: String) -> Double? {
        json["label"]["rows"].array.first { $0["key"].string == key }?[serving == nil ? "per_100" : "per_serving"].number
    }

    /// The nutrient for an amount in the food's unit, scaled from whichever column the database lists.
    func nutrient(_ key: String, amount: Double) -> Double? {
        let row = json["label"]["rows"].array.first { $0["key"].string == key }
        if let per100 = row?["per_100"].number { return per100 * amount / 100 }
        if let perServing = row?["per_serving"].number, let serving { return perServing * amount / serving }
        return nil
    }
}

/// Stored with the diary item so queue retries, edits and relaunches retain the original source payload.
/// Data keeps FoodItem's existing Codable/Hashable contract without changing JSONValue.
struct CapturedFood: Codable, Hashable {
    let requestID: String
    let payloadData: Data
    let existingID: String?
    var payload: JSONValue { (try? JSONDecoder().decode(JSONValue.self, from: payloadData)) ?? .null }
    var foodID: String { existingID ?? LiveCommands.uuid5(requestID + ":foods") }
    var unit: String { payload["basis_unit"].string }

    nonisolated init(requestID: String, payload: JSONValue, existingID: String? = nil) throws {
        self.requestID = requestID
        self.payloadData = try JSONEncoder().encode(payload)
        self.existingID = existingID
    }

    static func barcode(_ result: BarcodeResult, records: [JSONValue], previous: [CapturedFood] = []) throws -> CapturedFood {
        if let existing = LiveCatalog.barcodeRecord(result.code, records: records) {
            return try CapturedFood(requestID: result.requestID, payload: existing, existingID: existing["id"].string)
        }
        // Repeated scans before catalog refresh must submit the identical prerequisite, even if OFF changes.
        if let pending = previous.first(where: { $0.requestID == result.requestID }) { return pending }
        return try CapturedFood(requestID: result.requestID, payload: result.food)
    }

    func item(quantity: Double, source: FoodSource) throws -> FoodItem {
        guard let basis = payload["basis_quantity"].number, basis.isFinite, basis > 0,
              ["g", "mL"].contains(unit), quantity.isFinite, quantity > 0,
              let macros = LiveCatalog.macros(payload["nutrients"]) else {
            throw EntryError.invalid("This product is missing nutrition values. Photograph the label to confirm them before logging.")
        }
        let scale = quantity / basis
        guard [macros.kcal, macros.protein, macros.carbs, macros.fat].allSatisfy({ ($0 * scale).isFinite && $0 * scale < Double(Int.max) }) else {
            throw EntryError.invalid("Check the portion and nutrition values.")
        }
        var item = FoodItem(name: payload["name"].string, amount: "\(FoodDef.fmt(quantity)) \(unit)",
            kcal: macros.kcal * scale, protein: macros.protein * scale, carbs: macros.carbs * scale,
            fat: macros.fat * scale, source: source)
        item.fibre = payload["nutrients"]["fibre_g"].number.flatMap { $0.isFinite && $0 >= 0 ? $0 * scale : nil }
        item.sodium = payload["nutrients"]["sodium_mg"].number.flatMap { $0.isFinite && $0 >= 0 ? $0 * scale : nil }
        item.foodID = "srv:" + foodID; item.qty = quantity; item.capture = self
        return item
    }

    var saveOnly: LiveWrite {
        LiveWrite(requestID: requestID, target: "catalog:" + foodID, content: .record(resource: "foods", payload: payload))
    }
}
