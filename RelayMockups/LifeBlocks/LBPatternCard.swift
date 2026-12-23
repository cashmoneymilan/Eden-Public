import SwiftUI
import Charts

/// One pattern found in the tracker's own nights: late bedtimes against hours asleep. Computed from the last 30
/// nights with sleep data; shown only with at least 14 nights, 4 on each side of 11 PM and a clear difference.
/// Otherwise the block is absent.
struct LBBedtimePattern {
    struct Night: Identifiable { var id: DayKey; var bedHour: Double; var sleep: Double }

    static let minNights = 14
    static let cutoff = 23.0
    static let short = 7.0

    var nights: [Night]
    var late: [Night]
    var early: [Night]
    var lateShort: Int
    var earlyShort: Int

    var lateRate: Double { Double(lateShort) / Double(late.count) }
    var earlyRate: Double { Double(earlyShort) / Double(early.count) }
    func average(_ ns: [Night]) -> Double { ns.map(\.sleep).reduce(0, +) / Double(ns.count) }

    @MainActor static func find(_ store: AppStore) -> LBBedtimePattern? {
        let cal = store.clock.calendar
        let nights = store.body.days.suffix(30).filter { $0.sleepHours > 0 }.map { d -> Night in
            let c = cal.dateComponents([.hour, .minute], from: d.bedtime)
            var h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
            if h < 12 { h += 24 }
            return Night(id: d.day, bedHour: h, sleep: d.sleepHours)
        }
        guard nights.count >= minNights else { return nil }
        let late = nights.filter { $0.bedHour >= cutoff }, early = nights.filter { $0.bedHour < cutoff }
        guard late.count >= 4, early.count >= 4 else { return nil }
        let p = LBBedtimePattern(nights: nights, late: late, early: early,
                                 lateShort: late.filter { $0.sleep < short }.count,
                                 earlyShort: early.filter { $0.sleep < short }.count)
        guard p.lateRate - p.earlyRate >= 0.25 else { return nil }
        return p
    }
}

struct LBPatternCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if let p = LBBedtimePattern.find(store) { card(p) }
    }

    func card(_ p: LBBedtimePattern) -> some View {
        let verdict = p.lateRate >= 0.5 ? "In bed after 11, you usually sleep under 7 hours."
                                        : "In bed after 11, you sleep under 7 hours more often."
        var detail = "\(p.lateShort) of \(p.late.count) nights in bed after 11 PM ended under 7 hours, against \(p.earlyShort) of \(p.early.count) nights before 11. That's \(Fmt.hm(p.average(p.late))) against \(Fmt.hm(p.average(p.early))) on average, over the last \(p.nights.count) nights."
        let lights = store.plannedLightsOut
        if store.isEvening(at: store.now), lights > store.clock.now, store.clock.calendar.component(.hour, from: lights) < 23,
           store.clock.calendar.component(.hour, from: lights) >= 18 {
            detail += " Lights out \(Clock.time(lights)) tonight keeps you on the good side."
        }
        return VStack(alignment: .leading, spacing: 12) {
            LBProvenance(text: "Eden noticed this · from your last \(p.nights.count) nights")
            Text(verdict).font(.system(size: 24, design: .serif)).foregroundStyle(look.ink).lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail).font(TypeScale.body).foregroundStyle(look.ink.opacity(0.82)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Panel(padding: 16) {
                Text("Time in bed vs. hours asleep").font(TypeScale.secondary).foregroundStyle(look.mute)
                LBBedtimeChart(nights: p.nights).padding(.top, 12)
                HStack(spacing: 16) {
                    legend(look.amber, "Under 7 h")
                    legend(look.ink.opacity(0.55), "7 h or more")
                    Spacer()
                }
                .padding(.top, 12)
                Text("\(p.nights.count) nights · bedtime and sleep from your tracker")
                    .font(TypeScale.label).foregroundStyle(look.faint).padding(.top, 10)
            }
        }
    }

    func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(TypeScale.label).foregroundStyle(look.mute) }
    }
}

/// Bedtime (hours after the evening's midnight-24) against hours asleep; dashed lines at 11 PM and 7 h.
struct LBBedtimeChart: View {
    var nights: [LBBedtimePattern.Night]
    @Environment(\.look) var look

    var body: some View {
        let xs = nights.map(\.bedHour), ys = nights.map(\.sleep)
        let lo = min(xs.min() ?? 22, LBBedtimePattern.cutoff) - 0.2, hi = max(xs.max() ?? 24, LBBedtimePattern.cutoff) + 0.2
        let ylo = min(ys.min() ?? 6, LBBedtimePattern.short) - 0.2, yhi = max(ys.max() ?? 8, LBBedtimePattern.short) + 0.2
        let xMarks = stride(from: (lo * 2).rounded(.up) / 2, through: hi, by: 0.5).map { $0 }
        let yMarks = stride(from: (ylo * 2).rounded(.up) / 2, through: yhi, by: 0.5).map { $0 }
        Chart {
            RuleMark(x: .value("11 PM", LBBedtimePattern.cutoff)).foregroundStyle(look.faint)
                .lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            RuleMark(y: .value("7 h", LBBedtimePattern.short)).foregroundStyle(look.faint)
                .lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            ForEach(nights) { n in
                PointMark(x: .value("Bed", n.bedHour), y: .value("Sleep", n.sleep))
                    .symbolSize(60)
                    .foregroundStyle(n.sleep < LBBedtimePattern.short ? look.amber : look.ink.opacity(0.55))
            }
        }
        .chartXScale(domain: lo ... hi)
        .chartYScale(domain: ylo ... yhi)
        .chartXAxis {
            AxisMarks(values: xMarks.count > 5 ? xMarks.filter { $0 == $0.rounded() } : xMarks) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel {
                    if let h = v.as(Double.self) { Text(Self.clockLabel(h)).font(.system(size: 10)).foregroundStyle(look.faint) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: yMarks) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel {
                    if let h = v.as(Double.self) { Text(String(format: "%g h", h)).font(.system(size: 10)).foregroundStyle(look.faint) }
                }
            }
        }
        .frame(height: 150)
        .accessibilityLabel("Bedtime against hours asleep, \(nights.count) nights")
    }

    /// 22.5 → "10:30", 23 → "11 PM", 24 → "12 AM".
    static func clockLabel(_ h: Double) -> String {
        let total = Int((h * 60).rounded())
        let hour24 = (total / 60) % 24, minute = total % 60
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        if minute == 0 { return "\(hour12) \(hour24 < 12 ? "AM" : "PM")" }
        return "\(hour12):\(String(format: "%02d", minute))"
    }
}
