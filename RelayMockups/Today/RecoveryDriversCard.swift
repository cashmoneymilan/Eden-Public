import SwiftUI
import Charts
import Accessibility

struct RecoveryDriversCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        let drivers = Array(store.recoveryDrivers().prefix(3))
        let extent = max(4, drivers.map { abs($0.diff) }.max() ?? 4)
        Panel(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                if drivers.isEmpty {
                    Text(RecoveryDrivers.emptyMessage).font(typeScale.body).foregroundStyle(look.mute)
                } else {
                    ForEach(drivers, id: \.behaviour) { driver in
                        VStack(alignment: .leading, spacing: 8) {
                            let descriptor = AccessibleChart(
                                title: driver.behaviour, summary: driver.label,
                                xAxis: AXCategoricalDataAxisDescriptor(title: "Habit", categoryOrder: [driver.behaviour]),
                                yAxis: AccessibleChart.valueAxis("Recovery difference", range: -extent...extent, unit: "points"),
                                series: [.init(name: "Recovery difference", continuous: false,
                                               points: [AXDataPoint(x: driver.behaviour, y: driver.diff)])]
                            )
                            Text(driver.label).font(typeScale.label).foregroundStyle(look.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                            Chart {
                                BarMark(xStart: .value("No difference", 0), xEnd: .value("Recovery difference", driver.diff),
                                        y: .value("Habit", driver.behaviour))
                                    .foregroundStyle(driver.diff > 0 ? look.accentInk : look.amber)
                                RuleMark(x: .value("No difference", 0)).foregroundStyle(look.faint)
                            }
                            .chartXScale(domain: -extent...extent)
                            .chartXAxis(.hidden).chartYAxis(.hidden)
                            .frame(height: 12)
                            .accessibilityElement()
                            .accessibilityLabel(driver.label)
                            .accessibilityChartDescriptor(descriptor)
                        }
                    }
                }
                Text(RecoveryDrivers.footer).font(typeScale.caption).foregroundStyle(look.mute)
            }
        }
    }
}
