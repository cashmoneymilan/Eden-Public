import SwiftUI
import Charts

/// Line over a shaded "your normal" band (30-day mean ± 1 sd). Quiet axes, latest point marked.
struct BaselineChart: View {
    var points: [Sample.Point]
    var color: Color
    var height: CGFloat = 120
    var showAxis = true
    var unit = ""
    @Environment(\.look) var look

    var body: some View {
        let values = points.map(\.value)
        let mean = values.reduce(0, +) / Double(max(values.count, 1))
        let sd = sqrt(values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(values.count, 1)))
        let lo = (values.min() ?? 0) - sd * 0.8, hi = (values.max() ?? 1) + sd * 0.8
        Chart {
            RectangleMark(xStart: .value("s", points.first!.date), xEnd: .value("e", points.last!.date),
                          yStart: .value("lo", mean - sd), yEnd: .value("hi", mean + sd))
                .foregroundStyle(look.track.opacity(look.isGlass ? 0.7 : 0.9))
            ForEach(points) { p in
                LineMark(x: .value("Day", p.date), y: .value("Value", p.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
            if let last = points.last {
                PointMark(x: .value("Day", last.date), y: .value("Value", last.value))
                    .symbolSize(36)
                    .foregroundStyle(color)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis {
            if showAxis {
                // Weekly labels that stop short of the right edge, so none get truncated.
                AxisMarks(values: stride(from: points.count - 4, through: 0, by: -7).map { points[$0].date }) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: false)
                        .font(.system(size: 10)).foregroundStyle(look.faint)
                }
            }
        }
        .chartYAxis {
            if showAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                    AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
                }
            }
        }
        .frame(height: height)
    }
}

/// Simple vertical bars (strain, sleep), latest bar emphasised.
struct BarsChart: View {
    var points: [Sample.Point]
    var color: Color
    var height: CGFloat = 110
    var target: Double? = nil
    @Environment(\.look) var look
    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                BarMark(x: .value("Day", p.date, unit: .day), y: .value("Value", p.value), width: .ratio(0.55))
                    .foregroundStyle(i == points.count - 1 ? color : color.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(look.mute.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: height)
    }
}

/// Raw weigh-ins as dots + 7-day average line.
struct WeightChart: View {
    var raw: [Sample.Point]
    var avg: [Sample.Point]
    var height: CGFloat = 170
    @Environment(\.look) var look
    var body: some View {
        Chart {
            ForEach(raw) { p in
                PointMark(x: .value("Day", p.date), y: .value("lb", p.value))
                    .symbolSize(14)
                    .foregroundStyle(look.mute.opacity(0.55))
            }
            ForEach(avg) { p in
                LineMark(x: .value("Day", p.date), y: .value("avg", p.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(look.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .chartYScale(domain: 176...185)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 14)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: height)
    }
}
