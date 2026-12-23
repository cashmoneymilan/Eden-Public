import Foundation

/// Shared by the plot and its summary/legend so every control uses the same store query.
struct ChartSeries {
    let weightUnit: WeightUnit
    let spec: ChartSpec
    let current: [MetricPoint]
    let previous: [MetricPoint]
    let stats: MetricStats
    let previousStats: MetricStats
    let floorMet: Int

    init(store: AppStore, spec: ChartSpec) {
        self.spec = spec
        weightUnit = store.weightUnit
        current = store.metricSeries(spec.metric, days: spec.days)
        previous = spec.compare == .previous_period
            ? store.metricSeries(spec.metric, days: spec.days, endingOffset: -spec.days) : []
        stats = store.metricStats(current)
        previousStats = store.metricStats(previous)
        floorMet = current.filter { point in
            !point.partial && point.value.map { $0 >= store.food.targets.proteinFloor } == true
        }.count
    }

    var summary: String {
        guard stats.count > 0 else { return "no full days" }
        let average = "avg \(spec.metric.format(stats.mean, weightUnit: weightUnit))"
        if spec.metric == .protein { return average + " · floor met \(floorMet) of \(stats.count)" }
        return average + (stats.max.map { " · high \(spec.metric.format($0.value, weightUnit: weightUnit))" } ?? "")
    }

    var plotStart: Date? {
        let firstDay = current.first?.date
        return spec.metric.style == .bars ? firstDay : current.first { $0.value != nil }?.date ?? firstDay
    }

    var since: Date? {
        guard let firstDay = current.first?.date, let plotStart, plotStart > firstDay else { return nil }
        return plotStart
    }

    var compareLabel: String {
        switch spec.days {
        case 7: return "Compare with last week"
        case 30: return "Compare with last month"
        case 90: return "Compare with last quarter"
        default: return "Compare with previous \(spec.days) days"
        }
    }
}
