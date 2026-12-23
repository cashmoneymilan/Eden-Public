import SwiftUI
import Charts

// Storyboards 1 (chart-answer) and 2 (drill-down). Every figure is read from the sample store.

// MARK: 1 · chart-answer

struct R2ChartAnswerScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    static let question = "Has my sleep been affecting my lifts?"

    var body: some View {
        let a = R2SleepLifts(store)
        if step >= 3 {
            R2PinnedTodayPage(a: a)
        } else {
            R2AskScaffold {
                R2UserBubble(text: Self.question)
                if step == 1 {
                    R2CoachWorking(text: "Reading sleep and \(a.pts.count) sessions…")
                } else {
                    R2CoachTurn(provenance: "Worked for 4s · looked at sleep, lifts", verdict: a.verdict, bodyText: a.detail,
                              followUps: ["Same for recovery?", "Show the sessions"]) {
                        R2ChatBlock(title: "Sleep the night before vs main lift", basedOn: a.basedOn,
                                  actions: [("pin", "Pin to Today"), ("arrow.up.left.and.arrow.down.right", "Expand")]) {
                            R2SleepLiftScatter(pts: a.pts)
                            R2ScatterLegend(short: a.shortCount, long: a.longCount).padding(.top, 10)
                        }
                    }
                }
            }
        }
    }
}

/// The computed sleep → lifts comparison (DataAsk does the maths), worded for chat.
struct R2SleepLifts {
    var pts: [(x: Double, y: Double, flagged: Bool)] = []
    var verdict = ""
    var detail = ""
    var basedOn = ""
    var shortCount = 0, longCount = 0

    @MainActor init(_ store: AppStore) {
        let ans = DataAsk.sleepLifts("", store)
        if case .scatter(let p, _, _, _) = ans.chart { pts = p }
        let short = pts.filter(\.flagged).map(\.y), long = pts.filter { !$0.flagged }.map(\.y)
        shortCount = short.count; longCount = long.count
        func avg(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
        let d = avg(short) - avg(long)
        if short.isEmpty || long.isEmpty {
            verdict = "Nothing to compare yet."
            detail = "Every session followed nights on the same side of 7 hours."
        } else if abs(d) < 1.5 {
            verdict = "No clear link in your data yet."
            detail = String(format: "After nights under 7 hours your main lift's estimated max was %+.1f%% against its average. After 7 hours or more, %+.1f%%.", avg(short), avg(long))
        } else {
            verdict = d < 0 ? "Short nights line up with weaker lifts." : "No sign that short nights hurt your lifts."
            detail = String(format: "After nights under 7 hours, your main lift's estimated max came out %.1f%% %@ than after 7 hours or more.", abs(d), d < 0 ? "lower" : "higher")
        }
        basedOn = "n = \(pts.count) sessions · the first lift of each, against that lift's own average. Small sample: a hint, not a rule."
    }
}

struct R2SleepLiftScatter: View {
    var pts: [(x: Double, y: Double, flagged: Bool)]
    var height: CGFloat = 168
    @Environment(\.look) var look
    var body: some View {
        let lo = (pts.map(\.x).min() ?? 6) - 0.2, hi = (pts.map(\.x).max() ?? 8) + 0.2
        Chart {
            RuleMark(x: .value("7 h", 7.0)).foregroundStyle(look.mute.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            RuleMark(y: .value("avg", 0)).foregroundStyle(look.rule)
            ForEach(pts.indices, id: \.self) { i in
                PointMark(x: .value("Sleep", pts[i].x), y: .value("%", pts[i].y))
                    .symbolSize(40).foregroundStyle(pts[i].flagged ? look.amber : look.ink)
            }
        }
        .chartXScale(domain: lo...hi)
        .chartXAxis {
            AxisMarks(values: [5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5].filter { $0 >= lo && $0 <= hi }) { v in
                AxisValueLabel { Text(String(format: "%.1f h", v.as(Double.self) ?? 0)).font(.system(size: 10)).foregroundStyle(look.faint) }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%").font(.system(size: 10)).foregroundStyle(look.faint) }
            }
        }
        .frame(height: height)
    }
}

struct R2ScatterLegend: View {
    var short: Int, long: Int
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 14) {
            dot(look.amber, "under 7 h · \(short)")
            dot(look.ink, "7 h or more · \(long)")
        }
    }
    func dot(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(t).font(TypeScale.caption).foregroundStyle(look.mute)
        }
    }
}

/// Frame 3: the pinned block lives on Today, above the dashboard.
struct R2PinnedTodayPage: View {
    var a: R2SleepLifts
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Page(spacing: 22) {
            PageHeader(title: "Today", subtitle: store.clock.dayTitle + " · evening")
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Pinned", detail: "from Ask")
                R2ChatBlock(title: "Sleep the night before vs main lift", basedOn: "Updates as you log. n = \(a.pts.count) sessions.",
                          actions: [("bubble.left", "Ask about this"), ("pin.slash", "Unpin")]) {
                    R2SleepLiftScatter(pts: a.pts, height: 140)
                    R2ScatterLegend(short: a.shortCount, long: a.longCount).padding(.top, 10)
                }
            }
            SleepPanel()
            if let d = store.body.today {
                HStack(spacing: 12) { LiveRecoveryCard(day: d); LiveStrainCard(day: d) }
            }
        }
        .overlay(alignment: .bottom) {
            R2AppliedLine(text: "Pinned to Today").padding(.horizontal, 18).frame(height: 52)
                .glassEffect(.regular, in: .capsule).padding(.horizontal, 16).padding(.bottom, 8)
        }
    }
}

// MARK: 2 · drill-down

struct R2DrillDownScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @State private var sheet = false

    var body: some View {
        Group {
            if step >= 3 {
                R2AskScaffold {
                    R2EarlierRule(text: "Strain and heart rate · earlier")
                    R2UserBubble(text: "Pull up all my strain numbers")
                    R2CoachTurn(provenance: "Worked for 2s · looked at strain, recovery",
                              verdict: "All \(store.body.last(30).count) days, newest first.") {
                        R2StrainTableBlock()
                    }
                }
            } else {
                R2AskScaffold {
                    R2UserBubble(text: "How's my strain and heart rate?")
                    let m = R2MetricRead(store)
                    R2CoachTurn(provenance: "Worked for 3s · looked at strain, heart rate, HRV", verdict: m.verdict, bodyText: m.detail,
                              followUps: ["Pull up all my strain numbers", "Last week"]) {
                        R2MetricRowBlock(selected: step == 2 ? 0 : nil)
                    }
                }
            }
        }
        .sheet(isPresented: $sheet) {
            R2StrainPage().environment(store).environment(\.look, look)
                .presentationDetents([.large]).presentationBackground { SheetBackground().environment(\.look, look) }
                .presentationCornerRadius(28)
        }
        .task { if step == 2 { try? await Task.sleep(for: .milliseconds(350)); sheet = true } }
    }
    @Environment(\.look) var look
}

/// Today vs "your normal" (30 days before today, mean ± 1 sd), in words.
struct R2MetricRead {
    var verdict = ""
    var detail = ""
    @MainActor init(_ s: AppStore) {
        guard let d = s.body.today else { return }
        let st = s.normal { $0.strain }, r = s.normal { $0.rhr }, h = s.normal { $0.hrv }
        func side(_ v: Double, _ n: (mean: Double, sd: Double, lo: Double, hi: Double)) -> Int { v < n.lo ? -1 : (v > n.hi ? 1 : 0) }
        let sides = [side(d.rhr, r), side(d.hrv, h)]
        if sides == [0, 0] { verdict = "Heart rate and HRV are both in your normal range." }
        else if sides[0] > 0 || sides[1] < 0 { verdict = "Your heart looks a little more strained than usual." }
        else { verdict = "Your heart numbers look better than usual." }
        detail = "Strain so far is \(Fmt.one(d.strain)) against a 30-day average of \(Fmt.one(st.mean)). Resting heart rate \(Fmt.n(d.rhr)) bpm, HRV \(Fmt.n(d.hrv)) ms. Tap any of them for the full page."
    }
}

/// Three tappable metrics. `selected` shows the press state of the one being opened.
struct R2MetricRowBlock: View {
    var selected: Int? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        if let d = store.body.today {
            let st = store.normal { $0.strain }, r = store.normal { $0.rhr }, h = store.normal { $0.hrv }
            HStack(spacing: 8) {
                tile(0, "Strain", Fmt.one(d.strain), "so far", d.strain - st.mean, higherGood: nil, color: Domain.strain(look))
                tile(1, "RHR", Fmt.n(d.rhr), "bpm", d.rhr - r.mean, higherGood: false, color: look.ink)
                tile(2, "HRV", Fmt.n(d.hrv), "ms", d.hrv - h.mean, higherGood: true, color: look.ink)
            }
        }
    }
    func tile(_ i: Int, _ k: String, _ v: String, _ unit: String, _ delta: Double, higherGood: Bool?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(k).font(TypeScale.label).foregroundStyle(look.mute)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(look.faint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v).font(.system(size: 28, design: .serif)).foregroundStyle(look.ink).monospacedDigit()
                Text(unit).font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Delta(text: Fmt.delta(delta, digits: k == "Strain" ? 1 : 0) + " vs 30-day",
                  good: higherGood == nil || abs(delta) < 0.5 ? nil : ((delta > 0) == higherGood!))
                .lineLimit(1).minimumScaleFactor(0.8)
            Capsule().fill(color.opacity(k == "Strain" ? 1 : 0)).frame(height: 2).padding(.top, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .relaySurface(radius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected == i ? look.accent : .clear, lineWidth: 1.2))
        .scaleEffect(selected == i ? 0.97 : 1)
    }
}

/// The full Strain page, opened from the metric in chat.
struct R2StrainPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let days = store.body.last(30)
        let n = store.normal { $0.strain }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Strain").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                        Text("Last 30 days").font(TypeScale.subtitle).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(look.mute)
                        .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: .circle)
                }
                if let t = store.body.today {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(Fmt.one(t.strain)).font(TypeScale.serifHero).foregroundStyle(look.ink)
                            Text("so far today").font(TypeScale.secondary).foregroundStyle(look.mute)
                        }
                        Ticks(value: t.strain, target: 21, color: Domain.strain(look), count: 42, height: 12)
                    }
                }
                Panel(padding: 14, radius: 18) {
                    Text("Daily strain · shaded band is your normal, \(Fmt.one(n.lo))–\(Fmt.one(n.hi))")
                        .font(TypeScale.label).foregroundStyle(look.mute)
                    BaselineChart(points: points(days, { $0.strain }), color: Domain.strain(look), height: 150).padding(.top, 10)
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: "By day", detail: "strain · recovery")
                    VStack(spacing: 0) {
                        ForEach(Array(days.reversed().prefix(8).enumerated()), id: \.element.id) { i, d in
                            R2DayStrainRow(day: d, isToday: i == 0)
                            if i < 7 { Rule() }
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }
}

struct R2DayStrainRow: View {
    var day: BodyDay
    var isToday = false
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 12) {
            Text(isToday ? "Today" : Clock.format(day.date, "EEE d MMM"))
                .font(TypeScale.secondary).foregroundStyle(look.ink).frame(width: 96, alignment: .leading)
            Ticks(value: day.strain, target: 21, color: Domain.strain(look), count: 21, height: 9)
            Text(Fmt.one(day.strain)).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                .frame(width: 38, alignment: .trailing)
            HStack(spacing: 5) {
                Circle().fill(Domain.recovery(day.recovery, look)).frame(width: 6, height: 6)
                Text("\(Fmt.n(day.recovery))%").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            .frame(width: 50, alignment: .trailing)
        }
        .padding(.vertical, 10)
    }
}

/// Table block: date, strain, recovery. Ten rows inline, then the full page.
struct R2StrainTableBlock: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let days = Array(store.body.last(30).reversed())
        let n = store.normal { $0.strain }
        R2ChatBlock(title: "Strain and recovery · last \(days.count) days",
                  basedOn: "Showing 10 of \(days.count). Average \(Fmt.one(n.mean)); today is so far.",
                  actions: [("arrow.up.right.square", "Open full page"), ("list.bullet", "Show all \(days.count)")]) {
            VStack(spacing: 0) {
                HStack {
                    Text("Date").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Strain").frame(width: 70, alignment: .trailing)
                    Text("Recovery").frame(width: 84, alignment: .trailing)
                }
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.bottom, 6)
                ForEach(Array(days.prefix(10).enumerated()), id: \.element.id) { i, d in
                    Rule()
                    HStack {
                        Text(i == 0 ? "Today" : Clock.format(d.date, "EEE d MMM")).font(TypeScale.secondary).foregroundStyle(look.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Fmt.one(d.strain)).font(.system(size: 15).monospacedDigit())
                            .foregroundStyle(d.strain > n.hi ? Domain.strain(look) : look.ink)
                            .frame(width: 70, alignment: .trailing)
                        HStack(spacing: 5) {
                            Circle().fill(Domain.recovery(d.recovery, look)).frame(width: 6, height: 6)
                            Text("\(Fmt.n(d.recovery))%").font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                        }
                        .frame(width: 84, alignment: .trailing)
                    }
                    .padding(.vertical, 7)
                }
            }
        }
    }
}
