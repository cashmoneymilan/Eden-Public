import Foundation

struct CalendarSpec: Codable, Hashable {
    enum Comparison: String, Codable, CaseIterable {
        case atLeast = "≥", atMost = "≤"
        func matches(_ value: Double, threshold: Double) -> Bool {
            self == .atLeast ? value >= threshold : value <= threshold
        }
    }
    var metric: Metric
    var threshold: Double
    var comparison: Comparison
    var days: Int
}

/// Calendar is carried by the chart envelope to preserve exhaustive BlockSpec clients
/// in other feature modules. Its payload and renderer remain separate from a trend chart.
extension BlockSpec {
    static func calendar(_ spec: CalendarSpec) -> BlockSpec {
        var chart = ChartSpec(metric: spec.metric, days: spec.days)
        chart.calendar = spec
        return .chart(chart)
    }
    var calendarSpec: CalendarSpec? {
        if case .chart(let chart) = self { return chart.calendar }
        return nil
    }
}

struct CalendarData {
    struct Day: Identifiable {
        var point: MetricPoint
        var hit: Bool?
        var id: DayKey { point.day }
    }
    let spec: CalendarSpec
    let days: [Day]
    var hits: Int { days.filter { $0.hit == true }.count }
    var observed: Int { days.filter { $0.hit != nil }.count }
    var summary: String { "\(hits) of \(observed) \(spec.metric == .sleep ? "nights" : "days")" }
    init(store: AppStore, spec: CalendarSpec) {
        self.spec = spec
        days = store.metricSeries(spec.metric, days: spec.days).map { point in
            Day(point: point, hit: point.value.map { spec.comparison.matches($0, threshold: spec.threshold) })
        }
    }
}
