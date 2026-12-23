import SwiftUI

// Streaming skeletons (live blocks, part 4). As soon as Coach's show_* call is known, the block's outline goes in
// its place: the real title, caption and column names from the spec, and shimmering placeholders where the data
// will be. Never a number from the data. The spec landing replaces the outline with the real block.
// Mockups: life-proto-openui shots/openui/streaming-1.png (outline) → streaming-2.png (filled).

/// A show_* block whose spec is known but not yet on screen (ChatEngine.skeletons).
struct BlockSkeleton: Identifiable {
    var callID: String
    var block: BlockSpec
    var id: String { callID }

    /// The metrics this block reads, for "Reading sleep and HRV…".
    var metrics: [Metric] {
        switch block {
        case .chart(let c): return [c.calendar?.metric ?? c.metric]
        case .table(let t): return t.metrics
        case .metricRow(let r): return r.metrics
        case .page(let p): return p.metric.map { [$0] } ?? []
        case .goals, .workout, .proposal: return []
        }
    }

    /// "Reading sleep and HRV…" for the working line while outlines are up.
    static func reading(_ skeletons: [BlockSkeleton]) -> String {
        var names: [String] = []
        for m in skeletons.flatMap(\.metrics) {
            let t = m.title == m.title.uppercased() ? m.title : m.title.lowercased()
            if !names.contains(t) { names.append(t) }
        }
        if names.isEmpty { return skeletons.contains { if case .workout = $0.block { true } else { false } } ? "Getting your workout…" : "Reading your data…" }
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return "Reading \(list)…"
    }
}

struct BlockSkeletonView: View {
    var skeleton: BlockSkeleton
    var body: some View {
        Group {
            switch skeleton.block {
            case .chart(let c):
                if let cal = c.calendar { CalendarSkeleton(spec: cal) } else { ChartSkeleton(spec: c) }
            case .table(let t): TableSkeleton(spec: t)
            case .metricRow(let r): MetricRowSkeleton(spec: r)
            case .workout(let w): WorkoutSkeleton(spec: w)
            case .goals, .page: PageSkeleton()
            case .proposal: EmptyView()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .transition(.opacity)
    }
}

// MARK: Pieces

/// A soft highlight sweeping across placeholder shapes. Still (no sweep) with Reduce Motion.
struct SkeletonShimmer: ViewModifier {
    @Environment(\.look) var look
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.overlay {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, (look.isGlass ? Color.white.opacity(0.75) : Color.white.opacity(0.07)), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.45)
                            .offset(x: g.size.width * (CGFloat(t) * 1.6 - 0.5))
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}

struct SkeletonBar: View {
    var width: CGFloat? = nil
    var height: CGFloat = 10
    @Environment(\.look) var look
    var body: some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous).fill(look.track)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .modifier(SkeletonShimmer())
    }
}

/// Bar heights for the placeholder plot: a fixed, calm pattern (not data).
private func placeholderHeight(_ i: Int) -> CGFloat { 0.45 + 0.35 * abs(sin(Double(i) * 1.7)) }

// MARK: Chart

struct ChartSkeleton: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: ChartSpec
    @Environment(\.look) var look

    var body: some View {
        Panel(padding: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(spec.metric.title).font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                SkeletonBar(width: 110, height: 9)
            }
            Text(caption).font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            plot.frame(height: 150, alignment: .bottom).padding(.top, 10)
        }
    }

    /// The parts of ChartBlock's caption that come from the spec (no target or data numbers).
    var caption: String {
        var text = "Last \(spec.days) days"
        if spec.compare == .normal || spec.metric.style == .line { text += " · band: your normal" }
        else if spec.compare == .previous_period { text += " · against the \(spec.days) before" }
        return text
    }

    @ViewBuilder var plot: some View {
        let count = min(max(spec.days, 7), 14)
        if spec.metric.style == .bars {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(look.track)
                        .frame(height: 140 * placeholderHeight(i))
                }
            }
            .modifier(SkeletonShimmer())
        } else {
            // Line metrics: the band where "your normal" will sit, and a quiet baseline.
            VStack(spacing: 0) {
                Spacer()
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(look.track).frame(height: 44)
                    .modifier(SkeletonShimmer())
                Spacer()
                Rectangle().fill(look.rule).frame(height: 0.5)
            }
        }
    }
}

// MARK: Table

struct TableSkeleton: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    var spec: TableSpec
    var rows = 3
    @Environment(\.look) var look

    var colWidth: CGFloat { spec.metrics.count > 2 ? 66 : 84 }

    var body: some View {
        Panel(padding: 16) {
            HStack {
                Text("Every day").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Text("last \(spec.days)").font(typeScale.label).foregroundStyle(look.faint)
                Spacer()
            }
            .padding(.bottom, 8)
            HStack {
                Text("Day").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(spec.metrics) { m in
                    Text(m.short + (m.displayUnit(store.weightUnit).isEmpty || m == .sleep || m == .steps || m == .calories ? "" : " (\(m.displayUnit(store.weightUnit)))"))
                        .frame(width: colWidth, alignment: .trailing)
                }
            }
            .font(typeScale.caption).foregroundStyle(look.faint)
            .padding(.bottom, 6)
            Rule()
            ForEach(0..<rows, id: \.self) { _ in
                HStack {
                    SkeletonBar(width: 84, height: 9).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(spec.metrics) { _ in SkeletonBar(width: 50, height: 9).frame(width: colWidth, alignment: .trailing) }
                }
                .padding(.vertical, 14)
                Rule()
            }
        }
    }
}

// MARK: Tiles, workout, page, calendar

struct MetricRowSkeleton: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: MetricRowSpec
    @Environment(\.look) var look

    var body: some View {
        let cols = spec.metrics.count > 2 ? 2 : spec.metrics.count
        Panel(padding: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .topLeading), count: max(1, cols)), spacing: 16) {
                ForEach(spec.metrics) { m in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(m.title).font(typeScale.label).foregroundStyle(look.mute)
                        SkeletonBar(width: 74, height: 18)
                        SkeletonBar(height: 6)
                    }
                }
            }
        }
    }
}

struct WorkoutSkeleton: View {
    @EdenTypography private var fontScale
    var spec: WorkoutCardSpec
    @Environment(\.look) var look

    var body: some View {
        Panel(padding: 16) {
            Text(spec.routine).font(.system(size: 20 * fontScale, design: .serif)).foregroundStyle(look.ink)
            SkeletonBar(width: 140, height: 9).padding(.top, 6)
            ForEach(0..<3, id: \.self) { i in
                HStack {
                    SkeletonBar(width: 120 + CGFloat(i * 18), height: 9)
                    Spacer()
                    SkeletonBar(width: 56, height: 9)
                }
                .padding(.vertical, 12)
                if i < 2 { Rule() }
            }
        }
    }
}

struct PageSkeleton: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(look.track).frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 6) {
                Text("Open full page").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                SkeletonBar(width: 150, height: 8)
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .relaySurface(radius: 16)
    }
}

struct CalendarSkeleton: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: CalendarSpec
    @Environment(\.look) var look
    var body: some View {
        Panel(padding: 16) {
            Text(spec.metric.title).font(typeScale.bodyMedium).foregroundStyle(look.ink)
            SkeletonBar(width: 160, height: 9).padding(.top, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 10) {
                ForEach(0..<min(spec.days, 35), id: \.self) { _ in
                    Circle().fill(look.track).frame(height: 30)
                }
            }
            .modifier(SkeletonShimmer())
            .padding(.top, 14)
        }
    }
}
