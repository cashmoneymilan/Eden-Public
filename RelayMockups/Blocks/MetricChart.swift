import SwiftUI
import Charts
import Accessibility

/// One metric over days, drawn the Life way: quiet trailing axes, 0.5 pt grid, "your normal" band for overnight
/// metrics, bars for daily totals, dots + 7-day average for weight, a dashed target, the highlighted point marked.
/// Values come from `AppStore.metricSeries`; nothing here is supplied by the model.
struct MetricChart: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var metric: Metric
    var days: Int
    var compare: ChartSpec.Compare = .none
    var highlight: ChartSpec.Highlight = .latest
    var height: CGFloat = 150
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    struct Pt: Identifiable { var id: String; var date: Date; var value: Double; var partial: Bool }

    var body: some View {
        let data = ChartSeries(store: store, spec: ChartSpec(metric: metric, days: days, compare: compare, highlight: highlight))
        let series = data.current
        let plotStart = data.plotStart ?? .distantPast
        let visibleDays = series.drop(while: { $0.date < plotStart })
        let pts = series.compactMap { p in p.value.map { Pt(id: p.day, date: p.date, value: displayValue($0), partial: p.partial) } }
        let prev: [Pt] = compare == .previous_period
            ? zip(data.previous, series).compactMap { old, cur in
                guard cur.date >= plotStart else { return nil }
                return old.value.map { Pt(id: "p" + cur.day, date: cur.date, value: displayValue($0), partial: false) } }
            : []
        let normal = (compare == .normal || metric.style == .line) ? store.metricNormal(metric) : nil
        let target = (compare == .target || metric.style == .bars) ? store.metricTarget(metric) : nil
        let hi = highlighted(pts)
        let color = metric.color(look)
        if pts.isEmpty {
            Text("No \(metric.title.lowercased()) data in this range.")
                .font(typeScale.secondary).foregroundStyle(look.mute)
                .frame(maxWidth: .infinity, minHeight: height * 0.5)
        } else {
            let all = pts.map(\.value) + prev.map(\.value) + [normal?.lo, normal?.hi, target].compactMap { $0 }
            let domain = yDomain(all)
            let dates = plotStart...(store.clock.calendar.date(byAdding: .day, value: 1, to: series.last!.date)!)
            let unit = metric.displayUnit(store.weightUnit)
            let title = "\(metric.title), last \(days) days"
            let summary = EdenAccessibilityLabels.chart(title, latest: pts.last?.value, unit: unit, partial: pts.last?.partial == true)
            let average = metric.style == .weight ? weightAverage(series) : []
            let descriptor = AccessibleChart(
                title: title, summary: summary,
                xAxis: AccessibleChart.dateAxis(dates, timeZone: store.clock.calendar.timeZone),
                yAxis: AccessibleChart.valueAxis(metric.title, range: domain, unit: unit),
                series: [
                    .init(name: metric.title, continuous: metric.style == .line, points: accessiblePoints(pts)),
                    .init(name: "Previous period, aligned by day", continuous: true, points: accessiblePoints(prev)),
                    .init(name: "Seven-day average", continuous: true, points: accessiblePoints(average)),
                    .init(name: "Target", continuous: true, points: target.map { value in
                        [AccessibleChart.point(dates.lowerBound, value), AccessibleChart.point(series.last!.date, value)]
                    } ?? [])
                ]
            )
            Chart {
                if let n = normal, let first = visibleDays.first, let last = series.last {
                    RectangleMark(xStart: .value("s", first.date), xEnd: .value("e", last.date),
                                  yStart: .value("lo", n.lo), yEnd: .value("hi", n.hi))
                        .foregroundStyle(look.track.opacity(look.isGlass ? 0.7 : 0.9))
                }
                ForEach(prev) { p in
                    LineMark(x: .value("Day", p.date, unit: .day), y: .value("Previous", p.value), series: .value("s", "previous"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(look.mute.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                }
                switch metric.style {
                case .bars:
                    ForEach(pts) { p in
                        BarMark(x: .value("Day", p.date, unit: .day), yStart: .value("base", domain.lowerBound), yEnd: .value("Value", p.value), width: .ratio(0.6))
                            .foregroundStyle(p.id == hi?.id ? color : color.opacity(p.partial ? 0.22 : 0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    }
                case .line:
                    ForEach(pts) { p in
                        LineMark(x: .value("Day", p.date, unit: .day), y: .value("Value", p.value), series: .value("s", "current"))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    }
                case .weight:
                    ForEach(pts) { p in
                        PointMark(x: .value("Day", p.date, unit: .day), y: .value(store.weightUnit.symbol, p.value))
                            .symbolSize(14).foregroundStyle(look.mute.opacity(0.55))
                    }
                    ForEach(average) { p in
                        LineMark(x: .value("Day", p.date, unit: .day), y: .value("avg", p.value), series: .value("s", "avg"))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(look.ink)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }
                if let target {
                    RuleMark(y: .value("Target", target))
                        .foregroundStyle(look.mute.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if let h = hi, metric.style != .bars {
                    PointMark(x: .value("Day", h.date, unit: .day), y: .value("Value", h.value))
                        .symbolSize(40).foregroundStyle(metric.style == .weight ? look.ink : color)
                }
            }
            .chartYScale(domain: domain)
            .chartXScale(domain: dates)
            .chartXAxis {
                AxisMarks(values: axisDates(Array(visibleDays))) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .top).font(.system(size: 10)).foregroundStyle(look.faint)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                    AxisValueLabel {
                        if let d = v.as(Double.self) { Text(axisLabel(d)).font(.system(size: 10 * fontScale)).foregroundStyle(look.faint) }
                    }
                }
            }
            .frame(height: height)
            .accessibilityElement()
            .accessibilityLabel(summary)
            .accessibilityChartDescriptor(descriptor)
            if let since = data.since {
                Text("Since \(Fmt.short(since))").font(typeScale.caption).foregroundStyle(look.faint)
            }
        }
    }

    private func accessiblePoints(_ points: [Pt]) -> [AXDataPoint] {
        points.map { AccessibleChart.point($0.date, $0.value, label: $0.partial ? "Partial day" : nil) }
    }

    func displayValue(_ pounds: Double) -> Double { metric == .weight ? store.weightUnit.value(pounds) : pounds }

    func highlighted(_ pts: [Pt]) -> Pt? {
        let full = pts.filter { !$0.partial }
        switch highlight {
        case .none: return nil
        case .latest: return pts.last
        case .max: return full.max { $0.value < $1.value }
        case .min: return full.min { $0.value < $1.value }
        }
    }

    func yDomain(_ v: [Double]) -> ClosedRange<Double> {
        let lo = v.min() ?? 0, hi = v.max() ?? 1
        if metric.style == .bars { return 0...(max(hi, 1) * 1.08) }
        let pad = max((hi - lo) * 0.15, metric == .weight ? 0.8 : 1)
        return (lo - pad)...(hi + pad)
    }

    func axisDates(_ s: [MetricPoint]) -> [Date] {
        let n = s.count
        guard n > 1 else { return s.map(\.date) }
        let step = n > 40 ? 14 : (n > 21 ? 7 : (n > 10 ? 4 : 2))
        // Bars are day-wide and centred at noon; label each day at its middle so the date sits under its own bar.
        return stride(from: n - 1 - (n > 10 ? 2 : 0), through: 0, by: -step).map { s[$0].date.addingTimeInterval(12 * 3600) }
    }

    func axisLabel(_ d: Double) -> String {
        switch metric {
        case .sleep: return "\(Int(d.rounded()))h"
        case .steps: return d >= 1000 ? "\(Fmt.one(d / 1000))k" : Fmt.n(d)
        default: return Fmt.n(d)
        }
    }

    func weightAverage(_ s: [MetricPoint]) -> [Pt] {
        guard let from = s.first(where: { $0.value != nil })?.date, let to = s.last(where: { $0.value != nil })?.date else { return [] }
        return store.body.weightAverage.filter { (from...to).contains($0.date) }.map { Pt(id: "a" + Clock.key($0.date), date: $0.date, value: displayValue($0.value), partial: false) }
    }
}
