import SwiftUI
import Charts

/// The page Ask was opened from. Its detail sentence (computed) would prefix the first question.
enum R2Context { case today, food }

/// Ask: Chat / Voice switch and history on top; then either the page's context (chip + suggestions) or Ask's home
/// (pinned charts that replace Trends, suggested questions). The composer sits at the bottom.
struct R2AskView: View {
    enum Mode { case sheet, tab }
    var mode: Mode
    var context: R2Context?
    var compact = false
    var onClose: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var voice = 0
    @State private var chipOn = true

    var body: some View {
        Group {
            if mode == .sheet && compact, let context {
                // Half-height sheet over a page: context first, nothing else.
                VStack(alignment: .leading, spacing: 18) {
                    topBar
                    contextBlock(context)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18).padding(.top, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(mode == .sheet ? AnyView(Color.clear) : AnyView(PageBackground()))
            } else {
                Page(spacing: 22) {
                    topBar.padding(.top, mode == .sheet ? 14 : 0)
                    homeTitle
                    pinned
                    suggestions
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            R2NavComposer(placeholder: compact ? "Ask about today's food" : (mode == .tab && context != nil && chipOn ? "Ask" : "Ask about your data"),
                       chip: mode == .tab && chipOn && !compact ? context.map(title) : nil)
            .padding(.horizontal, 14).padding(.bottom, 8).padding(.top, 6)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: Top bar

    var topBar: some View {
        HStack(spacing: 10) {
            if mode == .sheet {
                circle("xmark", "Close", action: onClose)
            } else {
                circle("clock.arrow.circlepath", "History")
            }
            Spacer(minLength: 0)
            Picker("Mode", selection: $voice) {
                Text("Chat").tag(0)
                Text("Voice").tag(1)
            }
            .pickerStyle(.segmented)
            .frame(width: 170)
            Spacer(minLength: 0)
            if mode == .sheet { circle("clock.arrow.circlepath", "History") } else { circle("square.and.pencil", "New chat") }
        }
    }

    func circle(_ symbol: String, _ label: String, action: @escaping () -> Void = {}) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .regular)).foregroundStyle(look.ink)
                .frame(width: 40, height: 40).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    // MARK: Context (sheet)

    func title(_ c: R2Context) -> String { c == .food ? "Today's food" : "Today" }

    func detail(_ c: R2Context) -> String {
        let m = store.totalsSoFar(store.todayKey), t = store.food.targets
        switch c {
        case .food:
            let meals = Set(store.foodSoFar(store.todayKey).map(\.meal)).count
            return "\(Fmt.n(m.kcal)) of \(Fmt.n(t.kcal)) kcal · protein \(Fmt.n(m.protein)) of \(Fmt.n(t.proteinFloor)) g · \(meals) \(meals == 1 ? "meal" : "meals") logged"
        case .today:
            guard let d = store.body.today else { return "Today so far" }
            return "Recovery \(Fmt.n(d.recovery))% · \(Fmt.hm(d.sleepHours)) asleep · \(Fmt.n(d.steps)) steps"
        }
    }

    func contextSuggestions(_ c: R2Context) -> [String] {
        let m = store.totalsSoFar(store.todayKey), t = store.food.targets
        let left = t.proteinFloor - m.protein
        var s: [String] = []
        if left > 0 { s.append("What gets me the \(Fmt.n(left)) g of protein left?") } else { s.append("Did I overshoot anything today?") }
        let kcalLeft = t.kcal - m.kcal
        s.append(kcalLeft > 150 ? "Plan dinner around \(Fmt.n(kcalLeft)) kcal" : "Which meal had the most fat?")
        s.append("How does today compare with my usual?")
        return s
    }

    func contextBlock(_ c: R2Context) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                AboutChip(text: title(c), onRemove: {})
                Text(detail(c)).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute).padding(.leading, 4)
            }
            VStack(spacing: 0) {
                let s = contextSuggestions(c)
                ForEach(s.indices, id: \.self) { i in
                    SuggestionLine(text: s[i])
                    if i < s.count - 1 { Rule(inset: 30) }
                }
            }
        }
    }

    // MARK: Home

    var homeTitle: some View {
        HStack(alignment: .center, spacing: 12) {
            OrbView(state: .idle, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("Ask").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                Text("Answers from your data · ChatGPT").font(TypeScale.subtitle).foregroundStyle(look.mute)
            }
            Spacer()
        }
    }

    var pinned: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Pinned", detail: "tap to open")
                NavigationLink(value: R2Dest.charts) {
                    Text("All charts").font(.system(size: 15)).foregroundStyle(look.accentInk)
                }
                .padding(.trailing, 4)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                PinnedWeightTile()
                PinnedSleepTile()
                PinnedHRVTile()
                PinnedProteinTile()
            }
        }
    }

    var suggestions: some View {
        let next = store.training.nextRoutine?.name ?? "my next workout"
        let all = ["Pull up all my strain numbers", "Does sleep affect my lifts?", "Start \(next) with me", "I'm adding magnesium at night"]
        // As a tab, the tab bar takes the room of one line.
        let s = mode == .tab ? [all[0], all[2], all[3]] : all
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Try asking")
            Panel(padding: 14) {
                ForEach(s.indices, id: \.self) { i in
                    SuggestionLine(text: s[i])
                    if i < s.count - 1 { Rule(inset: 30) }
                }
            }
        }
    }
}

// MARK: Pieces

struct AboutChip: View {
    var text: String
    var onRemove: () -> Void
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 6) {
            Text("About").font(.system(size: 13)).foregroundStyle(look.mute)
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(look.ink)
            Button(action: onRemove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(look.mute)
                    .frame(width: 18, height: 18).background(Circle().fill(look.track))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove context")
        }
        .padding(.leading, 12).padding(.trailing, 5).frame(height: 30)
        .background(Capsule().fill(look.accentSoft))
        .overlay(Capsule().strokeBorder(look.accent.opacity(0.35), lineWidth: 0.75))
    }
}

struct SuggestionLine: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .medium)).foregroundStyle(look.faint).frame(width: 20)
            Text(text).font(.system(size: 15)).foregroundStyle(look.ink).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

struct R2NavComposer: View {
    var placeholder: String
    /// The page context carried in from the last page, shown as a removable token in the field.
    var chip: String? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            if let chip { AboutChip(text: chip, onRemove: {}).padding(.leading, -8) }
            Text(placeholder).font(TypeScale.body).foregroundStyle(look.faint)
            Spacer()
            Image(systemName: "mic").font(.system(size: 17)).foregroundStyle(look.mute).frame(width: 34, height: 34)
            Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(look.isGlass ? Color.white : Color.black)
                .frame(width: 34, height: 34)
                .background(Circle().fill(look.ink.opacity(0.35)))
        }
        .padding(.leading, 18).padding(.trailing, 7).frame(height: 50)
        .glassEffect(.regular, in: .capsule)
    }
}

/// A small chart tile pinned to Ask's home. Every figure comes from the store.
struct PinnedTile<Chart: View>: View {
    var title: String
    var value: String
    var unit: String? = nil
    var note: String
    @ViewBuilder var chart: Chart
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(TypeScale.label).foregroundStyle(look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 24, design: .serif)).foregroundStyle(look.ink).monospacedDigit()
                if let unit { Text(unit).font(TypeScale.caption).foregroundStyle(look.mute) }
            }
            .padding(.top, 2)
            chart.frame(height: 34).padding(.top, 8)
            Text(note).font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .relaySurface(radius: 16)
    }
}

struct PinnedWeightTile: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let avg = store.body.weightAverage.map { Sample.Point(date: $0.date, value: $0.value) }
        let a = avg.last?.value ?? 0, f = avg.first?.value ?? 0
        PinnedTile(title: "Weight · 7-day avg", value: Fmt.one(a), unit: "lb", note: "\(Fmt.delta(a - f)) lb in \(store.body.days.count) days") {
            SparkLine(points: avg, color: look.ink)
        }
    }
}

struct PinnedSleepTile: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let n = store.body.last(14)
        let avg7 = store.body.last(7).map(\.sleepHours).reduce(0, +) / Double(max(1, store.body.last(7).count))
        PinnedTile(title: "Sleep · 7 nights", value: Fmt.hm(avg7), note: "Dashed line: your 7.5 h") {
            SparkBars(points: points(n) { $0.sleepHours }, color: Domain.sleep(look), target: PlanTargets.sleepHours)
        }
    }
}

struct PinnedHRVTile: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let h = store.normal { $0.hrv }
        let d = store.body.today
        PinnedTile(title: "HRV · today", value: d.map { Fmt.n($0.hrv) } ?? "–", unit: "ms", note: "Normal \(Fmt.n(h.lo))–\(Fmt.n(h.hi)) ms") {
            SparkBand(points: points(store.body.last(30)) { $0.hrv }, lo: h.lo, hi: h.hi, color: look.ink)
        }
    }
}

struct PinnedProteinTile: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let hab = store.habits.first
        let hits = hab?.marks.filter { $0 == .hit }.count ?? 0
        let logged = hab?.marks.filter { $0 != .none }.count ?? 0
        PinnedTile(title: "Protein floor · 30 days", value: "\(hits)", unit: "of \(logged) days", note: "Full bar: \(Fmt.n(store.food.targets.proteinFloor)) g or more") {
            VStack { Spacer(minLength: 0); RoutineBars(marks: hab?.marks ?? [], height: 18) }
        }
    }
}

// MARK: Spark charts (no axes; tiles only)

struct SparkLine: View {
    var points: [Sample.Point]
    var color: Color
    var body: some View {
        let v = points.map(\.value)
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("d", p.date), y: .value("v", p.value)).interpolationMethod(.monotone)
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            if let l = points.last { PointMark(x: .value("d", l.date), y: .value("v", l.value)).symbolSize(22).foregroundStyle(color) }
        }
        .chartYScale(domain: ((v.min() ?? 0) - 0.3)...((v.max() ?? 1) + 0.3))
        .chartXAxis(.hidden).chartYAxis(.hidden)
    }
}

struct SparkBars: View {
    var points: [Sample.Point]
    var color: Color
    var target: Double?
    @Environment(\.look) var look
    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                BarMark(x: .value("d", p.date, unit: .day), y: .value("v", p.value), width: .ratio(0.6))
                    .foregroundStyle(i == points.count - 1 ? color : color.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 1.5))
            }
            if let target { RuleMark(y: .value("t", target)).foregroundStyle(look.mute.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2])) }
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
    }
}

struct SparkBand: View {
    var points: [Sample.Point]
    var lo: Double
    var hi: Double
    var color: Color
    @Environment(\.look) var look
    var body: some View {
        let v = points.map(\.value)
        Chart {
            if let f = points.first, let l = points.last {
                RectangleMark(xStart: .value("s", f.date), xEnd: .value("e", l.date), yStart: .value("lo", lo), yEnd: .value("hi", hi))
                    .foregroundStyle(look.accent.opacity(0.14))
            }
            ForEach(points) { p in
                LineMark(x: .value("d", p.date), y: .value("v", p.value)).foregroundStyle(color.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 1.3))
            }
            if let l = points.last { PointMark(x: .value("d", l.date), y: .value("v", l.value)).symbolSize(22).foregroundStyle(color) }
        }
        .chartYScale(domain: min(v.min() ?? lo, lo) - 2 ... max(v.max() ?? hi, hi) + 2)
        .chartXAxis(.hidden).chartYAxis(.hidden)
    }
}

// MARK: Charts page (what replaced Trends)

/// "All charts" from Ask's home. Each chart can be pinned to Ask's home or to Today.
struct R2ChartsPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var range = 1
    private var rangeDays: Int { [7, 30, 60][range] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: "Charts", subtitle: "Pinned ones show on Ask's home. Pin one to Today to see it there.")
                Picker("Range", selection: $range) {
                    Text("7 days").tag(0); Text("30 days").tag(1); Text("60 days").tag(2)
                }
                .pickerStyle(.segmented)
                chartCard(onToday: true) { WeightTrendBody(days: rangeDays, height: 120) }
                chartCard(onToday: false) { SleepTrendBody() }
                chartCard(onToday: false) { HRVTrendBody(days: rangeDays) }
            }
            .padding(.horizontal, 18).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationBarTitleDisplayMode(.inline)
    }

    func chartCard<C: View>(onToday: Bool, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            c()
            Rule().padding(.top, 14)
            HStack(spacing: 8) {
                Label("On Ask", systemImage: "pin.fill").font(.system(size: 13)).foregroundStyle(look.mute).labelStyle(.titleAndIcon)
                Spacer()
                if onToday {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                        Text("On Today").font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(look.onAccent)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(look.accent))
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "pin").font(.system(size: 12, weight: .medium))
                        Text("Pin to Today").font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(look.ink)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)))
                }
            }
            .padding(.top, 10)
        }
        .padding(16)
        .relaySurface(radius: 20)
    }
}

struct SleepTrendBody: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let n = store.body.last(30)
        let avg = n.map(\.sleepHours).reduce(0, +) / Double(max(1, n.count))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sleep").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text("\(Fmt.hm(avg)) average · \(n.count) nights").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute)
            }
            DayBars(points: points(n) { $0.sleepHours }, color: Domain.sleep(look), target: PlanTargets.sleepHours, height: 110).padding(.top, 10)
        }
    }
}

struct HRVTrendBody: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var days: Int
    var body: some View {
        let h = store.normal { $0.hrv }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Heart rate variability").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                if let d = store.body.today { Text("\(Fmt.n(d.hrv)) ms").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute) }
            }
            Text("Shaded: your normal, \(Fmt.n(h.lo))–\(Fmt.n(h.hi)) ms").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            MetricChart(metric: .hrv, days: days, height: 110).padding(.top, 10)
        }
    }
}
