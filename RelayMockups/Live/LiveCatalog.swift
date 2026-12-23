import Foundation

@MainActor
enum LiveCatalog {
    static private(set) var foods: [FoodDef] = []

    static func register(_ records: [JSONValue]) {
        registerMapped(Mapped(records, includeLiveAliases: Variant.current.usesLiveData))
    }

    nonisolated struct Mapped {
        let foods: [FoodDef]
        let aliases: [FoodLibrary.Alias]

        init(_ records: [JSONValue], includeLiveAliases: Bool) {
            foods = SourceRules.activeCatalog(records).compactMap { LiveCatalog.food($0) }
            aliases = FoodLibrary.buildAliasIndex(includeLiveAliases ? foods + FoodLibrary.all : FoodLibrary.all)
        }
    }

    static func registerMapped(_ mapped: Mapped) {
        foods = mapped.foods
        FoodLibrary.installAliases(mapped.aliases)
    }

    /// Includes volume and partial records that cannot be represented by the gram-only sample library.
    static func barcodeRecord(_ code: String, records: [JSONValue]) -> JSONValue? {
        SourceRules.activeCatalog(records).first { $0["barcode"].string == code && !$0["id"].string.isEmpty }
    }

    nonisolated static func food(_ row: JSONValue, batch: Bool = false) -> FoodDef? {
        let id = row["id"].string, name = row["name"].string
        let unit = row["basis_unit"].string
        // Keep volume in mL end to end; never infer a density.
        guard batch || unit.isEmpty || ["g", "mL"].contains(unit), !id.isEmpty, !name.isEmpty,
              let basis = batch ? row["finished_g"].number : (row["basis_quantity"].number ?? row["basis_g"].number),
              basis.isFinite, basis > 0, let macros = macros(row["nutrients"]) else { return nil }
        let baseUnit = batch || unit.isEmpty ? "g" : unit
        let serving = row["serving_unit"].string == baseUnit ? row["serving_quantity"].number : nil
        let alias = Matcher.tokenize(name)
        let captured: CapturedFood? = !batch && (baseUnit == "mL" || ["label", "off"].contains(row["provider"].string))
            ? try? CapturedFood(requestID: row["request_id"].string.isEmpty ? "lifeproto-catalog-" + id : row["request_id"].string,
                                payload: row, existingID: id) : nil
        var definition = FoodDef(id: "srv:" + id, name: name, aliases: alias.isEmpty ? [] : [alias.joined(separator: " ")], unit: baseUnit, plural: baseUnit, grams: 1,
                       kcal: macros.kcal / basis, protein: macros.protein / basis,
                       carbs: macros.carbs / basis, fat: macros.fat / basis,
                       defaultQty: serving.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 100,
                       units: baseUnit == "mL" ? ["ml": 1, "millilitre": 1, "millilitres": 1, "milliliter": 1, "milliliters": 1] : [:],
                       estimate: row["verification_status"].string == "estimate",
                       barcode: text(row["barcode"]), brand: text(row["brand"]), capture: captured)
        definition.fibre = row["nutrients"]["fibre_g"].number.flatMap { $0.isFinite && $0 >= 0 ? $0 / basis : nil }
        definition.sodium = row["nutrients"]["sodium_mg"].number.flatMap { $0.isFinite && $0 >= 0 ? $0 / basis : nil }
        return definition
    }

    nonisolated static func macros(_ row: JSONValue) -> Macros? {
        guard let kcal = row["kcal"].number, let protein = row["protein_g"].number,
              let carbs = row["carbs_g"].number, let fat = row["fat_g"].number,
              [kcal, protein, carbs, fat].allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    nonisolated static func text(_ value: JSONValue) -> String? { value.string.isEmpty ? nil : value.string }
}
