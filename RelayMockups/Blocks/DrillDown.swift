import SwiftUI

/// The full page behind a chat block: a metric's chart and every day, or one of the app's existing pages.
struct DrillSheet: View {
    var spec: PageLinkSpec
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) var look

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.tint(look.ink) }
                }
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder var content: some View {
        switch spec.page {
        case .metric: if let m = spec.metric { MetricDetailPage(metric: m) } else { EmptyView() }
        case .sleep: SleepRecoveryView()
        case .body: BodyView()
        case .food_day: FoodDayView(day: spec.day ?? Clock.key(Date()))
        case .exercise: ExerciseDetailPage(name: spec.exercise ?? "")
        case .exercise_library: ExerciseLibraryPage()
        case .training_history: TrainingHistoryPage()
        case .supplements: CareSupplementsPage()
        case .plan: PlanPage()
        case .check_ins: CheckInHistoryPage()
        case .week: WeekStoryPage()
        }
    }
}

/// "Pull up all my strain numbers": the chart over everything the store holds, the summary, and every day.
struct MetricDetailPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var metric: Metric
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var controls: ChartControls?

    private var chartSpec: ChartSpec { ChartSpec(metric: metric, days: 30) }
    private var effectiveSpec: ChartSpec { chartSpec.effectiveSpec(overrides: controls) }
    private var selectedMetric: Metric { effectiveSpec.metric }

    var body: some View {
        let m = selectedMetric
        let all = store.metricSeries(m, days: effectiveSpec.days)
        let stats = store.metricStats(all)
        Page(spacing: 22) {
            DetailHeader(title: m.title, subtitle: "\(all.filter { $0.value != nil }.count) days of \(store.usesLiveData ? "data" : "sample data")").appear()
            HStack(spacing: 14) {
                Stat(label: "\(effectiveSpec.days)-day avg", value: stats.count > 0 ? m.format(stats.mean, weightUnit: store.weightUnit) : "–", unit: unitLabel)
                if let l = stats.latest { Stat(label: l.partial ? "Today so far" : "Latest", value: m.format(l.value, weightUnit: store.weightUnit), unit: unitLabel) }
                if let x = stats.max { Stat(label: "High", value: m.format(x.value, weightUnit: store.weightUnit), unit: unitLabel) }
            }
            .padding(.horizontal, 4)
            ChartBlock(spec: chartSpec, controls: $controls, opensDetail: false)
            if let link = related {
                NavigationLink { link.1 } label: { Line(symbol: m.symbol, title: link.0, chevron: true) }
                    .buttonStyle(.plain).padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Every day", detail: "newest first")
                VStack(spacing: 0) {
                    ForEach(all.reversed()) { p in
                        HStack {
                            Text(dayLabel(p.date)).font(typeScale.secondary).foregroundStyle(look.ink)
                            if p.partial { Text("so far").font(typeScale.caption).foregroundStyle(look.faint) }
                            Spacer()
                            if let v = p.value {
                                if let mark = marker(v) { Text(mark.0).font(typeScale.caption).foregroundStyle(mark.1) }
                                Text(m.format(v, weightUnit: store.weightUnit) + unitSuffix).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                            } else {
                                Text("No data").font(typeScale.caption).foregroundStyle(look.faint)
                            }
                        }
                        .padding(.vertical, 9)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    var unitLabel: String? { [.sleep, .strain, .steps, .skinTemp].contains(selectedMetric) ? nil : selectedMetric.displayUnit(store.weightUnit) }
    var unitSuffix: String {
        switch selectedMetric {
        case .recovery, .spo2: return "%"
        case .skinTemp: return "C"
        case .sleep, .strain, .steps: return ""
        default: return " \(selectedMetric.displayUnit(store.weightUnit))"
        }
    }

    func dayLabel(_ d: Date) -> String {
        let r = store.clock.relativeDay(d)
        return r == "Today" || r == "Yesterday" ? r : Clock.format(d, "EEE, MMM d")
    }

    /// "below normal" / "under target" next to a value, where the plan or "your normal" says something.
    func marker(_ v: Double) -> (String, Color)? {
        if let n = store.metricNormal(selectedMetric) {
            if v < n.lo { return ("below normal", selectedMetric.higherIsBetter == false ? look.good : look.amber) }
            if v > n.hi { return ("above normal", selectedMetric.higherIsBetter == false ? look.amber : look.good) }
            return nil
        }
        if let t = store.metricTarget(selectedMetric), selectedMetric == .protein || selectedMetric == .steps || selectedMetric == .sleep {
            return v >= t ? nil : ("under target", look.faint)
        }
        return nil
    }

    var related: (String, AnyView)? {
        switch selectedMetric {
        case .sleep, .recovery, .hrv, .rhr, .strain, .spo2, .respRate, .skinTemp: return ("Sleep & recovery page", AnyView(SleepRecoveryView()))
        case .calories, .protein, .carbs, .fat, .burned: return ("Today's food diary", AnyView(FoodDayView(day: store.todayKey)))
        case .weight: return ("Body page", AnyView(BodyView()))
        case .steps: return nil
        }
    }
}

/// The plan with today's ticks and where each item's tick comes from.
struct PlanPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Page(spacing: 22) {
            DetailHeader(title: "Your plan", subtitle: "\(store.care.commandments.count) items · tap to tick").appear()
            Panel(padding: 16) { CarePlanChecklist() }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "How each item ticks")
                VStack(spacing: 0) {
                    ForEach(Array(store.care.commandments.enumerated()), id: \.offset) { i, t in
                        Line(title: t, detail: store.chat.backing(for: t).title)
                        if i < store.care.commandments.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}
