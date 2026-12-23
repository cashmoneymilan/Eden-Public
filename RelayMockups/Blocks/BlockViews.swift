import SwiftUI

// Renderers for the chat's generative UI. Each block reads the store when it draws; the spec only says what to show.
// Tapping a chart, tile, table or link drills down (see DrillDown.swift).

extension PageLinkSpec: Identifiable {
    var id: String { "\(page.rawValue)|\(metric?.rawValue ?? "")|\(day ?? "")|\(exercise ?? "")" }
}

private struct OpenDrillKey: EnvironmentKey { static let defaultValue: (PageLinkSpec) -> Void = { _ in } }
extension EnvironmentValues {
    /// Opens a drill-down sheet (set by the Coach sheet).
    var openDrill: (PageLinkSpec) -> Void {
        get { self[OpenDrillKey.self] }
        set { self[OpenDrillKey.self] = newValue }
    }
}

struct BlockView: View {
    var block: BlockSpec
    var body: some View {
        switch block {
        case .chart(let s):
            if let calendar = s.calendar { CalendarBlock(spec: calendar, actions: s.actions ?? []) }
            else { ChartBlock(spec: s) }
        case .metricRow(let s): MetricRowBlock(spec: s)
        case .table(let s): TableBlock(spec: s)
        case .workout(let s): WorkoutCardBlock(spec: s)
        case .goals(let s): GoalsBlock(spec: s)
        case .page(let s): PageLinkBlock(spec: s)
        case .proposal(let p): ProposalCardView(proposal: p)
        }
    }
}

// MARK: Chart

struct ChartBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: ChartSpec
    /// Optional host binding for a standalone drill-down. Stored answer blocks route by controlID.
    var controls: Binding<ChartControls?>? = nil
    var opensDetail = true
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.openDrill) var openDrill
    @State private var localControls: ChartControls?

    private var overrides: ChartControls? {
        if let controls { return controls.wrappedValue }
        if let id = spec.controlID { return store.chat.chartControls(for: id) }
        return localControls
    }

    private var effectiveSpec: ChartSpec { spec.effectiveSpec(overrides: overrides) }

    private func change(_ edit: (inout ChartControls) -> Void) {
        var value = ChartControls(spec: effectiveSpec)
        edit(&value)
        let saved: ChartControls? = spec.effectiveSpec(overrides: value) == spec ? nil : value
        if let controls { controls.wrappedValue = saved }
        else if spec.controlID != nil { store.chat.updateChartControls(value, for: spec) }
        else { localControls = saved }
    }

    var body: some View {
        let effective = effectiveSpec
        let m = effective.metric
        let data = ChartSeries(store: store, spec: effective)
        Panel(padding: 16) {
            HStack(alignment: .firstTextBaseline) {
                Menu {
                    Picker("Metric", selection: Binding(get: { effectiveSpec.metric }, set: { metric in change { $0.metric = metric } })) {
                        ForEach(metricFamily) { metric in Text(metric.title).tag(metric) }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(m.title).font(typeScale.bodyMedium).foregroundStyle(look.ink)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10 * fontScale, weight: .semibold)).foregroundStyle(look.mute)
                    }
                }
                .accessibilityLabel("Metric: \(m.title)")
                Spacer()
                Text(data.summary).font(.system(size: 13 * fontScale).monospacedDigit()).foregroundStyle(look.mute)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(caption(effective)).font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            MetricChart(metric: m, days: effective.days, compare: effective.compare, highlight: effective.highlight, height: 150)
                .padding(.top, 10)
                .contentShape(Rectangle())
                .onTapGesture { if opensDetail { openDetail(effective) } }
                .accessibilityAction(named: "Open full page") { if opensDetail { openDetail(effective) } }
            if effective.compare == .previous_period {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { legends(data) }
                    VStack(alignment: .leading, spacing: 6) { legends(data) }
                }
                .padding(.top, 10)
            }
            Picker("Range", selection: Binding(get: { effectiveSpec.days }, set: { days in change { $0.days = days } })) {
                ForEach(spec.rangeOptions, id: \.self) { days in
                    Text(days == 1 ? "Today" : "\(days) days").tag(days)
                }
            }
            .pickerStyle(.segmented)
            .padding(.top, 14)
            Toggle(isOn: Binding(get: { effectiveSpec.compare == .previous_period }, set: { on in
                change { $0.compare = on ? .previous_period : (spec.compare == .previous_period ? .none : spec.compare) }
            })) {
                Text(data.compareLabel).font(typeScale.secondary).foregroundStyle(look.ink)
            }
            .tint(look.accent)
            .padding(.top, 12)
            if effective != spec {
                Rule().padding(.top, 12)
                HStack(spacing: 6) {
                    Image(systemName: "iphone").font(.system(size: 11, weight: .medium))
                    Text("Updated on your phone · no ChatGPT").font(typeScale.caption)
                }
                .foregroundStyle(look.mute)
                .padding(.top, 10)
            }
            BlockActionRow(actions: spec.actions ?? [])
        }
        .contextMenu {
            if opensDetail { Button("Open full page", systemImage: "chart.xyaxis.line") { openDetail(effective) } }
            let pin = store.chat.pinned.first {
                (spec.controlID != nil && $0.controlID == spec.controlID) || $0.metric == m
            }
            Button(pin != nil ? "Unpin from Eden" : "Pin to Eden", systemImage: pin != nil ? "pin.slash" : "pin") {
                _ = store.chat.perform(pin.map { .unpinChart($0) } ?? .pinChart(effective))
            }
        }
    }

    private var metricFamily: [Metric] {
        spec.metric.family == .food ? [.calories, .protein, .carbs, .fat]
            : [.sleep, .hrv, .rhr, .recovery, .strain, .burned, .steps, .weight, .spo2, .respRate, .skinTemp]
    }

    private func openDetail(_ effective: ChartSpec) {
        openDrill(PageLinkSpec(page: .metric, metric: effective.metric))
    }

    private func caption(_ effective: ChartSpec) -> String {
        var text = "Last \(effective.days) days"
        if effective.compare == .normal || effective.metric.style == .line { text += " · band: your normal" }
        else if let target = store.metricTarget(effective.metric) { text += " · dashed: target \(effective.metric.formatWithUnit(target, weightUnit: store.weightUnit))" }
        else if effective.metric == .weight { text += " · dots: weigh-ins, line: 7-day average" }
        return text
    }

    @ViewBuilder private func legends(_ data: ChartSeries) -> some View {
        legend(previous: false, title: "Last \(data.spec.days) days", stats: data.stats, metric: data.spec.metric)
        legend(previous: true, title: "The \(data.spec.days) before", stats: data.previousStats, metric: data.spec.metric)
    }

    private func legend(previous: Bool, title: String, stats: MetricStats, metric: Metric) -> some View {
        HStack(spacing: 6) {
            if previous {
                Rectangle().fill(.clear).frame(width: 14, height: 1.2)
                    .overlay(ChartLegendLine().stroke(look.mute, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])))
            } else {
                RoundedRectangle(cornerRadius: 1.5).fill(metric.color(look).opacity(0.6)).frame(width: 8, height: 10)
            }
            Text(title).font(typeScale.caption).foregroundStyle(look.mute)
            Text(stats.count > 0 ? "avg \(metric.format(stats.mean, weightUnit: store.weightUnit))" : "no full days")
                .font(typeScale.caption.monospacedDigit()).foregroundStyle(look.ink)
        }
    }
}

private nonisolated struct ChartLegendLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: 0, y: rect.midY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

// MARK: Metric tiles

struct MetricRowBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: MetricRowSpec
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.openDrill) var openDrill

    var body: some View {
        let key = spec.day ?? store.todayKey
        let cols = spec.metrics.count > 2 ? 2 : spec.metrics.count
        Panel(padding: 16) {
            if key != store.todayKey, let d = Clock.date(fromKey: key) {
                Text(store.clock.relativeDay(d)).font(typeScale.caption).foregroundStyle(look.faint).padding(.bottom, 10)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .topLeading), count: max(1, cols)), spacing: 16) {
                ForEach(spec.metrics) { m in
                    Button { openDrill(PageLinkSpec(page: m == .weight ? .body : .metric, metric: m)) } label: { tile(m, key) }
                        .buttonStyle(.plain)
                }
            }
            BlockActionRow(actions: spec.actions ?? [])
        }
    }

    @ViewBuilder func tile(_ m: Metric, _ key: DayKey) -> some View {
        let v = store.metricValue(m, on: key)
        let target = store.metricTarget(m)
        let normal = store.metricNormal(m)
        let valueText = v.map { m == .sleep ? Fmt.hm($0.value) : m.format($0.value, weightUnit: store.weightUnit) } ?? "–"
        let unit: String? = (m == .sleep || m == .strain || m == .recovery) ? (m == .recovery ? "%" : nil) : (m == .steps ? nil : m.displayUnit(store.weightUnit))
        let note: String? = {
            guard let v else { return m == .weight ? "Not weighed yet" : "No data" }
            if let n = normal { return v.value < n.lo ? "Below your normal" : (v.value > n.hi ? "Above your normal" : "In your normal") }
            if v.partial { return "So far today" }
            return nil
        }()
        let good: Bool? = {
            guard let v, let n = normal, let up = m.higherIsBetter else { return nil }
            if v.value >= n.lo && v.value <= n.hi { return nil }
            return (v.value > n.hi) == up
        }()
        MiniStat(label: m.title, value: valueText, unit: unit,
                 target: target.map { m == .sleep ? Fmt.hm($0) : m.format($0, weightUnit: store.weightUnit) },
                 color: m.isFood || m == .sleep || m == .strain ? m.color(look) : nil,
                 progress: target.flatMap { t in v.map { $0.value / t } },
                 note: note, noteGood: good)
            .contentShape(Rectangle())
    }
}

// MARK: Table

struct TableBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: TableSpec
    var limit = 10
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.openDrill) var openDrill

    var body: some View {
        let series = spec.metrics.map { store.metricSeries($0, days: spec.days) }
        let rows = (0..<spec.days).reversed().map { i in (series[0][i].day, series[0][i].date, series.map { $0[i] }) }
        Panel(padding: 16) {
            HStack {
                Text("Every day").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Text("last \(spec.days)").font(typeScale.label).foregroundStyle(look.faint)
                Spacer()
            }
            .padding(.bottom, 8)
            HStack {
                Text("Day").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(spec.metrics) { m in Text(m.short + (m.displayUnit(store.weightUnit).isEmpty || m == .sleep || m == .steps || m == .calories ? "" : " (\(m.displayUnit(store.weightUnit)))")).frame(width: colWidth, alignment: .trailing) }
            }
            .font(typeScale.caption).foregroundStyle(look.faint)
            .padding(.bottom, 6)
            Rule()
            ForEach(Array(rows.prefix(limit).enumerated()), id: \.offset) { _, r in
                HStack {
                    Text(dayLabel(r.1)).font(typeScale.secondary).foregroundStyle(look.ink).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Array(r.2.enumerated()), id: \.offset) { i, p in
                        let m = spec.metrics[i]
                        Text(p.value.map { m.format($0, weightUnit: store.weightUnit) + (p.partial ? "*" : "") } ?? "–")
                            .font(.system(size: 15 * fontScale).monospacedDigit())
                            .foregroundStyle(p.value == nil ? look.faint : look.ink)
                            .frame(width: colWidth, alignment: .trailing)
                    }
                }
                .padding(.vertical, 8)
                Rule()
            }
            HStack {
                if rows.contains(where: { $0.2.contains { $0.partial } }) {
                    Text("* so far today").font(typeScale.caption).foregroundStyle(look.faint)
                }
                Spacer()
                if spec.days > limit {
                    Button { openDrill(PageLinkSpec(page: spec.metrics[0] == .weight ? .body : .metric, metric: spec.metrics[0])) } label: {
                        Text("All \(spec.days) days").font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 10)
            BlockActionRow(actions: spec.actions ?? [])
        }
    }

    var colWidth: CGFloat { spec.metrics.count > 2 ? 66 : 84 }

    func dayLabel(_ d: Date) -> String {
        let r = store.clock.relativeDay(d)
        return r == "Today" || r == "Yesterday" ? r : Clock.format(d, "EEE MMM d")
    }
}

// MARK: Page link

struct PageLinkBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: PageLinkSpec
    @Environment(\.look) var look
    @Environment(\.openDrill) var openDrill
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { openDrill(spec) } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(look.accentInk).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open full page").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                        Text(detail).font(typeScale.label).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
                }
                .padding(.horizontal, 16).padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !store.chat.visibleBlockActions(spec.actions ?? []).isEmpty {
                BlockActionRow(actions: spec.actions ?? [])
                    .padding(.horizontal, 16).padding(.bottom, 13)
            }
        }
        .relaySurface(radius: 16)
    }

    var detail: String {
        var t = DrillTitle.title(spec)
        if spec.page == .food_day, let d = spec.day.flatMap(Clock.date(fromKey:)) { t += " · " + store.clock.relativeDay(d) }
        if spec.page == .metric { t += " · chart and every day" }
        return t
    }

    var symbol: String {
        switch spec.page {
        case .metric: return spec.metric?.symbol ?? "chart.xyaxis.line"
        case .sleep: return "moon"
        case .body: return "scalemass"
        case .food_day: return "fork.knife"
        case .exercise, .exercise_library, .training_history: return "dumbbell"
        case .supplements: return "pills"
        case .plan: return "list.bullet"
        case .check_ins: return "face.smiling"
        case .week: return "calendar"
        }
    }
}
