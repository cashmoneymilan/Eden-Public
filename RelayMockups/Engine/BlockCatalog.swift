import Foundation
import CoreFoundation

/// The model-facing registry. Schema validation runs before any spec is constructed.
enum BlockCatalog {
    struct ValidationError: Codable, Equatable {
        var field: String
        var code: String
        var message: String
        var allowed: [String]
    }
    struct Failure: Error { var errors: [ValidationError] }
    struct Field {
        var name: String
        var type: String
        var allowed: [String] = []
        var minimum: Int? = nil
        var maximum: Int? = nil
        var required = true
        var schema: [String: Any] {
            if name == "actions" { return BlockActionCatalog.schema }
            var s: [String: Any] = ["type": type]
            if type == "array" {
                s["items"] = ["type": "string", "enum": allowed]
                s["minItems"] = minimum; s["maxItems"] = maximum
                s["uniqueItems"] = true
            } else {
                if !allowed.isEmpty { s["enum"] = allowed }
                s["minimum"] = minimum; s["maximum"] = maximum
            }
            return s
        }
        var allowedDescription: [String] {
            if let minimum, let maximum { return ["\(minimum)…\(maximum)"] + allowed }
            return allowed.isEmpty ? [type] : allowed
        }
    }
    struct Entry {
        var name: String
        var purpose: String
        var fields: [Field]
        var example: [String: Any]
        var decode: ([String: Any], ToolRunner) throws -> BlockSpec
        var toolSpec: FunctionToolSpec {
            FunctionToolSpec(name: name, description: purpose, parameters: [
                "type": "object", "properties": Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.schema) }),
                "required": fields.filter(\.required).map(\.name), "additionalProperties": false
            ])
        }
    }
    static var metrics: [String] { Metric.allCases.map(\.rawValue) }
    static let actionField = Field(name: "actions", type: "array", required: false)
    static let requestedKind = Field(name: "requested_kind", type: "string", required: false)
    static var entries: [Entry] { [
        Entry(name: "show_goals", purpose: "Show daily nutrition targets, their source, today's progress and plan ticks, and weight trend from the store. Use for goals, targets and plan questions.", fields: [requestedKind, actionField], example: [:]) { _, _ in .goals(GoalsSpec()) },
        Entry(name: "show_chart", purpose: "Show one metric's trend from the store.", fields: [
            Field(name: "metric", type: "string", allowed: metrics), Field(name: "range_days", type: "integer", minimum: 1, maximum: 90),
            Field(name: "compare", type: "string", allowed: ChartSpec.Compare.allCases.map(\.rawValue)),
            Field(name: "highlight", type: "string", allowed: ChartSpec.Highlight.allCases.map(\.rawValue)), requestedKind, actionField
        ], example: ["metric": "sleep", "range_days": 30, "compare": "target", "highlight": "latest"]) { a, _ in
            .chart(ChartSpec(metric: Metric(rawValue: a["metric"] as! String)!, days: (a["range_days"] as! NSNumber).intValue,
                             compare: ChartSpec.Compare(rawValue: a["compare"] as! String)!, highlight: ChartSpec.Highlight(rawValue: a["highlight"] as! String)!))
        },
        Entry(name: "show_metric_row", purpose: "Show up to four daily metric tiles with targets.", fields: [
            Field(name: "metrics", type: "array", allowed: metrics, minimum: 1, maximum: 4), Field(name: "day", type: "string"), requestedKind, actionField
        ], example: ["metrics": ["sleep", "steps"], "day": "today"]) { a, r in
            .metricRow(MetricRowSpec(metrics: (a["metrics"] as! [String]).map { Metric(rawValue: $0)! }, day: r.resolveDay(a["day"] as! String)))
        },
        Entry(name: "show_table", purpose: "Show daily values of up to three metrics.", fields: [
            Field(name: "metrics", type: "array", allowed: metrics, minimum: 1, maximum: 3),
            Field(name: "range_days", type: "integer", minimum: 1, maximum: 90), requestedKind, actionField
        ], example: ["metrics": ["sleep"], "range_days": 30]) { a, _ in
            .table(TableSpec(metrics: (a["metrics"] as! [String]).map { Metric(rawValue: $0)! }, days: (a["range_days"] as! NSNumber).intValue))
        },
        Entry(name: "show_workout_card", purpose: "Show a routine as a workout card the user can start and run exercise by exercise in the chat (routine names exactly as listed by get_active_workout). Shows the running workout if one is active. Starting needs the user's tap. Empty routine selects the next one.", fields: [
            Field(name: "routine", type: "string"), requestedKind, actionField
        ], example: ["routine": ""]) { a, r in
            guard let routine = r.matchRoutine(a["routine"] as! String) else {
                throw Failure(errors: [.init(field: "routine", code: "unknown_value", message: "Unknown routine.", allowed: r.store.training.routines.map(\.name))])
            }
            return .workout(WorkoutCardSpec(routine: routine.name))
        },
        Entry(name: "show_page", purpose: "Show a full-page link for a metric or supported page.", fields: [
            Field(name: "page", type: "string", allowed: Array(Set(PageKind.allCases.map(\.rawValue) + metrics)).sorted()),
            Field(name: "metric", type: "string", allowed: metrics, required: false),
            Field(name: "day", type: "string"), Field(name: "exercise", type: "string"), requestedKind, actionField
        ], example: ["page": "sleep", "day": "", "exercise": ""]) { a, r in
            var s = try PageLinkSpec(args: a, resolveDay: r.resolveDay)
            if s.page == .exercise {
                guard let exercise = r.matchExercise(s.exercise ?? "") else {
                    throw Failure(errors: [.init(field: "exercise", code: "unknown_value", message: "Unknown exercise.", allowed: r.store.training.exerciseLibrary.map(\.name))])
                }
                s.exercise = exercise
            }
            return .page(s)
        },
        Entry(name: "show_calendar", purpose: "Show a calendar of days meeting a metric threshold; missing data stays unfilled.", fields: [
            Field(name: "metric", type: "string", allowed: metrics), Field(name: "threshold", type: "number"),
            Field(name: "comparison", type: "string", allowed: CalendarSpec.Comparison.allCases.map(\.rawValue)),
            Field(name: "days", type: "integer", minimum: 28, maximum: 90), requestedKind, actionField
        ], example: ["metric": "sleep", "threshold": 7.5, "comparison": "≥", "days": 30]) { a, _ in
            .calendar(CalendarSpec(metric: Metric(rawValue: a["metric"] as! String)!, threshold: (a["threshold"] as! NSNumber).doubleValue,
                                   comparison: CalendarSpec.Comparison(rawValue: a["comparison"] as! String)!, days: (a["days"] as! NSNumber).intValue))
        }
    ] }
    static var names: [String] { entries.map(\.name) }
    static var specs: [FunctionToolSpec] { entries.map(\.toolSpec) }
    static var prompt: String {
        "Blocks you can show:\n" + entries.map { "- \($0.name): \($0.purpose)" }.joined(separator: "\n") + """

        Optional actions: at most two suggested buttons. Kinds: log_food (items: [{name, amount}], amount is a positive number in the food library base unit), log_supplement (name, optional dose), start_workout (routine), tick_plan (item: exact plan wording). Every action needs a short label. Actions only become proposals when tapped; never say they have already run. Invalid suggestions are dropped with correction notes.
        For an unsupported picture, set requested_kind to the user's requested kind on the closest supported tool.
        Heatmap → show_calendar, pie → show_metric_row, scatter → show_table; other pictures → show_chart.
        Use the tool's limitation text to say Life can't draw that, then show the closest supported block.
        For validation errors, correct the arguments once. If that fails, answer in text without a block.
        """
    }
    static func closest(to kind: String) -> String {
        let k = kind.lowercased()
        if k.contains("heat") { return "show_calendar" }
        if k.contains("pie") { return "show_metric_row" }
        if k.contains("scatter") { return "show_table" }
        return "show_chart"
    }
    static func validate(name: String, args: [String: Any], runner: ToolRunner) -> Result<BlockSpec, Failure> {
        var corrections: [String] = []
        return validate(name: name, args: args, runner: runner, corrections: &corrections)
    }

    static func validate(name: String, args: [String: Any], runner: ToolRunner, corrections: inout [String]) -> Result<BlockSpec, Failure> {
        guard let entry = entries.first(where: { $0.name == name }) else {
            return .failure(Failure(errors: [.init(field: "tool", code: "unsupported_block", message: "Life can't draw \(name.replacingOccurrences(of: "show_", with: "")). Closest supported block: \(closest(to: name)).", allowed: names)]))
        }
        var errors: [ValidationError] = []
        for key in args.keys.sorted() where !entry.fields.contains(where: { $0.name == key }) {
            errors.append(.init(field: key, code: "unknown_field", message: "Unknown field \(key).", allowed: entry.fields.map(\.name)))
        }
        for f in entry.fields where f.name != "actions" {
            func error(_ code: String, _ text: String) { errors.append(.init(field: f.name, code: code, message: text, allowed: f.allowedDescription)) }
            guard let value = args[f.name] else { if f.required { error("missing_field", "Missing \(f.name).") }; continue }
            let n = value as? NSNumber
            let number = n != nil && CFGetTypeID(n!) != CFBooleanGetTypeID() && n!.doubleValue.isFinite
            let validType: Bool = switch f.type {
            case "string": value is String
            case "array": value is [String]
            case "integer": number && n!.doubleValue.rounded() == n!.doubleValue
            default: number
            }
            guard validType else { error("wrong_type", "\(f.name) must be \(f.type)."); continue }
            if let lo = f.minimum, let hi = f.maximum {
                let count = f.type == "array" ? Double((value as! [String]).count) : n!.doubleValue
                if count < Double(lo) || count > Double(hi) { error("out_of_range", "\(f.name) must be in \(lo)…\(hi).") }
            }
            if let values = value as? [String], Set(values).count != values.count {
                error("duplicate_value", "\(f.name) must contain distinct metrics.")
            }
            if !f.allowed.isEmpty {
                let values = (value as? [String]) ?? [value as! String]
                for v in values where !f.allowed.contains(v) { error(f.name == "metric" || f.name == "metrics" ? "unknown_metric" : "unknown_value", "Unknown \(f.name): \(v).") }
            }
            if f.name == "day", let day = value as? String, !day.isEmpty, runner.resolveDay(day) == nil { error("unknown_value", "Unknown day. Use today, yesterday, a weekday or YYYY-MM-DD.") }
        }
        guard errors.isEmpty else { return .failure(Failure(errors: errors)) }
        do {
            var block = try entry.decode(args, runner)
            let decoded = BlockActionCatalog.decode(args["actions"], store: runner.store)
            block.actions = decoded.actions
            corrections += decoded.corrections
            return .success(block)
        }
        catch let failure as Failure { return .failure(failure) }
        catch EngineSpecError.missing(let field) {
            return .failure(Failure(errors: [.init(field: field, code: "missing_field", message: "Missing \(field).", allowed: field.hasPrefix("metric") ? metrics : ["nonempty string"])]))
        }
        catch { return .failure(Failure(errors: [.init(field: "arguments", code: "invalid_value", message: error.localizedDescription, allowed: entry.fields.map(\.name))])) }
    }
}
