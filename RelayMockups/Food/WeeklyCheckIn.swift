import SwiftUI
import Charts

/// F4: the Monday food check-in, computed from the diary and weigh-ins.
///
/// - Week = the seven days before today (Monday → last Monday–Sunday).
/// - A day counts when breakfast, lunch and dinner are logged (`FoodModel.isComplete`).
/// - Expenditure = average intake on complete days + the weekly change in the 7-day average weight × 500
///   (about 3,500 kcal per lb, spread over 7 days).
/// - Proposal = expenditure + goal × 500, rounded to 10, moved at most 200 kcal a week. Carbs absorb the change.
struct WeeklyReport {
    struct DayMark: Identifiable { var id: DayKey { key }; var key: DayKey; var date: Date; var complete: Bool; var logged: Bool; var kcal: Double }
    var days: [DayMark]
    var weekTitle: String
    var avgIntake: Double?
    var trendStart: Double?
    var trendEnd: Double?
    var goalRate: Double
    var current: FoodModel.Targets
    var raw: [(date: Date, value: Double)]
    var avg: [(date: Date, value: Double)]

    var completeCount: Int { days.filter(\.complete).count }
    var trendChange: Double? { guard let a = trendStart, let b = trendEnd else { return nil }; return b - a }
    var expenditure: Double? {
        guard let i = avgIntake, let c = trendChange, completeCount >= 3 else { return nil }
        return i - c * 500
    }
    var proposedKcal: Double? {
        guard let e = expenditure else { return nil }
        let ideal = ((e + goalRate * 500) / 10).rounded() * 10
        return max(1500, min(current.kcal + 200, max(current.kcal - 200, ideal)))
    }
    /// nil when there's not enough data or the change would be under 50 kcal.
    var proposal: FoodModel.Targets? {
        guard let k = proposedKcal, abs(k - current.kcal) >= 50 else { return nil }
        var t = current
        t.carbs = max(50, (current.carbs + (k - current.kcal) / 4).rounded())
        t.kcal = k
        return t
    }

    init(store: AppStore) {
        let clock = store.clock, food = store.food
        days = (-7 ... -1).map { o in
            let key = clock.key(o)
            return DayMark(key: key, date: clock.day(o), complete: food.isComplete(key), logged: !food.entries(on: key).isEmpty,
                           kcal: food.totals(on: key).kcal)
        }
        weekTitle = Clock.format(clock.day(-7), "MMM d") + " – " + Clock.format(clock.day(-1), "MMM d")
        let complete = days.filter(\.complete)
        avgIntake = complete.isEmpty ? nil : complete.map(\.kcal).reduce(0, +) / Double(complete.count)
        let a = store.body.weightAverage
        trendEnd = a.last { $0.date <= clock.day(-1) }?.value
        trendStart = a.last { $0.date <= clock.day(-8) }?.value
        goalRate = food.goalRate
        current = food.targets
        let since = clock.day(-28)
        raw = store.body.weights.filter { $0.date >= since }
        avg = a.filter { $0.date >= since }
    }
}

/// The check-in screen. Push it, or present it with `WeeklyCheckInCard`.
struct WeeklyCheckInView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    var closable = false
    @State private var undo: (() -> Void)?

    var body: some View {
        let r = WeeklyReport(store: store)
        let decided = store.food.weeklyCheckIns[store.todayKey]
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    DetailHeader(title: "Weekly check-in", subtitle: "Week of \(r.weekTitle)")
                    if closable {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink).frame(width: 40, height: 40)
                                .edenTapTarget(width: 40, height: 40)
                        }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Close")
                    }
                }
                weight(r)
                daysPanel(r)
                numbers(r)
                proposal(r, decided: decided)
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
        .task {
            if Variant.current == .b, LaunchArgs.has("--demo-weekly"), LaunchArgs.has("--approve") {
                try? await Task.sleep(for: .milliseconds(900))
                let report = WeeklyReport(store: store)
                if let targets = report.proposal { decide(report, accepted: true, new: targets) }
            }
        }
    }

    // MARK: Weight

    func weight(_ r: WeeklyReport) -> some View {
        Panel {
            HStack(alignment: .firstTextBaseline) {
                Text("Weight trend").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text("7-day average").font(typeScale.caption).foregroundStyle(look.faint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(r.trendEnd.map { store.weightUnit.number($0) } ?? "–").font(typeScale.serifBig).foregroundStyle(look.ink)
                Text(store.weightUnit.symbol).font(typeScale.secondary).foregroundStyle(look.mute)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    if let c = r.trendChange {
                        Text("\(c <= 0 ? "▼" : "▲") \(store.weightUnit.show(abs(c))) this week")
                            .font(.system(size: 14 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    Text("Goal \(r.goalRate <= 0 ? "▼" : "▲") \(store.weightUnit.show(abs(r.goalRate))) a week")
                        .font(typeScale.caption).foregroundStyle(look.mute)
                }
            }
            CheckInWeightChart(raw: r.raw, avg: r.avg, goalRate: r.goalRate).padding(.top, 12)
            HStack(spacing: 14) {
                legend(dot: true, "Weigh-ins")
                legend(dot: false, "7-day average")
                HStack(spacing: 5) {
                    Rectangle().fill(look.mute).frame(width: 14, height: 1).overlay(Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: [2, 2])).foregroundStyle(look.mute))
                    Text("Goal pace").font(typeScale.caption).foregroundStyle(look.faint)
                }
            }
            .padding(.top, 8)
        }
    }

    func legend(dot: Bool, _ t: String) -> some View {
        HStack(spacing: 5) {
            if dot { Circle().fill(look.mute.opacity(0.6)).frame(width: 5, height: 5) }
            else { Capsule().fill(look.ink).frame(width: 14, height: 2) }
            Text(t).font(typeScale.caption).foregroundStyle(look.faint)
        }
    }

    // MARK: Days

    func daysPanel(_ r: WeeklyReport) -> some View {
        Panel {
            Text("Days that count").font(typeScale.bodyMedium).foregroundStyle(look.ink)
            HStack(spacing: 0) {
                ForEach(r.days) { d in
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().fill(d.complete ? look.accent : .clear)
                            if !d.complete {
                                Circle().strokeBorder(look.faint, style: StrokeStyle(lineWidth: 1.3, dash: [3, 3]))
                            } else {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(look.onAccent)
                            }
                        }
                        .frame(width: 30, height: 30)
                        Text(Clock.format(d.date, "EEEEE")).font(typeScale.caption).foregroundStyle(look.mute)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 14)
            Text(daysText(r)).font(typeScale.label).foregroundStyle(look.mute).padding(.top, 12)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func daysText(_ r: WeeklyReport) -> String {
        var s = "\(r.completeCount) of 7 days are complete. A day counts when breakfast, lunch and dinner are logged."
        let partial = r.days.filter { !$0.complete }
        if !partial.isEmpty {
            let names = partial.map { Clock.format($0.date, "EEEE") }
            s += " " + (names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!)
                + (partial.count == 1 ? " is" : " are") + " left out rather than guessed."
        }
        return s
    }

    // MARK: Numbers

    func numbers(_ r: WeeklyReport) -> some View {
        Panel(padding: 16) {
            Line(symbol: "flame", symbolColor: Domain.calories(look), title: "Average intake", detail: "\(r.completeCount) complete days") {
                Value(text: r.avgIntake.map(grouped) ?? "–", unit: "kcal")
            }
            Rule(inset: 34)
            Line(symbol: "bolt.heart", symbolColor: look.mute, title: "Expenditure estimate", detail: "From intake and weight") {
                Value(text: r.expenditure.map(grouped) ?? "–", unit: "kcal")
            }
            Rule(inset: 34)
            Text(expenditureText(r)).font(typeScale.label).foregroundStyle(look.mute)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12).padding(.horizontal, 2)
        }
    }

    func expenditureText(_ r: WeeklyReport) -> String {
        guard let i = r.avgIntake, let c = r.trendChange, let e = r.expenditure else {
            return "There aren't enough complete days or weigh-ins this week to estimate what you burn."
        }
        let dir = c <= 0 ? "fell" : "rose"
        let gap = abs(c) * 500
        return "You ate about \(grouped(i)) kcal a day, and your average weight \(dir) \(store.weightUnit.show(abs(c))). "
            + "That change suggests you \(c <= 0 ? "burned" : "ate") about \(grouped(gap)) a day more than you \(c <= 0 ? "ate" : "burned"). "
            + "That puts what you burn near \(grouped(e)) kcal a day. It's an estimate and it settles over a few weeks."
    }

    // MARK: Proposal

    @ViewBuilder
    func proposal(_ r: WeeklyReport, decided: String?) -> some View {
        if let decided {
            InlineCoachNote(text: decided == "accepted"
                            ? "Done. New targets apply from today: \(grouped(store.food.targets.kcal)) kcal, protein \(grouped(store.food.targets.protein)) g. Past days keep their old targets."
                            : "Done. Targets stay at \(grouped(store.food.targets.kcal)) kcal. Eden will look again next Monday.",
                            actions: undo.map { u in [("Undo", { withAnimation(reduceMotion ? nil : .default) { u() }; undo = nil; store.capture.dismissToast() })] } ?? [])
        } else if let new = r.proposal, r.expenditure != nil {
            let old = r.current
            let goalText = store.weightUnit.show(abs(r.goalRate))
            Text(new.kcal < old.kcal
                 ? "You're losing slower than your goal of \(goalText) a week. A small trim keeps you on pace without touching protein."
                 : "You're losing faster than your goal of \(goalText) a week. A little more food keeps the pace steady and protects training.")
                .font(.system(size: 20 * fontScale, design: .serif)).foregroundStyle(look.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            TargetChangeCard(
                rows: [("Calories", grouped(old.kcal), grouped(new.kcal)),
                       ("Protein", "\(grouped(old.protein)) g", "\(grouped(new.protein)) g"),
                       ("Carbs", "\(grouped(old.carbs)) g", "\(grouped(new.carbs)) g"),
                       ("Fat", "\(grouped(old.fat)) g", "\(grouped(new.fat)) g")],
                note: targetReason(r),
                onDecline: { decide(r, accepted: false, new: nil) },
                onApprove: { decide(r, accepted: true, new: new) })
        } else {
            InlineCoachNote(text: r.expenditure == nil
                            ? "Not enough complete days to suggest a change this week. Targets stay as they are."
                            : "You're on pace for your goal. Targets stay at \(grouped(r.current.kcal)) kcal.",
                            actions: [("Done", { decide(r, accepted: false, new: nil) })])
        }
    }

    private func targetReason(_ r: WeeklyReport) -> String {
        let e = r.expenditure ?? 0
        return "Expenditure \(grouped(e)) \(r.goalRate < 0 ? "−" : "+") \(grouped(abs(r.goalRate) * 500)) for your goal"
                    + (abs((r.proposedKcal ?? 0) - ((e + r.goalRate * 500) / 10).rounded() * 10) > 1 ? ", moved at most 200 kcal a week" : "")
                    + ". The change comes from carbs; protein and fat stay. Past days keep their old targets."
    }

    func decide(_ r: WeeklyReport, accepted: Bool, new: FoodModel.Targets?) {
        let day = store.todayKey
        let record = CheckInRecord(day: day, weekTitle: r.weekTitle, completeDays: r.completeCount, avgIntake: r.avgIntake ?? 0,
                                   trendChange: r.trendChange ?? 0, expenditure: r.expenditure ?? 0,
                                   oldKcal: r.current.kcal, newKcal: new?.kcal ?? r.current.kcal, accepted: accepted, reason: store.usesLiveData ? targetReason(r) : nil)
        let applied = withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.86)) {
            store.chat.perform(.weeklyCheckIn(record: record, targets: accepted ? new : nil))
        }
        guard let applied else { return }
        let revert = applied.undo
        undo = revert
        store.capture.showToast(Toast(title: accepted ? "Targets updated" : "Targets kept",
                                      detail: accepted ? "\(grouped(r.current.kcal)) → \(grouped(new?.kcal ?? 0)) kcal" : nil,
                                      undo: revert))
    }
}

/// Consequential change: old → new, amber frame, Not now / Approve. Never auto-saves. (Like `ChangeCard`, with actions.)
struct TargetChangeCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var rows: [(String, String, String)]
    var note: String
    var onDecline: () -> Void
    var onApprove: () -> Void
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(look.amber).frame(width: 7, height: 7)
                Text("Needs your OK · changes targets").font(typeScale.label).foregroundStyle(look.amber)
            }
            Text("Targets from today").font(typeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(rows[i].0).font(typeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Text(rows[i].1).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.faint)
                            .strikethrough(rows[i].1 != rows[i].2, color: look.faint)
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)).foregroundStyle(look.faint)
                        Text(rows[i].2).font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                            .frame(minWidth: 64, alignment: .trailing)
                    }
                    .padding(.vertical, 9)
                    if i < rows.count - 1 { Rule() }
                }
            }
            .padding(.top, 8)
            Text(note).font(typeScale.label).foregroundStyle(look.mute).padding(.top, 10)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Keep current", action: onDecline).buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Approve", action: onApprove).buttonStyle(RelayButton(kind: .primary, full: true))
            }
            .padding(.top, 16)
        }
        .padding(18)
        .relaySurface(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.amber.opacity(0.55), lineWidth: 1))
    }
}

/// Weigh-in dots, the 7-day average line and a dashed goal-pace line from four weeks ago.
struct CheckInWeightChart: View {
    @Environment(AppStore.self) private var store
    var raw: [(date: Date, value: Double)]
    var avg: [(date: Date, value: Double)]
    var goalRate: Double
    @Environment(\.look) var look
    var body: some View {
        let raw = raw.map { (date: $0.date, value: store.weightUnit.value($0.value)) }
        let avg = avg.map { (date: $0.date, value: store.weightUnit.value($0.value)) }
        let goalRate = store.weightUnit.value(goalRate)
        let all = raw.map(\.value) + avg.map(\.value)
        let lo = (all.min() ?? 170) - 0.8, hi = (all.max() ?? 190) + 0.8
        let start = avg.first
        let end = avg.last
        let goal: [(date: Date, value: Double)] = start.flatMap { start in
            end.map { end in
                let weeks = end.date.timeIntervalSince(start.date) / (7 * 86_400)
                return [start, (end.date, start.value + goalRate * weeks)]
            }
        } ?? []
        let title = "Weekly weight check-in"
        let unit = store.weightUnit.symbol
        let summary = EdenAccessibilityLabels.chart(
            end == nil ? title : "Seven-day average weight", latest: end?.value ?? raw.last?.value, unit: unit
        )
        let dates = (raw + avg).map(\.date)
        let fallbackDate = Date.now
        let values = all + goal.map(\.value)
        let descriptor = AccessibleChart(
            title: title, summary: summary,
            xAxis: AccessibleChart.dateAxis((dates.min() ?? fallbackDate)...(dates.max() ?? fallbackDate)),
            yAxis: AccessibleChart.valueAxis("Weight", range: min(values.min() ?? lo, lo)...max(values.max() ?? hi, hi), unit: unit),
            series: [
                .init(name: "Weigh-ins", continuous: false, points: raw.map { AccessibleChart.point($0.date, $0.value) }),
                .init(name: "Seven-day average", continuous: true, points: avg.map { AccessibleChart.point($0.date, $0.value) }),
                .init(name: "Goal pace", continuous: true, points: goal.map { AccessibleChart.point($0.date, $0.value) })
            ]
        )
        Chart {
            ForEach(raw.indices, id: \.self) { i in
                PointMark(x: .value("Day", raw[i].date), y: .value(store.weightUnit.symbol, raw[i].value))
                    .symbolSize(14).foregroundStyle(look.mute.opacity(0.55))
            }
            ForEach(avg.indices, id: \.self) { i in
                LineMark(x: .value("Day", avg[i].date), y: .value(store.weightUnit.symbol, avg[i].value), series: .value("s", "avg"))
                    .interpolationMethod(.monotone).foregroundStyle(look.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            ForEach(goal.indices, id: \.self) { i in
                LineMark(x: .value("Day", goal[i].date), y: .value(unit, goal[i].value), series: .value("s", "goal"))
                    .foregroundStyle(look.mute).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let end {
                PointMark(x: .value("Day", end.date), y: .value(unit, end.value)).symbolSize(36).foregroundStyle(look.ink)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: 150)
        .accessibilityElement()
        .accessibilityLabel(summary)
        .accessibilityChartDescriptor(descriptor)
    }
}

/// The Monday card. Drop it anywhere (Food, Do): `if store.weeklyCheckInDue { WeeklyCheckInCard() }`.
/// Tapping it opens the check-in as a sheet.
struct WeeklyCheckInCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var open = false

    var body: some View {
        let r = WeeklyReport(store: store)
        Button { open = true } label: {
            HStack(alignment: .top, spacing: 12) {
                OrbView(state: r.proposal == nil ? .idle : .needs, size: 26).padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weekly food check-in").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                    Text(summary(r)).font(typeScale.secondary).foregroundStyle(look.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint).padding(.top, 4)
            }
            .padding(16)
            .relaySurface(radius: 18)
            .overlay {
                if r.proposal != nil {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(look.amber.opacity(0.45), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task {
            if Variant.current == .b, LaunchArgs.has("--demo-weekly") {
                try? await Task.sleep(for: .milliseconds(900))
                open = true
            }
        }
        .sheet(isPresented: $open) {
            WeeklyCheckInView(closable: true).protoSheet(look, store: store).presentationDetents([.large])
        }
    }

    func summary(_ r: WeeklyReport) -> String {
        var s = "\(r.completeCount) complete days"
        if let c = r.trendChange { s += ", trend \(c <= 0 ? "down" : "up") \(store.weightUnit.show(abs(c)))" }
        if let p = r.proposal { s += ". Eden suggests \(grouped(p.kcal)) kcal." } else { s += ". No change needed." }
        return s
    }
}
