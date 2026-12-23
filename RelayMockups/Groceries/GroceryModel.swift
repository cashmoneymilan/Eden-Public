import Foundation

struct GroceryInput: Codable, Hashable {
    var name: String
    var quantity: Double? = nil
    var unit: String? = nil
    var foodID: String? = nil

    var amount: String {
        [quantity.map(FoodDef.fmt), unit].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }
    var payload: JSONValue {
        var p: [String: JSONValue] = ["name": .string(name), "list_status": .string("needed")]
        if let quantity { p["quantity"] = .number(quantity) }
        if let unit { p["unit"] = .string(unit) }
        if let foodID { p["food_id"] = .string(foodID) }
        return .object(p)
    }
    func validated() throws -> Self {
        var item = self
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.name.isEmpty, item.name.count <= 150,
              quantity.map({ $0.isFinite && $0 > 0 }) ?? true else {
            throw EngineSpecError.invalid("Enter an item name and a positive quantity, if known.")
        }
        item.unit = unit?.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.unit?.isEmpty == true { item.unit = nil }
        return item
    }
}

struct GroceryModel: Codable, Equatable {
    struct Shopping: Codable, Identifiable, Equatable {
        var id: String
        var revision: Int? = nil
        var item: GroceryInput
        var status = "needed"
        var addedAt: String? = nil
        var boughtDay: DayKey? = nil
        var serverID: String? = nil
        var requestID: String? = nil
        var position: Int? = nil
        var payload: JSONValue {
            var p = item.payload.object; p["list_status"] = .string(status)
            if let position { p["position"] = .number(Double(position)) }
            return .object(p)
        }
    }
    struct Pantry: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var foodID: String? = nil
        var remaining: Double? = nil
        var unit: String? = nil
        var purchased: JSONValue? = nil
        var orderID: String? = nil
        var expiryStatus = ""
        var lowStock = false
        var revision: Int? = nil
        var store: String? = nil
        /// Delivered by Instacart and not yet confirmed as still here or used up.
        var toCheck = false
        var serverID: String? = nil
        var requestID: String? = nil
        var packSize: String? = nil
        var bought: Double? = nil
        var lotPayload: JSONValue {
            var p: [String: JSONValue] = ["name": .string(name), "unit": .string(unit ?? "each")]
            if let foodID { p["food_id"] = .string(foodID) }
            return .object(p)
        }
        func sameContent(as other: Self) -> Bool {
            name == other.name && remaining == other.remaining && unit == other.unit && toCheck == other.toCheck
                && packSize == other.packSize && bought == other.bought
        }
        var remainingText: String? {
            guard let remaining, remaining.isFinite, remaining >= 0 else { return nil }
            let amount = remaining.formatted(.number.precision(.fractionLength(0...3)))
            if let packSize, !isMeasured {
                return "\(amount) left · \(Self.displaySize(packSize)) each"
            }
            return [amount, unit, "left"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        }
        var deliveredText: String? {
            guard let bought else { return packSize.map(Self.displaySize) }
            let amount = "Bought " + bought.formatted(.number.precision(.fractionLength(0...3)))
            if let packSize, !isMeasured {
                return "\(amount) · \(Self.displaySize(packSize)) each"
            }
            if isMeasured, let unit { return "\(amount) \(unit)" }
            return amount
        }
        private var isMeasured: Bool {
            ["mg", "g", "kg", "oz", "lb", "lbs", "ml", "cl", "l", "fl oz"].contains(unit?.lowercased() ?? "")
        }
        fileprivate static func displaySize(_ size: String) -> String {
            size.replacingOccurrences(of: #"(?<=\d)\s*[x×]\s*(?=\d)"#, with: " × ",
                                      options: [.regularExpression, .caseInsensitive])
        }
    }
    struct Order: Codable, Identifiable, Equatable {
        struct Line: Codable, Equatable {
            var item: GroceryInput
            var category: String
            var packSize: String? = nil
        }
        var id: String
        var orderID: String
        var date: String
        var status: String
        var lines: [Line]
        var title: String { "Instacart · " + GroceryModel.dateLabel(date) }
    }
    struct Suggestion: Codable, Equatable {
        var item: GroceryInput
        var reason: String
    }
    private final class Lists {
        var pantryByDay: [DayKey: [Pantry]]?
        var orderDates: [String: String]?
        var needed: [Shopping]?
        var bought: [DayKey: [Shopping]]?
    }
    private var lists = Lists()
    enum CodingKeys: CodingKey { case shopping, pantry, orders, suggestions }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.shopping == rhs.shopping && lhs.pantry == rhs.pantry && lhs.orders == rhs.orders && lhs.suggestions == rhs.suggestions
    }
    nonisolated init(shopping: [Shopping] = [], pantry: [Pantry] = [], orders: [Order] = [], suggestions: [Suggestion] = []) {
        self.shopping = shopping
        self.pantry = pantry
        self.orders = orders
        self.suggestions = suggestions
    }

    // Replacing the memo on mutation preserves value semantics for snapshots and Undo.
    var shopping: [Shopping] = [] { didSet { lists = Lists() } }
    var pantry: [Pantry] = [] { didSet { lists = Lists() } }
    var orders: [Order] = [] { didSet { lists = Lists() } }
    var suggestions: [Suggestion] = []
    /// Same items as far as the user can tell (save receipts stamped on later don't count as a change, so Undo stays offered).
    static func samePantry(_ a: [Pantry], _ b: [Pantry]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.id == $1.id && $0.sameContent(as: $1) }
    }
    var needed: [Shopping] {
        if let needed = lists.needed { return needed }
        let needed = shopping.enumerated().filter { $0.element.status == "needed" }.sorted {
            ($0.element.position ?? $0.offset) < ($1.element.position ?? $1.offset)
        }.map(\.element)
        lists.needed = needed
        return needed
    }
    func bought(on day: DayKey) -> [Shopping] {
        if lists.bought == nil {
            let dated = shopping.filter { $0.status == "bought" && $0.boughtDay != nil }
            lists.bought = Dictionary(grouping: dated) { $0.boughtDay! }
        }
        return lists.bought?[day] ?? []
    }

    static func dateLabel(_ raw: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_CA"); f.timeZone = LiveMapper.calendar.timeZone
        f.calendar = LiveMapper.calendar; f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: String(raw.prefix(10))) else { return "Date unknown" }
        f.dateFormat = "MMM d"; return f.string(from: date)
    }
    func pantryDate(_ item: Pantry) -> String {
        if lists.orderDates == nil {
            var dates: [String: String] = [:]
            for order in orders.reversed() {
                dates[order.id] = order.date
                dates[order.orderID] = order.date
            }
            lists.orderDates = dates
        }
        return String((item.orderID.flatMap { lists.orderDates?[$0] } ?? item.purchased?.string ?? "").prefix(10))
    }

    var checkedByDay: [DayKey: [Pantry]] {
        if let cached = lists.pantryByDay { return cached }
        let groups = Dictionary(grouping: pantry.filter { !$0.toCheck }, by: pantryDate)
        lists.pantryByDay = groups
        return groups
    }

    enum FoodMatch {
        case pantry(Pantry)
        case order(Order.Line, date: String)

        var name: String {
            switch self {
            case .pantry(let item): item.name
            case .order(let line, _): line.item.name
            }
        }
        var packSize: String? {
            switch self {
            case .pantry(let item): item.packSize
            case .order(let line, _): line.packSize
            }
        }
    }

    static func foodWords(_ name: String) -> [String] {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map { word in
                // Handle ordinary plurals such as egg/eggs without substring matches like ham/Champagne.
                String(word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? word.dropLast() : word)
            }
    }

    func foodMatches(_ query: String, packSize: String? = nil) -> [FoodMatch] {
        let words = Set(Self.foodWords(query))
        guard !words.isEmpty else { return [] }
        func sizeKey(_ size: String) -> String {
            Pantry.displaySize(size).lowercased().filter { !$0.isWhitespace }
        }
        let requestedSize = packSize.map(sizeKey)
        var matches = pantry.filter { ($0.remaining ?? 1) > 0 }.map(FoodMatch.pantry)
        for order in orders where order.status == "delivered" {
            matches += order.lines.filter {
                !["household", "supplement", "unknown"].contains($0.category.lowercased())
            }.map { .order($0, date: order.date) }
        }
        var seen = Set<String>()
        var exact: [FoodMatch] = [], related: [FoodMatch] = []
        for match in matches {
            let name = Self.foodWords(match.name)
            let nameWords = Set(name)
            let size = match.packSize.map(sizeKey)
            guard words.isSubset(of: nameWords), requestedSize == nil || size == requestedSize else { continue }
            let key = name.joined(separator: " ") + "|" + (size ?? "")
            guard seen.insert(key).inserted else { continue }
            if nameWords == words { exact.append(match) } else { related.append(match) }
        }
        return exact + related
    }

    static func sample(day: DayKey) -> Self {
        Self(shopping: ["Eggs", "Milk", "Avocados"].map { Shopping(id: UUID().uuidString, item: .init(name: $0)) },
             pantry: [.init(id: "sample-oats", name: "Rolled oats", foodID: "sample-oats", remaining: 2, unit: "servings", orderID: "sample-order", lowStock: true),
                      .init(id: "sample-yogurt", name: "Greek yogurt", foodID: "sample-yogurt", orderID: "sample-order"),
                      .init(id: "sample-shrimp", name: "Kirkland Signature Breaded Panko Shrimp", remaining: 1, unit: "each",
                            orderID: "sample-order", store: "Costco", toCheck: true),
                      .init(id: "sample-pasta", name: "Antonio Amato Pasta Variety Pack", remaining: 1, unit: "each",
                            orderID: "sample-order", store: "Costco", toCheck: true),
                      .init(id: "sample-eggs", name: "Gray Ridge Egg Farms Large Brown Eggs", remaining: 1, unit: "each",
                            orderID: "sample-order", store: "Costco", toCheck: true)],
             orders: [.init(id: "sample-order", orderID: "sample-order", date: day, status: "delivered", lines: [
                .init(item: .init(name: "Rolled oats", quantity: 1, unit: "bag"), category: "Breakfast"),
                .init(item: .init(name: "Greek yogurt", quantity: 1, unit: "tub"), category: "Dairy")])],
             suggestions: [.init(item: .init(name: "Rolled oats", foodID: "sample-oats"), reason: "Running low")])
    }
}

extension LiveMapper {
    nonisolated static func groceries(_ json: JSONValue) -> GroceryModel {
        func finite(_ v: JSONValue) -> Double? { v.number.flatMap { $0.isFinite ? $0 : nil } }
        func text(_ r: JSONValue, _ k: String) -> String? { LiveCatalog.text(r[k]) }
        func input(_ r: JSONValue) -> GroceryInput {
            .init(name: r["name"].string, quantity: finite(r["quantity"]), unit: text(r, "unit"), foodID: text(r, "food_id"))
        }
        return GroceryModel(shopping: json["shopping"].array.compactMap { r in
            guard let id = text(r, "id"), !r["name"].string.isEmpty else { return nil }
            return .init(id: id, revision: finite(r["revision"]).flatMap(Int.init(exactly:)), item: input(r),
                         status: text(r, "list_status") ?? "needed", addedAt: text(r, "added_at"), serverID: id, requestID: text(r, "request_id"), position: finite(r["position"]).flatMap(Int.init(exactly:)))
        }, pantry: json["pantry"].array.compactMap { r in
            guard let id = text(r, "id"), !r["name"].string.isEmpty else { return nil }
            return .init(id: id, name: r["name"].string, foodID: text(r, "food_id"), remaining: finite(r["remaining"]),
                         unit: text(r, "unit"), purchased: r["purchased"] == .null ? nil : r["purchased"],
                         orderID: text(r, "order_id"), expiryStatus: r["expiry_status"].string, lowStock: r["low_stock"].bool,
                         revision: finite(r["revision"]).flatMap(Int.init(exactly:)), store: text(r, "store"), toCheck: r["to_check"].bool,
                         serverID: id, requestID: text(r, "request_id"), packSize: text(r, "pack_size") ?? text(r, "size"),
                         bought: finite(r["bought"]))
        }, orders: json["orders"].array.compactMap { r in
            guard let id = text(r, "id") else { return nil }
            return .init(id: id, orderID: text(r, "order_id") ?? id, date: r["date"].string, status: r["status"].string,
                         lines: r["lines"].array.map {
                             .init(item: input($0), category: $0["category"].string, packSize: text($0, "size") ?? text($0, "pack_size"))
                         })
        }.sorted { $0.date > $1.date }, suggestions: json["suggestions"].array.filter { !$0["name"].string.isEmpty }.map {
            .init(item: input($0), reason: $0["reason"].string)
        })
    }
}

/// Deliberately narrow: explicit list commands only, never food logging or questions.
enum GroceryParser {
    static func parse(_ text: String) -> [GroceryInput]? {
        let pattern = #"^(?:please\s+)?(?:add|put)\s+(.+?)\s+(?:to|on)\s+(?:my|the)\s+(?:shopping\s+)?list[.!]?$"#
        guard !text.contains("?"), let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return items(String(text[range]))
    }
    static func items(_ text: String) -> [GroceryInput]? {
        let pieces = text.replacingOccurrences(of: #"\s+and\s+"#, with: ",", options: [.regularExpression, .caseInsensitive])
            .split(separator: ",", omittingEmptySubsequences: false)
        let items = pieces.compactMap { part -> GroceryInput? in
            let words = part.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
            guard !words.isEmpty else { return nil }
            var item = GroceryInput(name: words.joined(separator: " "))
            if let number = Double(words[0]) {
                var rest = Array(words.dropFirst()); item.quantity = number
                let units: Set<String> = ["each", "g", "kg", "ml", "l", "lb", "lbs", "oz", "bottle", "bag", "can", "carton", "bottles", "bags", "cans", "cartons"]
                if let first = rest.first, units.contains(first.lowercased()) { item.unit = rest.removeFirst() }
                item.name = rest.joined(separator: " ")
            }
            return try? item.validated()
        }
        return !items.isEmpty && items.count == pieces.count && items.count <= 30 ? items : nil
    }
}
