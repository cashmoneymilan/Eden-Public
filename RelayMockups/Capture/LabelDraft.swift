import Foundation

/// Editable strings are deliberately separate from OCR values: an empty field is never zero.
struct LabelDraft {
    enum Field: String, CaseIterable, Identifiable {
        case serving, kcal, protein, carbs, fat, saturatedFat, fibre, sugars, sodium
        var id: Self { self }
        var title: String {
            switch self {
            case .serving: "Serving size"
            case .kcal: "Calories"
            case .protein: "Protein (g)"
            case .carbs: "Carbohydrate (g)"
            case .fat: "Fat (g)"
            case .saturatedFat: "Saturated fat (g)"
            case .fibre: "Fibre (g)"
            case .sugars: "Sugars (g)"
            case .sodium: "Sodium (mg)"
            }
        }
        /// Row name without the unit (the unit sits after the value).
        var name: String {
            switch self {
            case .serving: "Serving"
            case .kcal: "Calories"
            case .protein: "Protein"
            case .carbs: "Carbs"
            case .fat: "Fat"
            case .saturatedFat: "Saturated fat"
            case .fibre: "Fibre"
            case .sugars: "Sugars"
            case .sodium: "Sodium"
            }
        }
        var unit: String { switch self { case .kcal: "kcal"; case .sodium: "mg"; default: "g" } }
        var required: Bool { [.serving, .kcal, .protein, .carbs, .fat].contains(self) }
    }
    var name = ""
    var brand = ""
    var unit: String
    var servingText: String
    var values: [Field: String]
    var uncertain: Set<Field>
    var amount = "1"
    var inServings = true

    init(_ reading: LabelReading) {
        unit = reading.servingUnit ?? "g"
        servingText = reading.servingText ?? ""
        let fields: [(Field, LabelField)] = [(.serving, reading.servingSize), (.kcal, reading.calories),
            (.protein, reading.protein), (.carbs, reading.carbohydrate), (.fat, reading.fat),
            (.saturatedFat, reading.saturatedFat), (.fibre, reading.fibre), (.sugars, reading.sugars), (.sodium, reading.sodium)]
        values = Dictionary(uniqueKeysWithValues: fields.map { key, field in
            (key, field.value.map { String(format: "%g", $0) } ?? "")
        })
        uncertain = Set(fields.filter { !$0.1.confident }.map(\.0))
    }

    static func number(_ string: String) -> Double? {
        let clean = string.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let n = Double(clean), n.isFinite, n >= 0, n <= 1_000_000 else { return nil }
        return n
    }

    func payload(photo: String?) throws -> JSONValue {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw EntryError.invalid("Give this food a name.") }
        var numbers: [Field: Double] = [:]
        for field in Field.allCases {
            let text = values[field, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty && !field.required { continue }
            guard let n = Self.number(text), field != .serving || n > 0 else {
                throw EntryError.invalid("Check \(field.title.lowercased()). Enter the value printed on the label.")
            }
            numbers[field] = n
        }
        guard ["g", "mL"].contains(unit) else { throw EntryError.invalid("Use grams or mL for the serving size.") }
        var nutrients: [String: JSONValue] = [:]
        for (field, key) in [(Field.kcal, "kcal"), (.protein, "protein_g"), (.carbs, "carbs_g"),
                             (.fat, "fat_g"), (.fibre, "fibre_g"), (.sodium, "sodium_mg")] {
            if let n = numbers[field] { nutrients[key] = .number(n) }
        }
        var evidence = "Nutrition label photographed in Eden; values read on the phone and confirmed by the user"
        // The server's nutrient schema has no keys for saturated fat or sugars. Preserve confirmed readings as evidence.
        for field in [Field.saturatedFat, .sugars] {
            if let n = numbers[field] { evidence += "; \(field.title): \(n)" }
        }
        var payload: [String: JSONValue] = ["name": .string(name), "brand": .string(brand.trimmingCharacters(in: .whitespacesAndNewlines)),
            "preparation": .string("as sold"), "basis_quantity": .number(numbers[.serving]!), "basis_unit": .string(unit),
            "serving_quantity": .number(numbers[.serving]!), "serving_unit": .string(unit),
            "nutrients": .object(nutrients), "verification_status": .string("label_verified"), "provider": .string("label"),
            "evidence": .string(evidence)]
        if let photo { payload["label_photo"] = .string(photo) }
        return .object(payload)
    }

    func quantity() throws -> Double {
        guard let n = Self.number(amount), n > 0, let serving = Self.number(values[.serving, default: ""]), serving > 0 else {
            throw EntryError.invalid("Enter how much you ate.")
        }
        return inServings ? n * serving : n
    }
}
