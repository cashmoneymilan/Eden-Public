import Foundation
import Observation

struct OpenItem: Identifiable, Hashable {
    enum Kind: Hashable {
        case goalSuggestion, goalLog, halfSaved, groceries, meal(Meal), supplements, peptideDue, peptideSetup, weighIn, eveningCheckIn, reminders, whoopStale, weeklyCheckIn
        var name: String {
            switch self {
            case .goalSuggestion: "goalSuggestion"
            case .goalLog: "goalLog"
            case .halfSaved: "half-saved"
            case .groceries: "groceries"
            case .meal(let meal): "meal.\(meal.rawValue)"
            case .supplements: "supplements"
            case .peptideDue: "peptideDue"
            case .peptideSetup: "peptideSetup"
            case .weighIn: "weighIn"
            case .eveningCheckIn: "eveningCheckIn"
            case .reminders: "reminders"
            case .whoopStale: "whoopStale"
            case .weeklyCheckIn: "weeklyCheckIn"
            }
        }
    }
    struct Action: Hashable { var label: String; var effect: Effect }
    enum Resolution: String, Codable { case void, leave }
    enum Route: Codable, Hashable {
        case groceries, supplements, peptides, peptideSetup, meal(Meal), weighIn, evening, settings, goal(String), whoopApp, weeklyCheckIn
    }
    indirect enum Effect: Codable, Hashable {
        case perform(AppAction)
        case open(Route)
        case resolveHalfSaved(ids: [String], how: Resolution)
        case snapLabel(name: String, halfSavedID: String)
        case dismiss
    }
    var id: String
    var kind: Kind
    var title: String
    var detail: String? = nil
    var actions: [Action]
    var priority: Int
    var backlog: Bool = false
}

/// Kept separate from the server's records; tests can use an in-memory instance.
@Observable final class OpenItemPrefs {
    private let defaults: UserDefaults?
    var left: Set<String> { didSet { defaults?.set(left.sorted(), forKey: "open.left.v1") } }
    var shown: Set<String> { didSet { defaults?.set(shown.sorted(), forKey: "ci.shown") } }
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        left = Set(defaults?.stringArray(forKey: "open.left.v1") ?? [])
        shown = Set(defaults?.stringArray(forKey: "ci.shown") ?? [])
    }
    func markShown(_ slot: CheckInSlot, day: DayKey) {
        let key = day + "." + slot.rawValue
        guard !shown.contains(key) else { return }
        shown = Set(shown.filter { $0.hasPrefix(day + ".") }).union([key])
    }
}

enum CheckInSlot: String, CaseIterable, Codable {
    case midday, evening
    var title: String { self == .midday ? "Midday check-in" : "Wind-down" }
    func time(on date: Date, calendar: Calendar = PeptideSchedule.calendar, timing: CheckInTiming = CheckInTiming()) -> Date {
        timing.time(self, on: date, calendar: calendar)
    }
}

enum FreshStartPrefs {
    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: "fs.done.v1") }
        set { UserDefaults.standard.set(newValue, forKey: "fs.done.v1") }
    }
}

enum OpenItems {
    static let resources = ["foods", "intakes", "workouts", "supplements", "peptides", "weigh-ins"]
    struct Draft {
        var resource: String
        var record: JSONValue
        var id: String { record["id"].string }
    }

    static func drafts(_ store: AppStore) -> [Draft] {
        var result: [Draft] = []
        var covered = Set<String>()
        for resource in resources {
            var records = store.live?.records(resource) ?? []
            #if DEBUG
            records += store.openItemSampleRecords[resource] ?? []
            #endif
            for record in records {
                let id = record["id"].string
                guard !id.isEmpty else { continue }
                covered.insert(id) // A fresh confirmed/void record supersedes an older receipt too.
                if record["state"].string == "pending" { result.append(Draft(resource: resource, record: record)) }
            }
        }
        for receipt in store.live?.receipts ?? [] where resources.contains(receipt.resource) {
            guard case .needsAnswer(let id, let questions) = receipt.state, !covered.contains(id) else { continue }
            var record = receipt.payload.object
            record["id"] = .string(id); record["state"] = .string("pending")
            record["questions"] = .array(questions.map(JSONValue.string))
            // Never invent a revision: a receipt without readback can be kept, but needs refresh before voiding.
            result.append(Draft(resource: receipt.resource, record: .object(record)))
            covered.insert(id)
        }
        return result
    }

    /// Read-only and deterministic. All time rules use the supplied now, including fixture dates.
    /// For screens that redraw while Coach streams a reply (every word redraws the Today stream): reuse the items
    /// worked out at the start of the reply for the same minute instead of rescanning every record per word.
    /// Fresh `compute` whenever Coach isn't busy, so answers and changes show at once.
    static func forDisplay(store: AppStore, now: Date) -> [OpenItem] {
        let key = Clock.key(now) + "|" + String(Int(now.timeIntervalSince1970 / 60))
        if store.chat.busy, let cached = store.openItemsDisplayCache, cached.key == key { return cached.items }
        let items = compute(store: store, now: now)
        store.openItemsDisplayCache = (key, items)
        return items
    }

    static func compute(store: AppStore, now: Date) -> [OpenItem] {
        let calendar = store.clock.calendar, day = Clock.key(now)
        let start = calendar.startOfDay(for: now)
        func previous(_ offset: Int) -> DayKey { Clock.key(calendar.date(byAdding: .day, value: -offset, to: start)!) }
        let hidden = store.openItemPrefs.left.union(store.liveWrites.filter { $0.target.hasPrefix("half-saved:") && !$0.reverted }.compactMap(\.serverID))
        var items: [OpenItem] = drafts(store).compactMap { draft in
            guard !hidden.contains(draft.id) else { return nil }
            let r = draft.record
            let date = recordDay(r)
            let name = [r["name"].string, r["product"].string, r["title"].string].first { !$0.isEmpty }
                ?? (draft.resource == "workouts" ? "Workout" : "Unfinished \(draft.resource)")
            let title = draft.resource == "workouts" && !date.isEmpty ? "\(name) · \(date)" : name
            let actions: [OpenItem.Action] = draft.resource == "foods"
                ? [.init(label: "Snap label", effect: .snapLabel(name: name, halfSavedID: draft.id)),
                   .init(label: "Not needed", effect: .resolveHalfSaved(ids: [draft.id], how: .void))]
                : [.init(label: "Remove", effect: .resolveHalfSaved(ids: [draft.id], how: .void)),
                   .init(label: "Keep it", effect: .resolveHalfSaved(ids: [draft.id], how: .leave))]
            return OpenItem(id: draft.id, kind: .halfSaved, title: title, detail: firstQuestion(r["questions"]),
                            actions: actions, priority: 70, backlog: !date.isEmpty && date < day)
        }
        // Mondays: the weekly food check-in, when last week has enough logged days to say something.
        if store.weeklyCheckInDue {
            let report = WeeklyReport(store: store)
            let detail: String = if let new = report.proposal {
                "Last week suggests \(Fmt.n(new.kcal)) kcal a day, \(new.kcal > report.current.kcal ? "up" : "down") \(Fmt.n(abs(new.kcal - report.current.kcal))) from \(Fmt.n(report.current.kcal))."
            } else if report.completeCount < 3 {
                "Only \(report.completeCount) full days logged last week, so targets stay as they are."
            } else { "Your targets still fit last week. Nothing to change." }
            items.append(.init(id: "weekly.\(day)", kind: .weeklyCheckIn, title: "Weekly food check-in", detail: detail,
                               actions: [.init(label: "Review", effect: .open(.weeklyCheckIn))], priority: 25))
        }
        let pantry = store.groceries.pantry.filter(\.toCheck)
        if !pantry.isEmpty {
            items.append(.init(id: "groceries", kind: .groceries, title: "\(pantry.count) groceries to check",
                               actions: [.init(label: "Open Groceries", effect: .open(.groceries))], priority: 60))
        }
        for meal in [Meal.breakfast, .lunch, .dinner] {
            guard store.isMealMissed(meal, at: now) else { continue }
            items.append(.init(id: "meal.\(day).\(meal.rawValue)", kind: .meal(meal), title: "\(meal.title)?",
                               actions: [.init(label: "Log it", effect: .open(.meal(meal))),
                                         .init(label: "Skipped", effect: .perform(.skipMeal(meal, day)))], priority: 10))
        }
        let hour = calendar.component(.hour, from: now)
        let sc = store.supplementClock
        let minute = hour * 60 + calendar.component(.minute, from: now)
        let untaken = store.care.supplements.filter { sc.nudge($0, doses: store.care.doses, now: now) <= minute && store.care.taken($0.id, on: day) == nil }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        if !untaken.isEmpty {
            let payload = LogPayload(heard: "Took them all", meal: Meal.at(now), supplements: untaken.map { .init(supplementID: $0.id, dose: $0.dose) })
            items.append(.init(id: "supplements.\(day)", kind: .supplements, title: "Supplements not ticked: \(untaken.map(\.name).joined(separator: ", "))",
                               actions: [.init(label: "Took them all", effect: .perform(.log(payload))),
                                         .init(label: "Open list", effect: .open(.supplements))], priority: 20))
        }
        for plan in store.care.peptides where PeptideSchedule.isDue(plan, doses: store.care.peptideDoses, today: day) {
            guard let timing = PeptideSchedule.hour(plan.timing), hour >= timing - 1 else { continue }
            let when = timing >= 18 ? "tonight" : timing < 12 ? "this morning" : "this afternoon"
            items.append(.init(id: "peptide.\(plan.id).\(day)", kind: .peptideDue, title: "\(plan.product) due \(when)",
                               actions: [.init(label: "Log dose", effect: .open(.peptides))], priority: 0))
        }
        if store.care.peptides.isEmpty {
            items.append(.init(id: "peptide.setup", kind: .peptideSetup, title: "Set up your weekly peptide",
                               actions: [.init(label: "Set up", effect: .open(.peptideSetup))], priority: 80, backlog: true))
        }
        if hour >= 10, store.body.weight(on: day) == nil,
           (1...7).filter({ store.body.weight(on: previous($0)) != nil }).count >= 4 {
            items.append(.init(id: "weight.\(day)", kind: .weighIn, title: "No weigh-in yet",
                               actions: [.init(label: "Log weight", effect: .open(.weighIn))], priority: 30))
        }
        if store.isEvening(at: now), store.care.checkIn(on: day) == nil {
            items.append(.init(id: "evening.\(day)", kind: .eveningCheckIn, title: "Wind-down",
                               actions: [.init(label: "Check in", effect: .open(.evening))], priority: 40))
        }
        if let suggestion = GoalSuggestions.suggest(store, day) {
            items.append(.init(id: "goal.suggestion.\(suggestion.goalID)", kind: .goalSuggestion, title: suggestion.title,
                detail: store.care.goal(suggestion.goalID)?.title,
                actions: [.init(label: "Approve", effect: .perform(.goal(suggestion.change))),
                          .init(label: "Not now", effect: .perform(.dismissGoalSuggestion(suggestion.goalID)))], priority: 41))
        }
        if store.isEvening(at: now) {
            for goal in store.care.goals where goal.kind == .number && goal.target?.metric == .manual && goal.scheduled(on: day) {
                guard !store.care.goalValues.contains(where: { goal.ownsCheck($0.goalID) && $0.day == day }) else { continue }
                items.append(.init(id: "goal.log.\(goal.id).\(day)", kind: .goalLog, title: "\(goal.title) today?",
                    actions: [.init(label: "+ 1 \(goal.target?.unit ?? "")", effect: .perform(.logGoalValue(goal.id, 1))),
                              .init(label: "Open", effect: .open(.goal(goal.id)))], priority: 42))
            }
        }
        if let last = store.whoopSilentSince, !hidden.contains("whoop.stale.\(last)") {
            items.append(.init(id: "whoop.stale.\(last)", kind: .whoopStale,
                title: "Your WHOOP hasn't sent anything since \(store.whoopSilenceLabel(last))",
                detail: "It may need charging, or the WHOOP app needs to sync. Sleep and recovery pause until it does.",
                actions: [.init(label: "Open WHOOP", effect: .open(.whoopApp)), .init(label: "Not now", effect: .dismiss)],
                priority: 5))
        }
        return items.sorted { ($0.priority, $0.id) < ($1.priority, $1.id) }
    }

    static func recordDay(_ r: JSONValue) -> String {
        String(["date", "created_at", "started_local", "measured_at"].map { r[$0].string }.first { !$0.isEmpty }?.prefix(10) ?? "")
    }
    static func firstQuestion(_ value: JSONValue) -> String? {
        let raw = value.array.first.map { $0.string.isEmpty ? $0["question"].string : $0.string } ?? value.string
        guard let end = raw.firstIndex(of: "?") else { return nil }
        let first = String(raw[...end])
        let pattern = #"(?i)(?:^|[.!:\n]\s+)((?:what|which|when|where|why|who|how|did|do|does|have|has|is|are|was|were|can|could|would|will|should)\b[^?]*\?)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: first, range: NSRange(first.startIndex..., in: first)),
           let range = Range(match.range(at: 1), in: first) { return String(first[range]) }
        let clean = (first.components(separatedBy: "\n").last ?? first).trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty || clean.contains("_") ? nil : clean
    }
    static func groceryActions(store: AppStore, now: Date) -> [OpenItem.Action] {
        let cutoff = Clock.key(store.clock.calendar.date(byAdding: .day, value: -7, to: now)!)
        let items = store.groceries.pantry.filter(\.toCheck)
        let recent = items.filter { store.groceries.pantryDate($0) >= cutoff }.map(\.id).sorted()
        let older = items.filter {
            let date = store.groceries.pantryDate($0)
            return !date.isEmpty && date < cutoff && ($0.remaining ?? 0) > 0 && $0.remaining?.isFinite == true && $0.unit?.isEmpty == false
        }.map(\.id).sorted()
        var actions: [OpenItem.Action] = []
        if !recent.isEmpty { actions.append(.init(label: "Still have all from the last week", effect: .perform(.checkPantry(recent, stillHave: true)))) }
        if !older.isEmpty { actions.append(.init(label: "Clear older ones", effect: .perform(.checkPantry(older, stillHave: false)))) }
        return actions
    }

    static func clearRest(store: AppStore, now: Date) -> [ResolvedItem] {
        compute(store: store, now: now).flatMap { item -> [ResolvedItem] in
            if item.kind == .halfSaved { return [.init(id: item.id, effect: .resolveHalfSaved(ids: [item.id], how: .void))] }
            if item.kind == .groceries { return groceryActions(store: store, now: now).map { .init(id: item.id, effect: $0.effect) } }
            return [] // Setup has no safe automatic answer; it belongs to a later step.
        }
    }
}

struct ResolvedItem: Codable, Hashable { var id: String; var effect: OpenItem.Effect }
