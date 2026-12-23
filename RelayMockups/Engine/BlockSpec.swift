import Foundation

// Generative UI: the model never draws numbers. A `show_*` tool call carries one of these specs (decoded straight
// from the tool's JSON arguments), and the app renders the block from the store with Life's own components.
// Specs are also what a conversation persists, so a block re-renders from the data when a thread is reopened.

enum EngineSpecError: Error, Equatable, LocalizedError {
    case unknownMetric(String)
    case missing(String)
    case invalid(String)
    var errorDescription: String? {
        switch self {
        case .unknownMetric(let m): return "Unknown metric \"\(m)\". Use one of: \(Metric.allCases.map(\.rawValue).joined(separator: ", "))."
        case .missing(let f): return "Missing \(f)."
        case .invalid(let m): return m
        }
    }
}

/// Range in days, clamped to what a chart can show. Accepts 7, "30", "30d", "week", "month".
enum RangeArg {
    static func days(_ any: Any?, default d: Int) -> Int {
        let raw: Int?
        if let n = any as? Int { raw = n }
        else if let n = any as? Double { raw = Int(n) }
        else if let s = (any as? String)?.lowercased() {
            switch s {
            case "week", "7d", "last week": raw = 7
            case "fortnight", "2 weeks", "14d": raw = 14
            case "month", "30d", "last month": raw = 30
            case "60d", "2 months": raw = 60
            default: raw = Int(s.filter(\.isNumber))
            }
        } else { raw = nil }
        return max(3, min(raw ?? d, 60))
    }
}

struct ChartSpec: Codable, Hashable {
    /// Optional for conversations saved before suggested actions.
    var actions: [BlockAction]? = nil
    enum Compare: String, Codable, CaseIterable { case none, previous_period, normal, target }
    enum Highlight: String, Codable, CaseIterable { case latest, max, min, none }
    var metric: Metric
    var days: Int
    var compare: Compare
    var highlight: Highlight
    /// Storage identity, assigned by ChatEngine. Query equality deliberately ignores this metadata.
    /// Keeping it on the spec lets every existing ChartBlock host find its own saved controls.
    var calendar: CalendarSpec? = nil
    var controlID: UUID? = nil

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.metric == rhs.metric && lhs.days == rhs.days && lhs.compare == rhs.compare && lhs.highlight == rhs.highlight && lhs.calendar == rhs.calendar && lhs.actions == rhs.actions
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(metric); hasher.combine(days); hasher.combine(compare); hasher.combine(highlight); hasher.combine(calendar); hasher.combine(actions)
    }

    var rangeOptions: [Int] { ([7, 30, 90].contains(days) ? [] : [days]) + [7, 30, 90] }

    func effectiveSpec(overrides: ChartControls?) -> ChartSpec {
        guard let overrides else { return self }
        var result = self
        result.days = overrides.days
        result.compare = overrides.compare
        result.metric = overrides.metric
        return result
    }

    init(metric: Metric, days: Int = 30, compare: Compare = .none, highlight: Highlight = .latest) {
        self.metric = metric; self.days = days; self.compare = compare; self.highlight = highlight
    }

    /// From tool arguments: {"metric": "strain", "range_days": 30, "compare": "previous_period", "highlight": "max"}.
    init(args: [String: Any]) throws {
        guard let raw = args["metric"] as? String else { throw EngineSpecError.missing("metric") }
        guard let m = Metric(loose: raw) else { throw EngineSpecError.unknownMetric(raw) }
        metric = m
        days = RangeArg.days(args["range_days"] ?? args["days"] ?? args["range"], default: m.isFood ? 14 : 30)
        compare = (args["compare"] as? String).flatMap { Compare(rawValue: $0.lowercased()) } ?? .none
        highlight = (args["highlight"] as? String).flatMap { Highlight(rawValue: $0.lowercased()) } ?? .latest
    }
}

/// Local query controls only. Values always come from AppStore, never from Coach or persistence.
struct ChartControls: Codable, Hashable {
    var days: Int
    var compare: ChartSpec.Compare
    var metric: Metric

    init(days: Int, compare: ChartSpec.Compare, metric: Metric) {
        self.days = days; self.compare = compare; self.metric = metric
    }

    init(spec: ChartSpec) {
        self.init(days: spec.days, compare: spec.compare, metric: spec.metric)
    }
}

struct MetricRowSpec: Codable, Hashable {
    /// Optional for conversations saved before suggested actions.
    var actions: [BlockAction]? = nil
    var metrics: [Metric]
    /// nil = today.
    var day: DayKey?

    init(metrics: [Metric], day: DayKey? = nil) { self.metrics = metrics; self.day = day }

    init(args: [String: Any], resolveDay: (String) -> DayKey?) throws {
        let raw = (args["metrics"] as? [String]) ?? (args["metrics"] as? String).map { $0.split(separator: ",").map(String.init) } ?? []
        guard !raw.isEmpty else { throw EngineSpecError.missing("metrics") }
        var out: [Metric] = []
        for r in raw {
            guard let m = Metric(loose: r) else { throw EngineSpecError.unknownMetric(r) }
            if !out.contains(m) { out.append(m) }
        }
        metrics = Array(out.prefix(4))
        day = (args["day"] as? String).flatMap(resolveDay)
    }
}

struct TableSpec: Codable, Hashable {
    /// Optional for conversations saved before suggested actions.
    var actions: [BlockAction]? = nil
    var metrics: [Metric]
    var days: Int

    init(metrics: [Metric], days: Int) { self.metrics = metrics; self.days = days }

    init(args: [String: Any]) throws {
        let raw = (args["metrics"] as? [String]) ?? (args["metric"] as? String).map { [$0] } ?? []
        guard !raw.isEmpty else { throw EngineSpecError.missing("metrics") }
        var out: [Metric] = []
        for r in raw {
            guard let m = Metric(loose: r) else { throw EngineSpecError.unknownMetric(r) }
            if !out.contains(m) { out.append(m) }
        }
        metrics = Array(out.prefix(3))
        days = RangeArg.days(args["range_days"] ?? args["days"], default: 14)
    }
}

struct WorkoutCardSpec: Codable, Hashable {
    /// Optional for conversations saved before suggested actions.
    var actions: [BlockAction]? = nil
    /// Routine name ("Upper A"). Empty = the next routine in the rotation.
    var routine: String
}

enum PageKind: String, Codable, CaseIterable {
    case metric, sleep, body, food_day, exercise, exercise_library, training_history, supplements, plan, check_ins, week
}

struct PageLinkSpec: Codable, Hashable {
    /// Optional for conversations saved before suggested actions.
    var actions: [BlockAction]? = nil
    var page: PageKind
    var metric: Metric?
    var day: DayKey?
    var exercise: String?

    init(page: PageKind, metric: Metric? = nil, day: DayKey? = nil, exercise: String? = nil) {
        self.page = page; self.metric = metric; self.day = day; self.exercise = exercise
    }

    /// {"page": "strain"} is shorthand for the strain metric page; {"page": "food_day", "day": "yesterday"}.
    init(args: [String: Any], resolveDay: (String) -> DayKey?) throws {
        guard let raw = (args["page"] as? String)?.lowercased() else { throw EngineSpecError.missing("page") }
        if let m = Metric(loose: raw) {
            page = m == .weight ? .body : .metric
            metric = m
        } else if let p = PageKind(rawValue: raw.replacingOccurrences(of: " ", with: "_")) {
            page = p
            metric = (args["metric"] as? String).flatMap(Metric.init(loose:))
            if p == .metric && metric == nil { throw EngineSpecError.missing("metric for page \"metric\"") }
        } else {
            switch raw {
            case "food", "diary", "food diary": page = .food_day
            case "training", "workouts", "history": page = .training_history
            case "care", "commandments": page = .plan
            case "checkins", "check-ins": page = .check_ins
            case "week story", "trends": page = .week
            case "recovery page": page = .sleep
            default: throw EngineSpecError.invalid("Unknown page \"\(raw)\". Use: \(PageKind.allCases.map(\.rawValue).joined(separator: ", ")) or a metric name.")
            }
        }
        if page == .food_day { day = (args["day"] as? String).flatMap(resolveDay) ?? resolveDay("today") }
        exercise = args["exercise"] as? String
        if page == .exercise && (exercise ?? "").isEmpty { throw EngineSpecError.missing("exercise") }
    }
}

struct GoalsSpec: Codable, Hashable { var actions: [BlockAction]? = nil }

/// One rendered piece of an answer.
enum BlockSpec: Codable, Hashable, Identifiable {
    case goals(GoalsSpec)
    case chart(ChartSpec)
    case metricRow(MetricRowSpec)
    case table(TableSpec)
    case workout(WorkoutCardSpec)
    case page(PageLinkSpec)
    case proposal(Proposal)

    var id: String {
        switch self {
        case .proposal(let p): return "proposal-\(p.id)"
        case .chart(let c) where c.controlID != nil: return "chart-\(c.controlID!)"
        default: return "\(kindName)-\((try? JSONEncoder().encode(self)).map { $0.hashValue } ?? 0)"
        }
    }

    var kindName: String {
        switch self {
        case .chart(let s): return s.calendar == nil ? "chart" : "calendar"
        case .goals: return "goals"
        case .metricRow: return "metric_row"
        case .table: return "table"
        case .workout: return "workout_card"
        case .page: return "page"
        case .proposal: return "proposal"
        }
    }

    var proposal: Proposal? { if case .proposal(let p) = self { return p }; return nil }
}
