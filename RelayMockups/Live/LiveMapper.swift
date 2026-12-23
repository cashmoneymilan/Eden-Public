import Foundation
import CryptoKit
import os

struct LiveExtras: Codable {
    var routines: JSONValue? = nil
    var care: JSONValue? = nil
    var foods: [JSONValue]? = nil
    var targets: JSONValue? = nil

    mutating func merge(_ fresh: LiveExtras) {
        if let targets = fresh.targets { self.targets = targets }
        if let routines = fresh.routines, routines["available"] != .bool(false) || self.routines == nil { self.routines = routines }
        if let care = fresh.care, care["available"] != .bool(false) || self.care == nil { self.care = care }
    }
}

nonisolated enum LiveMapper {
    static var calendar: Calendar { PersonZone.calendar }

    @MainActor static func fetchExtras(_ live: LiveStore) async -> LiveExtras {
        let routines = try? await live.foodRead("/api/training/routines")
        let care = try? await live.foodRead("/api/care")
        let targets = try? await live.foodRead("/api/targets/history")
        return LiveExtras(routines: routines, care: care, targets: targets)
    }

    /// Map value snapshots only. A local edit during the pass invalidates its input
    /// synchronously, so publication cannot roll back a diary edit, draft or Undo.
    @discardableResult @MainActor static func apply(_ live: LiveStore, to store: AppStore) async -> Bool {
        await live.awaitCachedSnapshots()
        let owner = live.account
        let signedIn = live.signedIn
        while !Task.isCancelled {
            let input = DerivedValue<Mapping>()
            let original = input.read { Mapping(live.cache, store, steps: store.healthSteps.days) }
            let mapped = await Task.detached(priority: .userInitiated) {
                var result = original
                result.map()
                return result
            }.value
            guard live.account == owner, live.signedIn == signedIn else { return false }
            if input.isValid {
                mapped.publish(to: store)
                return true
            }
        }
        return false
    }

    // Synchronous fixture entry point uses the same transformation.
    @MainActor static func apply(_ cache: ServiceCache, to store: AppStore, steps: [DayKey: Int] = [:]) {
        var mapped = Mapping(cache, store, steps: steps)
        mapped.map()
        mapped.publish(to: store)
    }

    /// Preserve first-match precedence even if a server ID and a request ID match different rows.
    nonisolated struct RecordIndex<Row> {
        private let rows: [Row]
        private var server: [String: Int] = [:]
        private var request: [String: Int] = [:]

        init(_ rows: [Row], serverID: (Row) -> String?, requestID: (Row) -> String?) {
            self.rows = rows
            for i in rows.indices.reversed() {
                if let key = serverID(rows[i]) { server[key] = i }
                if let key = requestID(rows[i]) { request[key] = i }
            }
        }
        func first(serverID: String?, requestID: String?) -> Row? {
            let i = min(serverID.flatMap { server[$0] } ?? rows.count, requestID.flatMap { request[$0] } ?? rows.count)
            return i < rows.count ? rows[i] : nil
        }
    }

    nonisolated struct Care {
        var goals: [Goal]
        var goalValues: [GoalValueCheck]
        var peptides: [PeptidePlan]
        var commandments: [String]
        var planItemIDs: [String?]
        var done: [DayKey: Set<Int>]
        var supplements: [Supplement]
        var doses: [SupplementDose]
        var checkIns: [CheckIn]
        var journal: [JournalEntry]
        var vials: [PeptideVial]
        var peptideDoses: [PeptideDose]

        @MainActor init(_ model: CareModel) {
            goals = model.goals
            goalValues = model.goalValues
            peptides = model.peptides
            commandments = model.commandments
            planItemIDs = model.planItemIDs
            done = model.done
            supplements = model.supplements
            doses = model.doses
            checkIns = model.checkIns
            journal = model.journal
            vials = model.vials
            peptideDoses = model.peptideDoses
        }
        @MainActor func publish(to model: CareModel) {
            model.goals = goals
            model.goalValues = goalValues
            model.peptides = peptides
            model.commandments = commandments
            model.planItemIDs = planItemIDs
            model.done = done
            model.supplements = supplements
            model.doses = doses
            model.checkIns = checkIns
            model.journal = journal
            model.vials = vials
            model.peptideDoses = peptideDoses
        }
    }

    private nonisolated struct Mapping {
        let cache: ServiceCache
        var extras: LiveExtras
        let now: Date
        let steps: [DayKey: Int]
        let healthWeights: [DayKey: (at: Date, lb: Double)]
        let doseCalculator: Bool
        var care: Care
        var entries: [FoodEntry]
        var targets: FoodModel.Targets
        var targetsSource: String?
        var effectiveDate: String?
        var groceries: GroceryModel
        var weighIns: [WeighIn]
        var importedWeights: [DayKey: WeighIn]?
        var days: [BodyDay]
        var history: [Workout]
        var routines: [Routine] = []
        let includeLiveAliases: Bool
        var catalog: LiveCatalog.Mapped?

        @MainActor init(_ cache: ServiceCache, _ store: AppStore, steps: [DayKey: Int]) {
            self.cache = cache
            self.steps = steps
            extras = store.liveExtras
            now = store.clock.now
            healthWeights = store.healthSteps.weights
            doseCalculator = store.settings.doseCalculator
            includeLiveAliases = Variant.current.usesLiveData
            care = Care(store.care)
            entries = store.food.entries
            targets = store.food.targets
            targetsSource = store.food.targetsSource
            effectiveDate = store.food.effectiveDate
            groceries = store.groceries
            weighIns = store.body.weighIns
            importedWeights = store.body.importedWeights
            days = store.body.days
            history = store.training.history
        }

        @MainActor func publish(to store: AppStore) {
            if let catalog { store.liveExtras.foods = extras.foods; LiveCatalog.registerMapped(catalog) }
            if case .array = cache.workspace["records"]["intakes"] { store.food.entries = entries }
            if cache.groceries != nil { store.groceries = groceries }
            if cache.workspace["summary"]["targets"] != .null {
                store.food.targets = targets
                store.food.targetsSource = targetsSource
                store.food.effectiveDate = effectiveDate
            }
            if cache.body != nil {
                store.body.weighIns = weighIns
                store.body.importedWeights = importedWeights
            }
            if case .array = cache.training?["records"] { store.training.history = history }
            store.training.routines = routines
            care.publish(to: store.care)
            if case .array = cache.trends?["whoop"]["days"] { store.body.setChronologicalDays(days) }
        }

        mutating func map() {
            if case .array(let foods) = cache.workspace["records"]["foods"] {
                extras.foods = foods
                catalog = LiveCatalog.Mapped(foods, includeLiveAliases: includeLiveAliases)
            }
            if case .array(let rows) = cache.workspace["records"]["intakes"] {
                entries = foodEntries(rows, records: cache.workspace["records"])
                    + entries.filter { $0.serverID == nil && $0.requestID != nil }
            }
            if let json = cache.groceries {
                let old = Dictionary(groceries.shopping.map { ($0.serverID, $0) }, uniquingKeysWith: { first, _ in first })
                let oldPantry = Dictionary(groceries.pantry.map { ($0.serverID, $0) }, uniquingKeysWith: { first, _ in first })
                var mapped = LiveMapper.groceries(json)
                for i in mapped.shopping.indices {
                    if let prior = old[mapped.shopping[i].serverID] {
                        mapped.shopping[i].id = prior.id
                        mapped.shopping[i].requestID = prior.requestID
                        mapped.shopping[i].boughtDay = prior.boughtDay
                    }
                }
                for i in mapped.pantry.indices {
                    if let prior = oldPantry[mapped.pantry[i].serverID] {
                        mapped.pantry[i].id = prior.id
                        mapped.pantry[i].requestID = prior.requestID
                    }
                }
                groceries = mapped
            }
            let targets = cache.workspace["summary"]["targets"]
            if targets != .null { self.targets.schedule = TargetSchedule.decode(targets["schedule"]) }
            if let value = finite(targets["kcal"]) { self.targets.kcal = value }
            if let value = finite(targets["protein_g"]) { self.targets.protein = value }
            if let value = finite(targets["protein_floor_g"]) { self.targets.proteinFloor = value }
            if targets != .null {
                targetsSource = LiveCatalog.text(targets["source"])
                effectiveDate = LiveCatalog.text(targets["effective_date"])
                // Missing optional macros have no server target; don't carry a voided app target forward.
                self.targets.carbs = finite(targets["carbs_g"]) ?? 0
                self.targets.fat = finite(targets["fat_g"]) ?? 0
                self.targets.carbsSpecified = finite(targets["carbs_g"]) == nil ? false : nil
                self.targets.fatSpecified = finite(targets["fat_g"]) == nil ? false : nil
            }
            if let body = cache.body, body["appWeighIns"]["status"].string != "unavailable",
               case .array(let rows) = body["appWeighIns"]["records"] {
                let requests = Set(rows.compactMap { LiveCatalog.text($0["request_id"]) })
                let local = self.weighIns
                let index = RecordIndex(local, serverID: \.serverID, requestID: \.requestID)
                self.weighIns = LiveMapper.weighIns(rows).map { entry in
                    var entry = entry
                    if let existing = index.first(serverID: entry.serverID, requestID: entry.requestID) { entry.id = existing.id }
                    return entry
                } + local.filter { $0.serverID == nil && ($0.requestID == nil || !requests.contains($0.requestID!)) }
            }
            if let body = cache.body {
                importedWeights = LiveMapper.importedWeights(body, healthWeights: healthWeights)
            }
            if let training = cache.training, case .array(let rows) = training["records"] {
                self.history = workouts(rows)
                    + self.history.filter { $0.serverID == nil && $0.requestID != nil }
            }
            // An empty saved-routines list (common: none saved yet) falls back to routines read from his workouts.
            if let routines = extras.routines, routines["available"] != .bool(false),
               case .array(let rows) = routines["records"],
               rows.contains(where: { $0["state"].string != "void" && !$0["archived"].bool }) {
                self.routines = rows.filter { $0["state"].string != "void" && !$0["archived"].bool }.map {
                    Routine(id: id("routine", $0["id"].string), name: $0["name"].string,
                            exercises: templates(exercises($0)))
                }
            } else {
                let cutoff = calendar.date(byAdding: .day, value: -56, to: now)!
                var seen = Set<String>()
                self.routines = self.history.sorted { $0.start > $1.start }.compactMap {
                    guard $0.start >= cutoff, $0.start <= now, seen.insert($0.name).inserted else { return nil }
                    return Routine(id: id("routine", $0.name), name: $0.name, exercises: templates($0.exercises))
                }
            }
            if let care = extras.care { applyCare(care, context: cache.context, to: &self.care) }
            if case .array(let rows) = cache.workspace["records"]["supplements"] {
                care.doses = rows.filter { $0["state"].string != "void" && $0["consumed"].bool }.compactMap { row in
                    guard let time = time(row), let product = LiveCatalog.text(row["product_id"]) else { return nil }
                    // A dose saved without an amount is still a dose taken; show it with no amount rather than drop it.
                    let dose = finite(row["quantity"]).map { "\(FoodDef.fmt($0)) \(row["unit"].string)" } ?? ""
                    return SupplementDose(id: id("dose", row["id"].string), serverID: LiveCatalog.text(row["id"]),
                        revision: integer(row["revision"]), requestID: LiveCatalog.text(row["request_id"]),
                        supplementID: product, day: row["date"].string, time: time,
                        dose: dose.trimmingCharacters(in: .whitespaces))
                } + care.doses.filter { $0.serverID == nil && $0.requestID != nil }
            }
            applyPeptides(cache.workspace["records"], to: &self.care, doseCalculator: doseCalculator)
            if let trends = cache.trends, case .array(let rows) = trends["whoop"]["days"] {
                let knownSteps = Dictionary(days.map { ($0.day, $0.steps) }, uniquingKeysWith: { first, _ in first })
                var rawStrain: [DayKey: Double] = [:]
                for r in cache.health["sources"]["whoop"]["records"].array {
                    if let v = finite(r["cycle"]["strain"]), (0...21).contains(v) { rawStrain[r["date"].string] = v }
                }
                days = bodyDays(rows, body: cache.body ?? .null, steps: knownSteps.merging(steps) { _, new in new },
                                            rawStrain: rawStrain, whoopRecords: cache.health["sources"]["whoop"]["records"].array, healthWeights: healthWeights)
            }
        }
    }

    static func weighIns(_ rows: [JSONValue]) -> [WeighIn] {
        rows.filter { $0["state"].string != "void" }.compactMap { row in
            guard let serverID = LiveCatalog.text(row["id"]), let time = date(row["measuredAt"].string),
                  let weight = finite(row["pounds"]), (50...700).contains(weight) else { return nil }
            return WeighIn(id: id("weigh-in", serverID), serverID: serverID, revision: integer(row["revision"]),
                requestID: LiveCatalog.text(row["request_id"]), day: JSONValue.personDay(time), time: time, weight: weight)
        }
    }

    /// Untimed Daily Log first; timed scale/Health readings can replace it. App ties win later.
    static func importedWeights(_ body: JSONValue, healthWeights: [DayKey: (at: Date, lb: Double)] = [:]) -> [DayKey: WeighIn] {
        var weights: [DayKey: WeighIn] = [:]
        for row in body["dailyLog"]["records"].array + body["scale"]["records"].array {
            guard row["state"].string != "void", let weight = finite(row["pounds"]), weight > 0,
                  let instant = date(row["measuredAt"].string) ?? date(row["date"].string) else { continue }
            let key = JSONValue.personDay(instant)
            if weights[key] == nil || weights[key]!.time <= instant {
                weights[key] = WeighIn(day: key, time: instant, weight: weight)
            }
        }
        for (key, weight) in healthWeights where weights[key] == nil || weights[key]!.time < weight.at {
            weights[key] = WeighIn(day: key, time: weight.at, weight: weight.lb)
        }
        return weights
    }

    static func foodEntries(_ rows: [JSONValue], records: JSONValue) -> [FoodEntry] {
        // Historical intakes can still refer to an earlier catalog revision.
        func index(_ key: String) -> [String: JSONValue] {
            Dictionary(records[key].array.map { ($0["id"].string, $0) }, uniquingKeysWith: { first, _ in first })
        }
        let foods = index("foods"), batches = index("batches")
        func estimatedIDs(_ key: String) -> Set<String> {
            Set(records[key].array.filter { $0["verification_status"].string == "estimate" }.map { $0["id"].string })
        }
        let estimatedFoods = estimatedIDs("foods"), estimatedBatches = estimatedIDs("batches")
        return SourceRules.activeCatalog(rows).filter { $0["consumed"] != .bool(false) }.compactMap { row in
            guard let time = time(row), let serverID = LiveCatalog.text(row["id"]) else { return nil }
            let components = row["components"].array
            let estimate = row["verification_status"].string == "estimate" || components.contains { component in
                (component["kind"].string == "batches" ? estimatedBatches : estimatedFoods).contains(component["id"].string)
            }
            var items = components.compactMap { component -> FoodItem? in
                let batch = component["kind"].string == "batches"
                guard batch || component["kind"].string == "foods",
                      let record = (batch ? batches : foods)[component["id"].string],
                      let def = LiveCatalog.food(record, batch: batch),
                      (component["unit"].string.isEmpty && def.unit == "g") || component["unit"].string == def.unit,
                      let grams = finite(component["quantity"]) ?? finite(component["grams"]), grams > 0 else { return nil }
                let source: FoodSource = estimate || def.estimate ? .estimate
                    : record["provider"].string == "label" ? .label : record["provider"].string == "off" ? .barcode : .library
                return FoodItem(def, qty: grams, source: source)
            }
            if items.count != components.count || items.isEmpty {
                // Intake nutrients are the entire meal: don't add them to partially resolved components.
                guard let macros = LiveCatalog.macros(row["nutrients"]) else { return nil }
                items = [FoodItem(name: LiveCatalog.text(row["evidence"]) ?? "Logged food", amount: "",
                    kcal: macros.kcal, protein: macros.protein, carbs: macros.carbs, fat: macros.fat,
                    source: estimate ? .estimate : .library)]
            }
            if components.isEmpty || items.count != components.count || items.first?.foodID == nil {
                items[0].fibre = finite(row["nutrients"]["fibre_g"])
                items[0].sodium = finite(row["nutrients"]["sodium_mg"])
            }
            for index in items.indices { items[index].id = id(serverID, "item-\(index)") }
            return FoodEntry(id: id("intake", serverID), serverID: serverID, revision: integer(row["revision"]),
                requestID: LiveCatalog.text(row["request_id"]), day: row["date"].string,
                meal: Meal.at(time, calendar: calendar), time: time, items: items, heard: LiveCatalog.text(row["evidence"]), title: nil)
        }
    }

    static func workouts(_ rows: [JSONValue]) -> [Workout] {
        rows.filter { $0["state"].string != "void" }.compactMap {
            guard let start = date($0["started_local"].string), let duration = finite($0["duration_seconds"]),
                  let serverID = LiveCatalog.text($0["id"]) else { return nil }
            return Workout(id: id("workout", serverID), serverID: serverID, revision: integer($0["revision"]),
                requestID: LiveCatalog.text($0["request_id"]), name: $0["name"].string, start: start,
                end: start.addingTimeInterval(duration), exercises: exercises($0))
        }
    }

    private static func exercises(_ row: JSONValue) -> [WorkoutExercise] {
        row["exercises"].array.enumerated().map { index, exercise in
            let sets = exercise["sets"].array
            return WorkoutExercise(id: id(row["id"].string, "exercise-\(index)"), name: exercise["name"].string,
                note: LiveCatalog.text(exercise["notes"]), sets: sets.enumerated().map { si, set in
                    WorkoutSet(id: id(row["id"].string, "set-\(index)-\(si)"),
                        weight: finite(set["weight"]).map { row["weight_unit"].string == "kg" ? $0 * 2.2046226218 : $0 },
                        reps: integer(set["reps"]) ?? 0, done: true, warmup: set["kind"].string == "warmup" || set["order"].string.uppercased() == "W")
                })
        }
    }

    private static func templates(_ exercises: [WorkoutExercise]) -> [ExerciseTemplate] {
        exercises.compactMap {
            guard let first = $0.workingSets.first else { return nil }
            return ExerciseTemplate(name: $0.name, note: $0.note, sets: $0.workingSets.count,
                                    reps: first.reps, weight: first.weight, warmup: $0.sets.contains { $0.warmup })
        }
    }

    @MainActor static func applyCare(_ care: JSONValue, context: JSONValue, to model: CareModel) {
        var snapshot = Care(model)
        applyCare(care, context: context, to: &snapshot)
        snapshot.publish(to: model)
    }

    private static func applyCare(_ care: JSONValue, context: JSONValue, to model: inout Care) {
        let confirmed = care["planItems"].array.filter { $0["state"].string == "confirmed" }
        let oldGoals = RecordIndex(model.goals, serverID: \.id, requestID: \.requestID)
        let oldValues = RecordIndex(model.goalValues, serverID: \.serverID, requestID: \.requestID)
        model.goals = confirmed.filter { ["habit", "target"].contains($0["kind"].string) }.compactMap(goal).map { row in
            var goal = row
            if let old = oldGoals.first(serverID: row.id, requestID: row.requestID) {
                goal.localID = old.localID; goal.historyIDs = old.historyIDs; goal.planPosition = old.planPosition
            }
            return goal
        }
        model.goalValues = care["habitChecks"].array.compactMap(goalValue).map { row in
            var value = row
            if let local = oldValues.first(serverID: row.serverID, requestID: row.requestID) { value.id = local.id }
            return value
        }
        model.peptides = confirmed.filter { $0["kind"].string == "peptide" }.compactMap(peptidePlan)
        var items = confirmed.filter { $0["kind"].string != "peptide" }
        for goal in model.goals.filter({ $0.planPosition != nil }).sorted(by: { $0.planPosition! < $1.planPosition! }) {
            if let i = items.firstIndex(where: { $0["id"].string == goal.id }) {
                let row = items.remove(at: i); items.insert(row, at: min(goal.planPosition!, items.count))
            }
        }
        let order = Dictionary(items.enumerated().map { ($0.element["id"].string, $0.offset) }, uniquingKeysWith: { first, _ in first })
        model.goals.sort { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
        var titles = items.map { $0["title"].string }, ids = items.map { LiveCatalog.text($0["id"]) }
        for row in care["plan"]["commandments"].array {
            let text = row["text"].string
            if !text.isEmpty, !titles.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) {
                titles.append(text); ids.append(nil)
            }
        }
        if titles.isEmpty {
            for row in care["plan"]["targets"].array {
                let label = row["label"].string, value = row["value"].display, unit = row["unit"].string
                guard !label.isEmpty else { continue }
                let text = [label, value == "—" ? "" : value, unit].filter { !$0.isEmpty }.joined(separator: " ")
                if !titles.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) { titles.append(text); ids.append(nil) }
            }
        }
        // Workbook commandments (no plan-item id) are ticked on this phone only: carry those ticks over by wording.
        var deviceTicks: [DayKey: Set<String>] = [:]
        for (day, set) in model.done {
            for i in set where model.planItemIDs.indices.contains(i) && model.planItemIDs[i] == nil && model.commandments.indices.contains(i) {
                deviceTicks[day, default: []].insert(model.commandments[i].lowercased())
            }
        }
        model.commandments = titles; model.planItemIDs = ids
        model.done = [:]
        for (day, words) in deviceTicks {
            for (i, title) in titles.enumerated() where ids[i] == nil && words.contains(title.lowercased()) {
                model.done[day, default: []].insert(i)
            }
        }
        for check in care["habitChecks"].array where check["state"].string != "void" && check["status"].string == "done" {
            if let index = order[check["plan_item_id"].string], ids[index] != nil {
                model.done[check["date"].string, default: []].insert(index)
            }
        }
        var products = Set<String>()
        let inventoryByProduct = Dictionary(context["supplements"].array.map { ($0.array.first?.string, $0.array) }, uniquingKeysWith: { first, _ in first })
        model.supplements = items.filter { $0["kind"].string == "supplement" }.compactMap {
            guard let product = LiveCatalog.text($0["product_id"]), products.insert(product).inserted else { return nil }
            let inventory = inventoryByProduct[product] ?? []
            let name = inventory.count > 1 ? (LiveCatalog.text(inventory[1]) ?? $0["title"].string) : $0["title"].string
            let schedule = $0["schedule"]
            // Preserve the daily dose/time wording authored by LiveWriter's weekly schedule.
            let authored = LiveCommands.scheduleParts(schedule)
            return Supplement(id: product, name: name, dose: authored?.dose ?? Self.defaultDose(inventory),
                              timing: authored?.timing ?? scheduleText(schedule), aliases: SupplementNames.aliases(name: name, code: product),
                              serverID: LiveCatalog.text($0["id"]),
                              revision: integer($0["revision"]), requestID: LiveCatalog.text($0["request_id"]))
        }
        // Every product in his supplement inventory can be logged, whether or not it's in My Plan.
        for row in context["supplements"].array {
            let cells = row.array
            guard let product = cells.first.flatMap({ LiveCatalog.text($0) }), products.insert(product).inserted,
                  let name = cells.count > 1 ? LiveCatalog.text(cells[1]) : nil else { continue }
            model.supplements.append(Supplement(id: product, name: name, dose: Self.defaultDose(cells), timing: "",
                                                aliases: SupplementNames.aliases(name: name, code: product)))
        }
        model.checkIns = care["checkins"].array.filter { $0["state"].string != "void" && $0["kind"].string == "daily" }.compactMap {
            guard let time = time($0) else { return nil }
            let row = $0
            let scores: [CheckScore] = [CheckKind.energy, .mood, .soreness].compactMap { kind in
                guard let value = integer(row[kind.rawValue]), (1...5).contains(value) else { return nil }
                return CheckScore(kind: kind, value: value)
            }
            return CheckIn(id: id("checkin", row["id"].string), serverID: LiveCatalog.text(row["id"]),
                revision: integer(row["revision"]), requestID: LiveCatalog.text(row["request_id"]),
                day: row["date"].string, time: time, scores: scores, note: LiveCatalog.text(row["note"]))
        } + model.checkIns.filter { $0.serverID == nil && $0.requestID != nil }
        model.journal = care["journal"].array.filter { $0["state"].string != "void" }.compactMap {
            guard let date = date($0["date"].string) else { return nil }
            return JournalEntry(id: id("journal", $0["id"].string), serverID: LiveCatalog.text($0["id"]),
                revision: integer($0["revision"]), requestID: LiveCatalog.text($0["request_id"]), date: date, text: $0["body"].string)
        } + model.journal.filter { $0.serverID == nil && $0.requestID != nil }
    }

    private static func scheduleText(_ schedule: JSONValue) -> String {
        switch schedule["type"].string {
        case "daily": return "Every day"
        case "as_needed": return "When used"
        case "weekdays":
            let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            return schedule["days"].array.compactMap { integer($0) }.filter { (1...7).contains($0) }.map { names[$0 - 1] }.joined(separator: ", ")
        case "weekly_plan": return schedule["plan"].object.sorted { $0.key < $1.key }.map { $0.value.string }.joined(separator: " · ")
        default: return ""
        }
    }

    /// "1 capsule" from the inventory row's stock unit (ID, product, strength, unit, …), so "I took magnesium"
    /// doesn't need a dose question. Empty when the unit is unknown.
    static func defaultDose(_ cells: [JSONValue]) -> String {
        guard cells.count > 3, let unit = LiveCatalog.text(cells[3]), !unit.isEmpty, unit.count <= 20 else { return "" }
        return "1 \(unit)"
    }

    static func bodyDays(_ rows: [JSONValue], body: JSONValue, steps: [DayKey: Int], rawStrain: [DayKey: Double] = [:],
                         whoopRecords: [JSONValue] = [], healthWeights: [DayKey: (at: Date, lb: Double)] = [:]) -> [BodyDay] {
        var records: [DayKey: JSONValue] = [:]
        for record in whoopRecords where records[record["date"].string] == nil {
            records[record["date"].string] = record
        }
        var weights = importedWeights(body, healthWeights: healthWeights)
        // Sort ascending so the latest revision wins equal app times; app wins scale ties.
        for entry in weighIns(body["appWeighIns"]["records"].array).sorted(by: {
            $0.time == $1.time ? ($0.revision ?? 0) < ($1.revision ?? 0) : $0.time < $1.time
        }) where weights[entry.day] == nil || weights[entry.day]!.time <= entry.time {
            weights[entry.day] = entry
        }
        return rows.compactMap { row in
            let key = row["date"].string, stages = row["stages_min"]
            guard let day = date(key), let sleep = finite(row["sleep_hours"]),
                  let bed = date(row["sleep_start"].string), let wake = date(row["sleep_end"].string),
                  let deep = finite(stages["deep"]), let rem = finite(stages["rem"]),
                  let light = finite(stages["light"]), let awake = finite(stages["awake"]),
                  let hrv = finite(row["hrv"]), let rhr = finite(row["rhr"]),
                  let recovery = finite(row["recovery"]),
                  let strain = bounded(row["strain"], 0...21) ?? rawStrain[key].flatMap({ $0.isFinite && (0...21).contains($0) ? $0 : nil }) else { return nil }
            var result = BodyDay(day: key, date: day, weight: weights[key]?.weight, sleepHours: sleep, bedtime: bed, wake: wake,
                deep: deep / 60, rem: rem / 60, light: light / 60, awake: awake / 60,
                hrv: hrv, rhr: rhr, recovery: recovery, strain: strain, steps: steps[key] ?? 0)
            if let record = records[key] { applyWhoop(record, to: &result) }
            return result
        }.sorted { $0.day < $1.day }
    }

    private static func bounded(_ value: JSONValue, _ range: ClosedRange<Double>) -> Double? {
        finite(value).flatMap { range.contains($0) ? $0 : nil }
    }

    private static func applyWhoop(_ record: JSONValue, to day: inout BodyDay) {
        let cycle = record["cycle"], recovery = record["recovery"], sleep = record["sleep"]
        day.burnedKcal = finite(cycle["calories_kcal"])
        day.dayComplete = LiveCatalog.text(cycle["day_completion"]).map { $0 == "completed_day" }
        day.spo2 = bounded(recovery["spo2"], 70...100)
        day.skinTempC = bounded(recovery["skin_temp_celsius"], 25...40)
        day.respRate = bounded(sleep["respiratory_rate"], 5...40)
        let need = sleep["sleep_needed"]
        let parts = ["baseline_seconds", "sleep_debt_seconds", "recent_strain_seconds", "recent_nap_seconds"].compactMap { finite(need[$0]) }
        if parts.count == 4 {
            let hours = parts.reduce(0, +) / 3600
            day.sleepNeedHours = hours.isFinite ? hours : nil
        }
        day.sleepDebtHours = finite(need["sleep_debt_seconds"]).map { $0 / 3600 }
        day.sleepPerformance = bounded(sleep["sleep_performance_percentage"], 0...100)
        day.disturbances = integer(sleep["disturbances"])
        if case .array(let workouts) = record["workouts"] {
            day.whoopWorkouts = workouts.compactMap { row in
                guard let start = date(row["start"].string), let end = date(row["end"].string), end >= start,
                      let id = LiveCatalog.text(row["id"]) else { return nil }
                let zones = row["zone_minutes"].array.compactMap { finite($0) }
                return WhoopWorkout(id: id, start: start, end: end,
                    sport: LiveCatalog.text(row["sport_name"]).map { $0.replacingOccurrences(of: "_", with: " ").capitalized } ?? "Activity",
                    strain: bounded(row["strain"], 0...21), kcal: finite(row["calories_kcal"]),
                    avgHR: integer(row["average_hr"]), maxHR: integer(row["max_hr"]),
                    zoneMinutes: row["zone_minutes"].array.count == 6 && zones.count == 6 ? zones : nil,
                    distanceMeters: finite(row["distance_meters"]))
            }
        }
    }

    private static func makeFormatters(_ zone: TimeZone) -> [DateFormatter] {
        ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"].map {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = zone
            formatter.dateFormat = $0; formatter.isLenient = false
            return formatter
        }
    }

    private static let dateFormats = OSAllocatedUnfairLock(initialState: (zone: TimeZone?.none, values: [DateFormatter]()))

    static func date(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        let zone = PersonZone.current
        let formatters = dateFormats.withLock { cache in
            if cache.zone != zone { cache = (zone, makeFormatters(zone)) }
            return cache.values
        }
        for formatter in formatters {
            if let date = formatter.date(from: text), formatter.string(from: date) == text { return date }
        }
        return text.contains("T") ? HealthSeries.date(text) : nil
    }

    private static func time(_ row: JSONValue) -> Date? {
        date(row["date"].string + " " + row["time"].string) ?? date(row["date"].string + " 12:00")
    }
    private static func finite(_ value: JSONValue) -> Double? {
        value.number.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }
    private static func integer(_ value: JSONValue) -> Int? {
        finite(value).flatMap { $0 < Double(Int.max) ? Int($0) : nil }
    }
    static func id(_ kind: String, _ key: String) -> UUID {
        let bytes = SHA256.hash(data: Data((kind + ":" + key).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let chars = Array(bytes)
        let text = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(chars[$0]) }.joined(separator: "-")
        return UUID(uuidString: text)!
    }

    @MainActor static func dump(_ store: AppStore) -> String {
        let food = store.food, care = store.care
        return "LiveDump food=\(food.entries.count) entries/\(Set(food.entries.map(\.day)).count) days targets=\(FoodDef.fmt(food.targets.kcal))/\(FoodDef.fmt(food.targets.protein))/\(FoodDef.fmt(food.targets.proteinFloor)) workouts=\(store.training.history.count) routines=\(store.training.routines.count) plan=\(care.commandments.count) supplements=\(care.supplements.count) doses=\(care.doses.count) checkins=\(care.checkIns.count) journal=\(care.journal.count) body=\(store.body.days.count)"
    }
}
