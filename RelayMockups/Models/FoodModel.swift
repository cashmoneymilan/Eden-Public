import Foundation
import Observation

enum Meal: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, snack, dinner
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Diary heading: "Snacks" reads better than "Snack" over a list.
    var heading: String { self == .snack ? "Snacks" : title }
    /// Diary order: Breakfast, Lunch, Dinner, Snacks.
    static let diaryOrder: [Meal] = [.breakfast, .lunch, .dinner, .snack]
    var symbol: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .snack: return "cup.and.saucer"
        case .dinner: return "moon"
        }
    }
    /// The meal a log belongs to by time of day.
    nonisolated static func at(_ date: Date, calendar: Calendar = .current) -> Meal {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        switch h {
        case ..<10.5: return .breakfast
        case ..<15: return .lunch
        case ..<17.5: return .snack
        case ..<22: return .dinner
        default: return .snack
        }
    }
}

enum FoodSource: String, Codable {
    case library, estimate, barcode, photo, label, search
    var badge: (BadgeKind, String) {
        switch self {
        case .library: return (.library, "Sample library")
        case .estimate: return (.estimate, "Estimate")
        case .barcode: return (.barcode, "Barcode")
        case .photo: return (.estimate, "Photo estimate")
        case .label: return (.verified, "Nutrition label")
        case .search: return (.library, "Database")
        }
    }
}

struct FoodItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var foodID: String?          // FoodLibrary id, nil for free-form
    var name: String
    var qty: Double              // in the food's base unit
    var amount: String           // human text, e.g. "2 large eggs"
    var kcal: Double, protein: Double, carbs: Double, fat: Double
    var fibre: Double? = nil
    var sodium: Double? = nil
    var source: FoodSource = .library
    var capture: CapturedFood? = nil
    var estimateConfidence: String? = nil
    /// Where web-looked-up numbers came from (kept in the saved food's evidence).
    var sourceURL: String? = nil

    /// Builds an item from the library, scaling macros by quantity.
    nonisolated init(_ def: FoodDef, qty: Double, source: FoodSource? = nil) {
        foodID = def.id
        capture = def.capture
        name = def.name
        self.qty = qty
        amount = def.amountText(qty)
        kcal = def.kcal * qty; protein = def.protein * qty; carbs = def.carbs * qty; fat = def.fat * qty
        fibre = def.fibre.map { $0 * qty }; sodium = def.sodium.map { $0 * qty }
        self.source = source ?? (def.estimate ? .estimate : .library)
    }

    nonisolated init(name: String, amount: String, kcal: Double, protein: Double, carbs: Double, fat: Double, source: FoodSource) {
        foodID = nil; self.name = name; qty = 1; self.amount = amount
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat; self.source = source
    }

    /// The base unit, never inferred from a free-form serving description.
    var proposalQuantityUnit: String {
        if let foodID, let def = FoodLibrary.food(foodID) { return def.unit }
        if let capture, !capture.unit.isEmpty { return capture.unit }
        return "×"
    }

    /// Same food at a new quantity.
    func with(qty: Double) -> FoodItem {
        if let capture, var n = try? capture.item(quantity: qty, source: source) {
            n.id = id; return n
        }
        guard let id = foodID, let def = FoodLibrary.food(id) else { return self }
        var n = FoodItem(def, qty: qty, source: source); n.id = self.id
        return n
    }
}

struct Macros: Equatable {
    var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0
    var fibre: Double? = nil
    var sodium: Double? = nil
    static var empty: Macros { Macros(fibre: 0, sodium: 0) }
    static func + (a: Macros, b: Macros) -> Macros {
        Macros(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat, fibre: a.fibre.flatMap { x in b.fibre.map { x + $0 } }, sodium: a.sodium.flatMap { x in b.sodium.map { x + $0 } })
    }
}

extension Array where Element == FoodItem {
    var macros: Macros { reduce(Macros.empty) { $0 + Macros(kcal: $1.kcal, protein: $1.protein, carbs: $1.carbs, fat: $1.fat, fibre: $1.fibre, sodium: $1.sodium) } }
    /// Normalised key for the trust ladder: sorted "food:qty" pairs. Same foods and amounts → same key.
    var trustKey: String {
        map { "\($0.foodID ?? $0.name.lowercased()):\(FoodDef.fmt($0.qty))" }.sorted().joined(separator: "|")
    }
    /// "Eggs, sourdough toast and butter"
    var summary: String {
        // Short names: "White rice, cooked" reads as "White rice" in a title.
        let names = map { String($0.name.split(separator: ",").first ?? Substring($0.name)) }
        guard let first = names.first else { return "" }
        if names.count == 1 { return first }
        let rest = names.dropFirst().map { $0.lowercased() }
        return ([first] + rest.dropLast()).joined(separator: ", ") + " and " + rest.last!
    }
}

/// A logged meal (one approval = one entry).
struct FoodEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var day: DayKey
    var meal: Meal
    var time: Date
    var items: [FoodItem]
    var heard: String?           // what was said or typed
    var title: String?           // e.g. "The usual eggs and toast"
    var macros: Macros { items.macros }
    var key: String { items.trustKey }
    var displayTitle: String { title ?? items.summary }
}

/// A meal the user has named and repeats ("the usual eggs and toast").
struct SavedMeal: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var items: [FoodItem]
    var key: String { items.trustKey }
}

/// Targets that started on a day.
struct TargetChange: Codable, Hashable {
    var from: DayKey
    var targets: FoodModel.Targets
}

/// One Monday check-in: what it found and what was decided.
struct CheckInRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var day: DayKey               // the Monday it was done
    var weekTitle: String         // "Sep 28 – Oct 4"
    var completeDays: Int
    var avgIntake: Double
    var trendChange: Double       // lb over the week (7-day average)
    var expenditure: Double
    var oldKcal: Double
    var newKcal: Double
    var accepted: Bool
    var reason: String? = nil
}

/// Food diary, targets, recents and the trust ladder.
@Observable
final class FoodModel {
    struct Targets: Codable, Hashable {
        var kcal = 2000.0
        var protein = 190.0
        var proteinFloor = 180.0
        var carbs = 200.0
        var fat = 70.0
        // Live workbook targets can omit macros. Nil preserves existing saved numeric targets.
        var carbsSpecified: Bool? = nil
        var fatSpecified: Bool? = nil
        var schedule: TargetSchedule? = nil
    }

    var entries: [FoodEntry] = []
    var targets = Targets()
    var targetsSource: String? = nil
    var effectiveDate: DayKey? = nil
    /// Approvals per normalised key. ≥ `trustThreshold` → countdown auto-save.
    var trust: [String: Int] = [:]
    var savedMeals: [SavedMeal] = []
    /// Monday food check-ins that were done, by the Monday's day key ("accepted", "kept" or "dismissed").
    var weeklyCheckIns: [DayKey: String] = [:]
    /// What each check-in found and proposed, newest last.
    var checkInRecords: [CheckInRecord] = []
    /// Targets over time, so past days keep the targets they were logged against.
    var targetHistory: [TargetChange] = []
    /// Weekly weight goal in lb (negative = lose). A sample goal; the real one comes from the user's plan.
    var goalRate: Double = -0.75

    static let trustThreshold = 5

    // MARK: Reading

    @ObservationIgnored private let diary = DerivedValue<[DayKey: [FoodEntry]]>()
    @ObservationIgnored private let dayTotals = DerivedValue<[DayKey: Macros]>()
    private var entriesByDay: [DayKey: [FoodEntry]] {
        diary.read { Dictionary(grouping: entries, by: \.day).mapValues { $0.sorted { $0.time < $1.time } } }
    }
    func entries(on day: DayKey) -> [FoodEntry] { entriesByDay[day] ?? [] }
    func entries(on day: DayKey, meal: Meal) -> [FoodEntry] { entries(on: day).filter { $0.meal == meal } }
    func totals(on day: DayKey) -> Macros {
        dayTotals.read { entriesByDay.mapValues { $0.reduce(Macros.empty) { $0 + $1.macros } } }[day] ?? .empty
    }
    func isTrusted(_ key: String) -> Bool { (trust[key] ?? 0) >= Self.trustThreshold }
    func approvals(_ key: String) -> Int { trust[key] ?? 0 }

    /// Distinct recent meals, newest first (for "Again" rows and search).
    func recents(limit: Int = 6) -> [FoodEntry] {
        var seen = Set<String>(); var out: [FoodEntry] = []
        for e in entries.sorted(by: { $0.time > $1.time }) where !seen.contains(e.key) {
            seen.insert(e.key); out.append(e)
            if out.count == limit { break }
        }
        return out
    }

    /// Foods by how often they were logged.
    func frequentFoods(limit: Int = 10) -> [(FoodDef, Int)] {
        var counts: [String: Int] = [:]
        for e in entries { for i in e.items { if let id = i.foodID { counts[id, default: 0] += 1 } } }
        return counts.sorted { $0.value > $1.value }.prefix(limit).compactMap { kv in FoodLibrary.food(kv.key).map { ($0, kv.value) } }
    }

    /// The saved meal that best covers the foods mentioned (for "the usual …").
    func usual(covering foodIDs: Set<String>) -> SavedMeal? {
        let candidates = savedMeals.filter { meal in foodIDs.isSubset(of: Set(meal.items.compactMap(\.foodID))) }
        return candidates.max { approvals($0.key) < approvals($1.key) }
    }

    /// The targets that applied on a day (today's if nothing changed).
    func targets(on day: DayKey) -> Targets {
        targetHistory.last { $0.from <= day }?.targets ?? targets
    }

    func targets(for day: DayKey, trained: @autoclosure () -> Bool) -> Targets {
        let base = targets(on: day)
        guard let schedule = base.schedule, let variant = schedule.variants[schedule.key(for: day, trained: schedule.mode == .training_rest && trained())] else { return base }
        return variant.applying(to: base)
    }

    /// The last amount logged of a food (for one-tap add), or nil.
    func lastItem(of foodID: String) -> FoodItem? {
        entries.sorted { $0.time > $1.time }.lazy.compactMap { $0.items.first { $0.foodID == foodID } }.first
    }

    /// Foods ranked by frequency with a recency boost: each log counts 1 plus up to 1 more if it was this week.
    func rankedFoods(asOf now: Date, limit: Int = 12) -> [(food: FoodDef, count: Int, last: FoodItem)] {
        var score: [String: Double] = [:], count: [String: Int] = [:], last: [String: (Date, FoodItem)] = [:]
        for e in entries {
            let age = max(0, now.timeIntervalSince(e.time) / 86_400)
            for i in e.items {
                guard let id = i.foodID else { continue }
                score[id, default: 0] += 1 + exp(-age / 7)
                count[id, default: 0] += 1
                if (last[id]?.0 ?? .distantPast) < e.time { last[id] = (e.time, i) }
            }
        }
        return score.sorted { $0.value > $1.value }.prefix(limit).compactMap { kv in
            guard let def = FoodLibrary.food(kv.key), let l = last[kv.key] else { return nil }
            return (def, count[kv.key] ?? 0, l.1)
        }
    }

    /// Search boost per food id (how often it's logged).
    var frequency: [String: Double] {
        var out: [String: Double] = [:]
        for e in entries { for i in e.items { if let id = i.foodID { out[id, default: 0] += 1 } } }
        return out
    }

    /// A day counts for the weekly check-in when breakfast, lunch and dinner are logged.
    func isComplete(_ day: DayKey) -> Bool {
        let meals = Set(entries(on: day).map(\.meal))
        return meals.isSuperset(of: [.breakfast, .lunch, .dinner])
    }

    /// Saved meals, most-approved first.
    var savedMealsRanked: [SavedMeal] { savedMeals.sorted { approvals($0.key) > approvals($1.key) } }

    // MARK: Writing

    @discardableResult
    func saveMeal(name: String, items: [FoodItem]) -> SavedMeal {
        let m = SavedMeal(name: name, items: items.map { var c = $0; c.id = UUID(); return c })
        savedMeals.removeAll { $0.key == m.key }
        savedMeals.append(m)
        return m
    }
    func removeSavedMeal(_ id: UUID) { savedMeals.removeAll { $0.id == id } }

    /// Sets new targets from a day on. Returns an undo.
    func applyTargets(_ new: Targets, from day: DayKey) -> () -> Void {
        let before = (targets, targetHistory)
        if targetHistory.isEmpty { targetHistory.append(TargetChange(from: "0000-00-00", targets: targets)) }
        targetHistory.removeAll { $0.from == day }
        targetHistory.append(TargetChange(from: day, targets: new))
        targets = new
        return { [weak self] in self?.targets = before.0; self?.targetHistory = before.1 }
    }

    @discardableResult
    func add(_ entry: FoodEntry) -> FoodEntry {
        entries.append(entry)
        return entry
    }
    func remove(_ id: UUID) { entries.removeAll { $0.id == id } }
    func update(_ entry: FoodEntry) {
        if let i = entries.firstIndex(where: { $0.id == entry.id }) { entries[i] = entry }
    }
    /// Counts one approval toward the trust ladder.
    func recordApproval(_ key: String) { trust[key, default: 0] += 1 }
    func undoApproval(_ key: String) { if let n = trust[key], n > 0 { trust[key] = n - 1 } }

    // MARK: Persistence

    struct Data: Codable {
        var entries: [FoodEntry]
        var targets: Targets
        var trust: [String: Int]
        var savedMeals: [SavedMeal]
        var weeklyCheckIns: [DayKey: String]
        // Optional so files saved before these existed still load.
        var checkInRecords: [CheckInRecord]?
        var targetHistory: [TargetChange]?
        var goalRate: Double?
        var targetsSource: String? = nil
        var effectiveDate: DayKey? = nil
    }
    var data: Data {
        Data(entries: entries, targets: targets, trust: trust, savedMeals: savedMeals, weeklyCheckIns: weeklyCheckIns,
             checkInRecords: checkInRecords, targetHistory: targetHistory, goalRate: goalRate, targetsSource: targetsSource, effectiveDate: effectiveDate)
    }
    func load(_ d: Data) {
        targetsSource = d.targetsSource; effectiveDate = d.effectiveDate
        entries = d.entries; targets = d.targets; trust = d.trust; savedMeals = d.savedMeals; weeklyCheckIns = d.weeklyCheckIns
        checkInRecords = d.checkInRecords ?? []; targetHistory = d.targetHistory ?? []; goalRate = d.goalRate ?? -0.75
    }
}

// MARK: Seed

extension FoodModel {
    /// The usual breakfast, seeded at 5 approvals so the countdown auto-save is demoable on day one.
    static var usualBreakfast: [FoodItem] {
        [FoodItem(FoodLibrary.food("egg")!, qty: 3), FoodItem(FoodLibrary.food("sourdough")!, qty: 2), FoodItem(FoodLibrary.food("butter")!, qty: 1)]
    }

    /// Two believable weeks of meals ending today. Today only has the meals whose time has passed.
    func seed(clock: Clock) {
        func item(_ id: String, _ q: Double? = nil) -> FoodItem {
            let d = FoodLibrary.food(id)!
            return FoodItem(d, qty: q ?? d.defaultQty)
        }
        let breakfasts: [[FoodItem]] = [
            Self.usualBreakfast,
            [item("oikos"), item("blueberries"), item("latte")],
            Self.usualBreakfast,
            [item("oats"), item("whey"), item("banana")],
            [item("greekyogurt"), item("granola", 0.5), item("strawberries")],
        ]
        let lunches: [[FoodItem]] = [
            [item("chipotlebowl")],
            [item("chicken", 200), item("rice"), item("broccoli")],
            [item("turkeysandwich"), item("apple")],
            [item("tuna"), item("rice"), item("greens")],
        ]
        let snacks: [[FoodItem]] = [
            [item("corepower")],
            [item("proteinbar"), item("banana")],
            [item("cottagecheese", 1), item("blueberries")],
            [item("corepower"), item("almonds")],
        ]
        let dinners: [[FoodItem]] = [
            [item("salmondinner")],
            [item("steak", 220), item("potato"), item("greens")],
            [item("chicken", 220), item("pasta", 1.5), item("spinach")],
            [item("groundbeef", 170), item("rice"), item("broccoli")],
            [item("shrimp", 180), item("rice"), item("greens")],
        ]
        var out: [FoodEntry] = []
        for offset in -13...0 {
            let d = clock.day(offset)
            let key = Clock.key(d)
            let i = Noise.dayIndex(d)
            func time(_ h: Int, _ m: Int) -> Date {
                let jitter = Int(Noise.rand(i, Double(h)) * 18)
                return Calendar.current.date(byAdding: .minute, value: m + jitter, to: clock.calendar.date(bySettingHour: h, minute: 0, second: 0, of: d)!)!
            }
            let plan: [(Meal, Date, [FoodItem])] = [
                (.breakfast, time(7, 55), breakfasts[abs(i) % breakfasts.count]),
                (.lunch, time(12, 40), lunches[abs(i + 1) % lunches.count]),
                (.snack, time(16, 5), snacks[abs(i + 2) % snacks.count]),
                (.dinner, time(19, 30), dinners[abs(i + 3) % dinners.count]),
            ]
            for (meal, t, items) in plan {
                // A couple of lighter days: no snack, and one day with dinner never logged.
                if meal == .snack && (offset == -3 || offset == -9) { continue }
                if meal == .dinner && offset == -5 { continue }
                if offset == 0 && t > clock.real { continue }
                let isUsual = items.trustKey == Self.usualBreakfast.trustKey
                out.append(FoodEntry(day: key, meal: meal, time: t, items: items.map { var c = $0; c.id = UUID(); return c },
                                     heard: nil, title: isUsual ? "The usual eggs and toast" : nil))
            }
        }
        entries = out
        targets = Targets()
        let usual = SavedMeal(name: "The usual eggs and toast", items: Self.usualBreakfast)
        savedMeals = [usual]
        trust = [usual.key: Self.trustThreshold]
        for e in out where e.title == nil { trust[e.key, default: 0] = min(3, trust[e.key, default: 0] + 1) }
        weeklyCheckIns = [:]
        checkInRecords = []
        targetHistory = []
        goalRate = -0.75
        // Two more saved meals so Search has something to show beside the usual breakfast.
        savedMeals.append(SavedMeal(name: "Chicken, rice and broccoli", items: [item("chicken", 200), item("rice"), item("broccoli")]))
        savedMeals.append(SavedMeal(name: "Shake and almonds", items: [item("corepower"), item("almonds")]))
    }
}
