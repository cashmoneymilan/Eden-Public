import Foundation

/// One food in the sample library. Macros are per one base unit (`unit`).
/// When `unit == "g"` the macros are per gram and quantities are grams.
struct FoodDef: Identifiable, Hashable {
    let id: String
    let name: String
    let aliases: [String]
    let unit: String
    let plural: String
    /// Grams in one base unit (1 for gram-based foods).
    let grams: Double
    let kcal: Double, protein: Double, carbs: Double, fat: Double
    /// Base units logged when no amount is said ("eggs" → 2).
    let defaultQty: Double
    /// Other units in grams, e.g. ["cup": 158, "tbsp": 16]. Base unit names are matched separately.
    var units: [String: Double] = [:]
    /// Restaurant and mixed dishes are estimates, not a single library food.
    var estimate = false
    var barcode: String? = nil
    /// Grams per countable piece for foods logged by weight ("12 almonds").
    var piece: Double? = nil
    /// Brand line for packaged foods (shown in Scan and Search).
    var brand: String? = nil
    /// Live label/barcode provenance; quantities remain in the declared g or mL unit.
    var capture: CapturedFood? = nil
    var fibre: Double? = nil
    var sodium: Double? = nil

    nonisolated func amountText(_ qty: Double) -> String {
        if unit == "mL" { return "\(FoodDef.fmt(qty)) mL" }
        if unit == "g" { return "\(FoodDef.fmt(qty.rounded())) g" }
        return "\(FoodDef.fmt(qty)) \(qty == 1 || (qty < 1 && qty > 0) ? unit : plural)"
    }

    nonisolated static func fmt(_ q: Double) -> String {
        guard q.isFinite, q >= Double(Int.min), q < Double(Int.max) else { return "—" }
        if q.rounded() == q { return "\(Int(q))" }
        // Quarters read as fractions: ¼ ½ ¾ 1¼ 1½ 2¾ …
        let whole = Int(q.rounded(.down))
        let frac = q - Double(whole)
        let glyph: String? = abs(frac - 0.25) < 0.001 ? "¼" : abs(frac - 0.5) < 0.001 ? "½" : abs(frac - 0.75) < 0.001 ? "¾" : nil
        if let glyph { return (whole == 0 ? "" : "\(whole)") + glyph }
        return String(format: "%.1f", q)
    }
}

/// ~55 foods with per-unit macros (rounded USDA / label values). Sample data, not a nutrition database.
/// The Food agent owns this file (search and the barcode table live on top of it).
enum FoodLibrary {
    nonisolated static let all: [FoodDef] = [
        // Breakfast staples
        FoodDef(id: "egg", name: "Eggs", aliases: ["egg", "eggs", "scrambled eggs", "scrambled egg", "fried eggs", "fried egg", "boiled eggs", "boiled egg", "hard boiled eggs", "omelette", "omelet"],
                unit: "large egg", plural: "large eggs", grams: 50, kcal: 72, protein: 6.3, carbs: 0.4, fat: 4.8, defaultQty: 2),
        FoodDef(id: "eggwhite", name: "Egg whites", aliases: ["egg white", "egg whites"],
                unit: "egg white", plural: "egg whites", grams: 33, kcal: 17, protein: 3.6, carbs: 0.2, fat: 0, defaultQty: 4, units: ["cup": 243]),
        FoodDef(id: "sourdough", name: "Sourdough toast", aliases: ["sourdough", "sourdough toast", "toast", "slice of toast", "slices of toast", "bread", "sourdough bread"],
                unit: "slice", plural: "slices", grams: 50, kcal: 130, protein: 5, carbs: 25, fat: 1, defaultQty: 2),
        FoodDef(id: "butter", name: "Butter", aliases: ["butter"],
                unit: "tsp", plural: "tsp", grams: 5, kcal: 36, protein: 0, carbs: 0, fat: 4, defaultQty: 1, units: ["tbsp": 14, "pat": 5]),
        FoodDef(id: "oikos", name: "Oikos Pro yogurt", aliases: ["oikos", "oikos pro", "oikos pro yogurt", "oikos yogurt"],
                unit: "cup", plural: "cups", grams: 150, kcal: 140, protein: 20, carbs: 7, fat: 3, defaultQty: 1, barcode: "2001234500012"),
        FoodDef(id: "corepower", name: "Core Power Elite shake", aliases: ["core power", "core power shake", "core power elite", "corepower", "core power protein shake"],
                unit: "bottle", plural: "bottles", grams: 414, kcal: 230, protein: 42, carbs: 8, fat: 3.5, defaultQty: 1, barcode: "2001234500029"),
        FoodDef(id: "oats", name: "Oats", aliases: ["oats", "oatmeal", "porridge", "rolled oats"],
                unit: "cup", plural: "cups", grams: 80, kcal: 300, protein: 10, carbs: 54, fat: 6, defaultQty: 0.5),
        FoodDef(id: "greekyogurt", name: "Greek yogurt, 0%", aliases: ["greek yogurt", "yogurt", "fage", "plain greek yogurt"],
                unit: "cup", plural: "cups", grams: 170, kcal: 90, protein: 18, carbs: 5, fat: 0, defaultQty: 1, barcode: "2001234500036"),
        FoodDef(id: "whey", name: "Whey protein", aliases: ["whey", "whey protein", "protein powder", "scoop of protein", "protein shake", "shake"],
                unit: "scoop", plural: "scoops", grams: 31, kcal: 120, protein: 24, carbs: 3, fat: 1.5, defaultQty: 1),
        FoodDef(id: "granola", name: "Granola", aliases: ["granola"],
                unit: "cup", plural: "cups", grams: 120, kcal: 480, protein: 12, carbs: 64, fat: 20, defaultQty: 0.5),
        FoodDef(id: "bagel", name: "Bagel", aliases: ["bagel", "bagels"],
                unit: "bagel", plural: "bagels", grams: 105, kcal: 270, protein: 10, carbs: 53, fat: 1.5, defaultQty: 1),
        FoodDef(id: "latte", name: "Latte, whole milk", aliases: ["latte", "lattes", "cappuccino"],
                unit: "12 oz cup", plural: "12 oz cups", grams: 355, kcal: 180, protein: 10, carbs: 15, fat: 9, defaultQty: 1),
        FoodDef(id: "coffee", name: "Black coffee", aliases: ["coffee", "black coffee", "americano", "espresso", "cold brew"],
                unit: "cup", plural: "cups", grams: 240, kcal: 2, protein: 0.3, carbs: 0, fat: 0, defaultQty: 1),
        FoodDef(id: "milk", name: "Milk, 2%", aliases: ["milk", "2% milk"],
                unit: "cup", plural: "cups", grams: 244, kcal: 122, protein: 8, carbs: 12, fat: 5, defaultQty: 1),
        FoodDef(id: "fairlife", name: "Fairlife milk", aliases: ["fairlife", "fairlife milk"],
                unit: "cup", plural: "cups", grams: 240, kcal: 120, protein: 13, carbs: 6, fat: 4.5, defaultQty: 1, barcode: "2001234500043"),

        // Fruit
        FoodDef(id: "banana", name: "Banana", aliases: ["banana", "bananas"],
                unit: "medium banana", plural: "medium bananas", grams: 118, kcal: 105, protein: 1.3, carbs: 27, fat: 0.4, defaultQty: 1),
        FoodDef(id: "apple", name: "Apple", aliases: ["apple", "apples", "honeycrisp"],
                unit: "medium apple", plural: "medium apples", grams: 182, kcal: 95, protein: 0.5, carbs: 25, fat: 0.3, defaultQty: 1),
        FoodDef(id: "blueberries", name: "Blueberries", aliases: ["blueberries", "berries", "blueberry"],
                unit: "cup", plural: "cups", grams: 148, kcal: 85, protein: 1.1, carbs: 21, fat: 0.5, defaultQty: 1),
        FoodDef(id: "strawberries", name: "Strawberries", aliases: ["strawberries", "strawberry"],
                unit: "cup", plural: "cups", grams: 152, kcal: 50, protein: 1, carbs: 12, fat: 0.5, defaultQty: 1),
        FoodDef(id: "avocado", name: "Avocado", aliases: ["avocado", "avocados", "avo"],
                unit: "avocado", plural: "avocados", grams: 150, kcal: 240, protein: 3, carbs: 13, fat: 22, defaultQty: 0.5),
        FoodDef(id: "orangejuice", name: "Orange juice", aliases: ["orange juice", "oj"],
                unit: "cup", plural: "cups", grams: 248, kcal: 112, protein: 2, carbs: 26, fat: 0.5, defaultQty: 1),

        // Protein
        FoodDef(id: "chicken", name: "Chicken breast", aliases: ["chicken", "chicken breast", "chicken breasts", "grilled chicken"],
                unit: "g", plural: "g", grams: 1, kcal: 1.65, protein: 0.31, carbs: 0, fat: 0.036, defaultQty: 170, units: ["breast": 170, "breasts": 170, "piece": 120]),
        FoodDef(id: "salmon", name: "Salmon", aliases: ["salmon", "salmon fillet"],
                unit: "g", plural: "g", grams: 1, kcal: 2.08, protein: 0.2, carbs: 0, fat: 0.13, defaultQty: 170, units: ["fillet": 170, "piece": 140]),
        FoodDef(id: "steak", name: "Sirloin steak", aliases: ["steak", "sirloin", "sirloin steak", "ribeye"],
                unit: "g", plural: "g", grams: 1, kcal: 2.06, protein: 0.3, carbs: 0, fat: 0.09, defaultQty: 200),
        FoodDef(id: "groundbeef", name: "Ground beef, 90%", aliases: ["ground beef", "beef", "mince"],
                unit: "g", plural: "g", grams: 1, kcal: 2.17, protein: 0.26, carbs: 0, fat: 0.12, defaultQty: 150),
        FoodDef(id: "turkey", name: "Ground turkey, 93%", aliases: ["turkey", "ground turkey"],
                unit: "g", plural: "g", grams: 1, kcal: 1.5, protein: 0.2, carbs: 0, fat: 0.08, defaultQty: 150),
        FoodDef(id: "shrimp", name: "Shrimp", aliases: ["shrimp", "prawns"],
                unit: "g", plural: "g", grams: 1, kcal: 0.99, protein: 0.24, carbs: 0, fat: 0.003, defaultQty: 120),
        FoodDef(id: "tuna", name: "Tuna, canned", aliases: ["tuna", "can of tuna", "canned tuna"],
                unit: "can", plural: "cans", grams: 120, kcal: 120, protein: 26, carbs: 0, fat: 1, defaultQty: 1, barcode: "2001234500128"),
        FoodDef(id: "cottagecheese", name: "Cottage cheese, 2%", aliases: ["cottage cheese"],
                unit: "cup", plural: "cups", grams: 226, kcal: 183, protein: 24, carbs: 10, fat: 5, defaultQty: 0.5),
        FoodDef(id: "cheddar", name: "Cheddar", aliases: ["cheese", "cheddar", "cheddar cheese"],
                unit: "slice", plural: "slices", grams: 28, kcal: 113, protein: 7, carbs: 0.4, fat: 9, defaultQty: 1),
        FoodDef(id: "proteinbar", name: "Protein bar", aliases: ["protein bar", "quest bar", "bar"],
                unit: "bar", plural: "bars", grams: 60, kcal: 190, protein: 21, carbs: 22, fat: 8, defaultQty: 1, barcode: "2001234500050"),
        FoodDef(id: "jerky", name: "Beef jerky", aliases: ["jerky", "beef jerky"],
                unit: "oz", plural: "oz", grams: 28, kcal: 80, protein: 13, carbs: 5, fat: 1, defaultQty: 1),

        // Carbs and sides
        FoodDef(id: "rice", name: "White rice, cooked", aliases: ["rice", "white rice", "jasmine rice"],
                unit: "cup", plural: "cups", grams: 158, kcal: 205, protein: 4.3, carbs: 45, fat: 0.4, defaultQty: 1),
        FoodDef(id: "pasta", name: "Pasta, cooked", aliases: ["pasta", "spaghetti", "penne"],
                unit: "cup", plural: "cups", grams: 140, kcal: 220, protein: 8, carbs: 43, fat: 1.3, defaultQty: 1.5),
        FoodDef(id: "sweetpotato", name: "Sweet potato", aliases: ["sweet potato", "sweet potatoes"],
                unit: "medium potato", plural: "medium potatoes", grams: 130, kcal: 112, protein: 2, carbs: 26, fat: 0.1, defaultQty: 1),
        FoodDef(id: "potato", name: "Potato", aliases: ["potato", "potatoes", "baked potato"],
                unit: "medium potato", plural: "medium potatoes", grams: 173, kcal: 160, protein: 4, carbs: 37, fat: 0.2, defaultQty: 1),
        FoodDef(id: "tortilla", name: "Flour tortilla", aliases: ["tortilla", "tortillas", "wrap"],
                unit: "tortilla", plural: "tortillas", grams: 45, kcal: 140, protein: 4, carbs: 24, fat: 3.5, defaultQty: 1),
        FoodDef(id: "blackbeans", name: "Black beans", aliases: ["black beans", "beans"],
                unit: "cup", plural: "cups", grams: 172, kcal: 227, protein: 15, carbs: 41, fat: 1, defaultQty: 0.5),
        FoodDef(id: "ricecake", name: "Rice cake", aliases: ["rice cake", "rice cakes"],
                unit: "rice cake", plural: "rice cakes", grams: 9, kcal: 35, protein: 0.7, carbs: 7, fat: 0.3, defaultQty: 2),

        // Veg
        FoodDef(id: "broccoli", name: "Broccoli", aliases: ["broccoli"],
                unit: "cup", plural: "cups", grams: 91, kcal: 31, protein: 2.5, carbs: 6, fat: 0.3, defaultQty: 1),
        FoodDef(id: "spinach", name: "Spinach", aliases: ["spinach"],
                unit: "cup", plural: "cups", grams: 30, kcal: 7, protein: 0.9, carbs: 1.1, fat: 0.1, defaultQty: 2),
        FoodDef(id: "greens", name: "Mixed greens", aliases: ["greens", "salad", "side salad", "mixed greens", "veg", "vegetables", "veggies"],
                unit: "cup", plural: "cups", grams: 60, kcal: 15, protein: 1, carbs: 3, fat: 0.2, defaultQty: 2),

        // Fats, extras
        FoodDef(id: "peanutbutter", name: "Peanut butter", aliases: ["peanut butter", "pb"],
                unit: "tbsp", plural: "tbsp", grams: 16, kcal: 95, protein: 3.5, carbs: 3.5, fat: 8, defaultQty: 2),
        FoodDef(id: "almonds", name: "Almonds", aliases: ["almonds", "almond"],
                unit: "oz", plural: "oz", grams: 28, kcal: 164, protein: 6, carbs: 6, fat: 14, defaultQty: 1, units: ["handful": 28], piece: 1.2),
        FoodDef(id: "cashews", name: "Cashews", aliases: ["cashews", "cashew"],
                unit: "oz", plural: "oz", grams: 28, kcal: 157, protein: 5, carbs: 9, fat: 12, defaultQty: 1, units: ["handful": 28], piece: 1.6),
        FoodDef(id: "oliveoil", name: "Olive oil", aliases: ["olive oil", "oil"],
                unit: "tbsp", plural: "tbsp", grams: 14, kcal: 119, protein: 0, carbs: 0, fat: 13.5, defaultQty: 1, units: ["tsp": 4.5]),
        FoodDef(id: "honey", name: "Honey", aliases: ["honey"],
                unit: "tbsp", plural: "tbsp", grams: 21, kcal: 64, protein: 0, carbs: 17, fat: 0, defaultQty: 1, units: ["tsp": 7]),
        FoodDef(id: "hummus", name: "Hummus", aliases: ["hummus"],
                unit: "tbsp", plural: "tbsp", grams: 15, kcal: 35, protein: 1, carbs: 2, fat: 2.5, defaultQty: 2),
        FoodDef(id: "darkchocolate", name: "Dark chocolate", aliases: ["dark chocolate"],
                unit: "oz", plural: "oz", grams: 28, kcal: 170, protein: 2, carbs: 13, fat: 12, defaultQty: 1, units: ["square": 10]),
        FoodDef(id: "icecream", name: "Ice cream", aliases: ["ice cream"],
                unit: "cup", plural: "cups", grams: 132, kcal: 270, protein: 5, carbs: 32, fat: 14, defaultQty: 1),

        // Packaged (scan table). Label values rounded; barcodes are sample codes (GS1 in-store range 200…), not real product codes.
        FoodDef(id: "premier", name: "Premier Protein shake", aliases: ["premier protein", "premier shake", "premier protein shake"],
                unit: "bottle", plural: "bottles", grams: 325, kcal: 160, protein: 30, carbs: 5, fat: 3, defaultQty: 1, barcode: "2001234500067", brand: "Premier Protein · 11 fl oz"),
        FoodDef(id: "barebells", name: "Barebells protein bar", aliases: ["barebells", "barebells bar"],
                unit: "bar", plural: "bars", grams: 55, kcal: 200, protein: 20, carbs: 18, fat: 7, defaultQty: 1, barcode: "2001234500074", brand: "Barebells · 55 g"),
        FoodDef(id: "rxbar", name: "RXBAR, chocolate sea salt", aliases: ["rxbar", "rx bar"],
                unit: "bar", plural: "bars", grams: 52, kcal: 210, protein: 12, carbs: 23, fat: 9, defaultQty: 1, barcode: "2001234500081", brand: "RXBAR · 52 g"),
        FoodDef(id: "daveskiller", name: "21 Whole Grains bread", aliases: ["daves killer bread", "dave's killer bread", "whole grain bread", "21 whole grains"],
                unit: "slice", plural: "slices", grams: 45, kcal: 110, protein: 5, carbs: 22, fat: 1.5, defaultQty: 2, barcode: "2001234500098", brand: "Dave's Killer Bread · 1 slice"),
        FoodDef(id: "siggis", name: "Skyr, vanilla", aliases: ["siggis", "siggi's", "skyr"],
                unit: "cup", plural: "cups", grams: 150, kcal: 110, protein: 15, carbs: 11, fat: 0, defaultQty: 1, barcode: "2001234500104", brand: "Siggi's · 5.3 oz"),
        FoodDef(id: "kodiak", name: "Protein pancake mix", aliases: ["kodiak", "kodiak cakes", "protein pancakes", "pancakes"],
                unit: "½ cup dry", plural: "½ cups dry", grams: 53, kcal: 190, protein: 14, carbs: 30, fat: 2, defaultQty: 1, barcode: "2001234500111", brand: "Kodiak · Power Cakes"),

        // Meals out (estimates)
        FoodDef(id: "chipotlebowl", name: "Chicken bowl, double chicken, no rice", aliases: ["chipotle", "chipotle bowl", "burrito bowl", "chicken bowl", "chicken burrito bowl"],
                unit: "bowl", plural: "bowls", grams: 520, kcal: 650, protein: 72, carbs: 34, fat: 24, defaultQty: 1, estimate: true),
        FoodDef(id: "pizza", name: "Pizza", aliases: ["pizza", "slice of pizza", "slices of pizza"],
                unit: "slice", plural: "slices", grams: 107, kcal: 285, protein: 12, carbs: 36, fat: 10, defaultQty: 2, estimate: true),
        FoodDef(id: "burger", name: "Burger", aliases: ["burger", "cheeseburger", "hamburger"],
                unit: "burger", plural: "burgers", grams: 220, kcal: 540, protein: 30, carbs: 40, fat: 28, defaultQty: 1, estimate: true),
        FoodDef(id: "turkeysandwich", name: "Turkey sandwich", aliases: ["turkey sandwich", "sandwich"],
                unit: "sandwich", plural: "sandwiches", grams: 230, kcal: 360, protein: 25, carbs: 38, fat: 11, defaultQty: 1, estimate: true),
        FoodDef(id: "sushi", name: "Salmon sushi roll", aliases: ["sushi", "sushi roll", "salmon roll"],
                unit: "roll", plural: "rolls", grams: 200, kcal: 300, protein: 14, carbs: 42, fat: 8, defaultQty: 1, estimate: true),
        FoodDef(id: "salmondinner", name: "Salmon, rice and greens", aliases: ["salmon rice and greens", "salmon dinner"],
                unit: "plate", plural: "plates", grams: 450, kcal: 640, protein: 48, carbs: 55, fat: 24, defaultQty: 1, estimate: true),
    ]

    static let byID: [String: FoodDef] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static var available: [FoodDef] { Variant.current.usesLiveData ? LiveCatalog.foods + all : all }
    static func food(_ id: String) -> FoodDef? {
        if Variant.current.usesLiveData, let food = LiveCatalog.foods.first(where: { $0.id == id }) { return food }
        return byID[id]
    }

    /// Every alias → food, longest alias first (server foods before sample ones), for the matcher.
    /// Cached; `LiveCatalog.register` rebuilds it when the user's catalog changes.
    typealias Alias = (alias: [String], food: FoodDef)
    static private(set) var aliasIndex: [Alias] = buildAliasIndex(available)

    static func installAliases(_ aliases: [Alias]) { aliasIndex = aliases }

    nonisolated static func buildAliasIndex(_ foods: [FoodDef]) -> [Alias] {
        var out: [(alias: [String], food: FoodDef)] = []
        for f in foods { for a in f.aliases { out.append((a.split(separator: " ").map(String.init), f)) } }
        return out.sorted {
            if $0.alias.count != $1.alias.count { return $0.alias.count > $1.alias.count }
            return $0.food.id.hasPrefix("srv:") && !$1.food.id.hasPrefix("srv:")
        }
    }

    /// The sample barcode table. UPC-A (12 digits) and EAN-13 (13 digits) of the same code both match.
    static func food(barcode: String) -> FoodDef? {
        let code = normalise(barcode)
        return available.first { $0.barcode.map(normalise) == code }
    }
    static var barcoded: [FoodDef] { all.filter { $0.barcode != nil } }
    private static func normalise(_ code: String) -> String {
        let digits = code.filter(\.isNumber)
        return String(digits.drop { $0 == "0" })
    }

    // MARK: Search

    /// Fast fuzzy search over names and aliases. `boost` (food id → weight) lifts foods you log often.
    /// Scores: whole-word prefix > substring > alias > letters in order > one typo.
    static func search(_ raw: String, boost: [String: Double] = [:]) -> [FoodDef] {
        let q = raw.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let qWords = q.split(separator: " ").map(String.init)
        var scored: [(FoodDef, Double)] = []
        for f in available {
            let name = f.name.lowercased()
            let hay = [name] + f.aliases + [f.brand?.lowercased() ?? ""]
            var s = 0.0
            if name.hasPrefix(q) { s = 100 }
            else if name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { s = 90 }
            else if f.aliases.contains(where: { $0.hasPrefix(q) }) { s = 80 }
            else if hay.contains(where: { $0.contains(q) }) { s = 70 }
            else if qWords.count > 1, qWords.allSatisfy({ w in hay.contains { $0.contains(w) } }) { s = 65 }
            else if q.count >= 3, hay.contains(where: { inOrder(q, $0) && $0.count <= q.count * 3 }) { s = 40 }
            else if q.count >= 4, hay.contains(where: { h in h.split(separator: " ").contains { oneTypo(q, String($0.prefix(q.count))) } }) { s = 30 }
            guard s > 0 else { continue }
            if f.id.hasPrefix("srv:") { s += 200 }
            s += min(25, (boost[f.id] ?? 0) * 3)
            scored.append((f, s))
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }.map(\.0)
    }

    /// All letters of `q` appear in `s` in order ("chkn" → "chicken").
    private static func inOrder(_ q: String, _ s: String) -> Bool {
        var it = s.makeIterator()
        for c in q where c != " " {
            var found = false
            while let n = it.next() { if n == c { found = true; break } }
            if !found { return false }
        }
        return true
    }

    /// Same length, at most one substitution or one adjacent swap ("chikcen" ~ "chicken").
    private static func oneTypo(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard x.count == y.count else { return false }
        let diff = x.indices.filter { x[$0] != y[$0] }
        if diff.count <= 1 { return true }
        if diff.count == 2, diff[1] == diff[0] + 1, x[diff[0]] == y[diff[1]], x[diff[1]] == y[diff[0]] { return true }
        return false
    }
}
