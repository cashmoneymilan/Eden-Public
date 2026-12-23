import Accessibility
import SwiftUI

/// Describes the displayed series, with the same units and time scale as the visual chart.
struct AccessibleChart: AXChartDescriptorRepresentable {
    struct Series {
        var name: String
        var continuous: Bool
        var points: [AXDataPoint]
    }

    var title: String
    var summary: String
    var xAxis: AXDataAxisDescriptor
    var yAxis: AXNumericDataAxisDescriptor
    var series: [Series]

    func makeChartDescriptor() -> AXChartDescriptor {
        AXChartDescriptor(title: title, summary: summary, xAxis: xAxis, yAxis: yAxis, additionalAxes: [],
                          series: series.filter { !$0.points.isEmpty }.map {
                              AXDataSeriesDescriptor(name: $0.name, isContinuous: $0.continuous, dataPoints: $0.points)
                          })
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let updated = makeChartDescriptor()
        descriptor.title = updated.title
        descriptor.summary = updated.summary
        descriptor.xAxis = updated.xAxis
        descriptor.yAxis = updated.yAxis
        descriptor.series = updated.series
    }

    static func dateAxis(_ range: ClosedRange<Date>, timeZone: TimeZone = .current) -> AXNumericDataAxisDescriptor {
        AXNumericDataAxisDescriptor(title: "Date", range: timestamp(range.lowerBound)...timestamp(range.upperBound),
                                    gridlinePositions: []) { value in
            Date(timeIntervalSinceReferenceDate: value).formatted(
                Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: timeZone)
            )
        }
    }

    static func valueAxis(_ title: String, range: ClosedRange<Double>, unit: String) -> AXNumericDataAxisDescriptor {
        AXNumericDataAxisDescriptor(title: title, range: range, gridlinePositions: []) {
            EdenAccessibilityLabels.measurement($0, unit: unit)
        }
    }

    static func point(_ date: Date, _ value: Double, label: String? = nil) -> AXDataPoint {
        AXDataPoint(x: timestamp(date), y: value, label: label)
    }

    private static func timestamp(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
}
