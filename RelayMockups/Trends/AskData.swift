import SwiftUI
import Charts

// D2: "Ask about your data". A handful of questions are answered by computing over the sample store, each with a
// chart, what it's based on and n. Anything else gets an honest reply.

struct DataAnswer {
    enum Chart {
        case scatter([(x: Double, y: Double, flagged: Bool)], xLabel: String, yLabel: String, threshold: Double)
        case bars([Sample.Point], color: (Look) -> Color, target: Double?)
        case weight(raw: [Sample.Point], avg: [Sample.Point])
        case baseline([Sample.Point])
        case none
    }
    var question: String
    var text: String
    var chart: Chart = .none
    var chartTitle: String = ""
    var legend: [(flagged: Bool, text: String)] = []
    var basedOn: String = ""
    var sources: [(String, String)] = []
    var known = true
}

enum DataAsk {
    static let examples = ["Does sleep affect my lifts?", "Protein this month", "Weight trend", "How's my sleep?", "Recovery and HRV", "Steps lately"]

    static func answer(_ raw: String, store: AppStore) -> DataAnswer {
        let q = raw.lowercased()
        func has(_ w: String...) -> Bool { w.contains { q.contains($0) } }
        // Things Life doesn't record: say so instead of answering a nearby question.
        let untracked: [(String, [String])] = [
            ("caffeine", ["coffee", "caffeine", "espresso", "tea"]), ("alcohol", ["alcohol", "beer", "wine", "drink", "drinks"]),
            ("stress or mood", ["stress", "mood", "anxious", "happy"]), ("weather", ["weather", "rain", "temperature", "heat"]),
            ("screen time", ["screen", "phone use"]), ("gym crowds", ["busy", "crowd", "quiet"]),
        ]
        if let (name, _) = untracked.first(where: { $0.1.contains { w in q.range(of: "\\b\(w)\\b", options: .regularExpression) != nil } }) {
            return DataAnswer(question: raw,
                              text: "There's no \(name) data in your logs, so I can't answer that honestly. I can show sleep, lifts, food, weight, recovery and steps on their own.",
                              known: false)
        }
        if has("sleep", "slept") && has("lift", "bench", "squat", "strength", "training", "workout", "gym", "deadlift", "press") { return sleepLifts(raw, store) }
        if has("protein") { return protein(raw, store) }
        if has("calorie", "kcal", "eating", "ate") { return calories(raw, store) }
        if has("weight", "weigh", "scale", "losing", "lost", "pounds", "trend") { return weight(raw, store) }
        if has("hrv", "recover", "heart", "rhr", "readiness") { return recovery(raw, store) }
        if has("sleep", "slept", "bed", "night") { return sleep(raw, store) }
        if has("step", "walk") { return steps(raw, store) }
        return DataAnswer(question: raw,
                          text: "I can't answer that from your data in the prototype. It can answer: whether sleep affects your lifts, protein, calories, weight trend, sleep, recovery and HRV, and steps. The real version would come from your ChatGPT sign-in.",
                          known: false)
    }

    // MARK: Answers

    static func sleepLifts(_ q: String, _ s: AppStore) -> DataAnswer {
        // Main lift (first exercise) per session, e1RM relative to that lift's own average.
        let ws = s.training.history.filter { $0.end != nil && $0.name != TrainingModel.looseName }
        var byLift: [String: [(Workout, Double)]] = [:]
        for w in ws {
            guard let e = w.exercises.first, let t = e.topSet, let wt = t.weight else { continue }
            byLift[e.name, default: []].append((w, wt * (1 + Double(t.reps) / 30)))
        }
        var pts: [(x: Double, y: Double, flagged: Bool)] = []
        for (_, list) in byLift {
            let mean = list.map(\.1).reduce(0, +) / Double(list.count)
            for (w, e) in list {
                guard let night = s.body.day(Clock.key(w.start)) else { continue }
                pts.append((night.sleepHours, (e / mean - 1) * 100, night.sleepHours < 7))
            }
        }
        guard pts.count >= 4 else { return DataAnswer(question: q, text: "There aren't enough sessions with sleep data yet.") }
        let short = pts.filter(\.flagged).map(\.y), long = pts.filter { !$0.flagged }.map(\.y)
        func avg(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
        let d = avg(short) - avg(long)
        var text: String
        if short.isEmpty || long.isEmpty {
            text = "Every session followed nights on the same side of 7 hours, so there's nothing to compare yet."
        } else if abs(d) < 1.5 {
            text = String(format: "No clear difference. After nights under 7 hours your main lift's estimated max was %+.1f%% against its average; after 7 hours or more, %+.1f%%.", avg(short), avg(long))
        } else {
            text = String(format: "After nights under 7 hours, your main lift's estimated max came out %.1f%% %@ than after 7 hours or more.", abs(d), d < 0 ? "lower" : "higher")
        }
        return DataAnswer(question: q, text: text,
                          chart: .scatter(pts, xLabel: "Sleep the night before", yLabel: "vs that lift's average", threshold: 7),
                          chartTitle: "Sleep the night before vs main lift (% of its average)",
                          legend: [(true, "under 7 h · \(short.count)"), (false, "7 h or more · \(long.count)")],
                          basedOn: "n = \(pts.count) sessions in your training history, the first lift of each. Small sample: a hint, not a rule. Weights also rose over the month, which this doesn't adjust for. The sample data is generated, so this shows how the answer works, not a real finding.",
                          sources: [("moon", "Sleep"), ("dumbbell", "Training · \(pts.count) sessions")])
    }

    static func loggedDays(_ s: AppStore, _ n: Int) -> [(Date, Macros)] {
        (1...n).reversed().compactMap { o in
            let k = s.clock.key(-o)
            return s.food.entries(on: k).isEmpty ? nil : (s.clock.day(-o), s.food.totals(on: k))
        }
    }

    static func protein(_ q: String, _ s: AppStore) -> DataAnswer {
        let days = loggedDays(s, 30)
        let floor = s.food.targets.proteinFloor
        guard !days.isEmpty else { return DataAnswer(question: q, text: "There's no food logged in the last 30 days.") }
        let vals = days.map(\.1.protein)
        let avg = vals.reduce(0, +) / Double(vals.count)
        let hits = vals.filter { $0 >= floor }.count
        let noDinner = days.filter { s.food.entries(on: Clock.key($0.0), meal: .dinner).isEmpty }.count
        var text = "Over the \(days.count) days with food logged in the last 30, you averaged \(Fmt.n(avg)) g and reached the \(Fmt.n(floor)) g floor on \(hits)."
        if noDinner > 0 { text += " \(noDinner == 1 ? "One day has" : "\(noDinner) days have") no dinner logged and \(noDinner == 1 ? "reads" : "read") low." }
        return DataAnswer(question: q, text: text,
                          chart: .bars(days.map { Sample.Point(date: $0.0, value: $0.1.protein) }, color: { Domain.protein($0) }, target: floor),
                          chartTitle: "Protein per day (g) · dashed line is your floor",
                          basedOn: "n = \(days.count) logged days. Today isn't counted until it's over.",
                          sources: [("fork.knife", "Food diary"), ("target", "Your targets")])
    }

    static func calories(_ q: String, _ s: AppStore) -> DataAnswer {
        let days = loggedDays(s, 14)
        let t = s.food.targets.kcal
        guard !days.isEmpty else { return DataAnswer(question: q, text: "There's no food logged in the last two weeks.") }
        let vals = days.map(\.1.kcal)
        let avg = vals.reduce(0, +) / Double(vals.count)
        let over = vals.filter { $0 > t * 1.05 }.count
        return DataAnswer(question: q,
                          text: "Over the last \(days.count) logged days you averaged \(Fmt.n(avg)) kcal against \(Fmt.n(t)). \(over == 0 ? "No day" : "\(over) day\(over == 1 ? "" : "s")") went more than 5% over.",
                          chart: .bars(days.map { Sample.Point(date: $0.0, value: $0.1.kcal) }, color: { Domain.calories($0) }, target: t),
                          chartTitle: "Calories per day · dashed line is your target",
                          basedOn: "n = \(days.count) logged days in the last 14.",
                          sources: [("fork.knife", "Food diary")])
    }

    static func weight(_ q: String, _ s: AppStore) -> DataAnswer {
        let raw = s.body.weights.map { Sample.Point(date: $0.date, value: $0.value) }
        let avg = s.body.weightAverage.map { Sample.Point(date: $0.date, value: $0.value) }
        guard let now = avg.last, let first = avg.first else { return DataAnswer(question: q, text: "No weigh-ins yet.") }
        let weeks = max(1, now.date.timeIntervalSince(first.date) / (7 * 86400))
        let d = now.value - first.value
        var text = "Your 7-day average is \(s.weightUnit.show(now.value)), \(d <= 0 ? "down" : "up") \(s.weightUnit.show(abs(d))) over \(Int(weeks * 7)) days: about \(s.weightUnit.show(abs(d) / weeks)) a week."
        if let m = avg.last(where: { $0.date <= now.date.addingTimeInterval(-28 * 86400) }) {
            let r = (now.value - m.value) / 4
            text += " The last four weeks: \(s.weightUnit.show(abs(r))) a week."
        }
        return DataAnswer(question: q, text: text, chart: .weight(raw: raw, avg: avg),
                          chartTitle: "Weigh-ins and the 7-day average",
                          basedOn: "n = \(raw.count) weigh-ins over \(s.body.days.count) days.",
                          sources: [("scalemass", "Weight")])
    }

    static func sleep(_ q: String, _ s: AppStore) -> DataAnswer {
        let n = s.body.last(30)
        let avg = n.map(\.sleepHours).reduce(0, +) / Double(max(1, n.count))
        let over = n.filter { $0.sleepHours >= PlanTargets.sleepHours }.count
        let last7 = s.body.last(7).map(\.sleepHours).reduce(0, +) / 7
        return DataAnswer(question: q,
                          text: "The last \(n.count) nights averaged \(Fmt.hm(avg)) asleep; \(over) were over your 7.5 h line. The last 7 averaged \(Fmt.hm(last7)), \(last7 >= avg ? "a little better" : "a little worse") than the month.",
                          chart: .bars(points(n) { $0.sleepHours }, color: { Domain.sleep($0) }, target: PlanTargets.sleepHours),
                          chartTitle: "Hours asleep · dashed line is 7.5 h",
                          basedOn: "n = \(n.count) nights.", sources: [("moon", "Sleep")])
    }

    static func recovery(_ q: String, _ s: AppStore) -> DataAnswer {
        let n = s.body.last(30)
        guard let d = s.body.today else { return DataAnswer(question: q, text: "No recovery data yet.") }
        let h = s.normal { $0.hrv }
        let green = n.filter { $0.recovery >= 67 }.count, red = n.filter { $0.recovery < 34 }.count
        return DataAnswer(question: q,
                          text: "HRV is \(Fmt.n(d.hrv)) ms today; your normal is \(Fmt.n(h.lo))–\(Fmt.n(h.hi)) ms. Over 30 days recovery was green on \(green) days and red on \(red). Recovery today: \(Fmt.n(d.recovery))%.",
                          chart: .baseline(points(n) { $0.hrv }),
                          chartTitle: "HRV (ms) · shaded band is your normal",
                          basedOn: "n = \(n.count) mornings.", sources: [("waveform.path.ecg", "Recovery")])
    }

    static func steps(_ q: String, _ s: AppStore) -> DataAnswer {
        let n = s.body.days.dropLast().suffix(30)
        let avg = n.map { Double($0.steps) }.reduce(0, +) / Double(max(1, n.count))
        let hit = n.filter { Double($0.steps) >= PlanTargets.steps }.count
        return DataAnswer(question: q,
                          text: "Over the last \(n.count) full days you averaged \(Fmt.n(avg)) steps and reached 8k on \(hit).",
                          chart: .bars(points(Array(n)) { Double($0.steps) }, color: { $0.mute }, target: PlanTargets.steps),
                          chartTitle: "Steps per day · dashed line is 8k",
                          basedOn: "n = \(n.count) days, today not counted.", sources: [("figure.walk", "Steps")])
    }
}

// MARK: Views

/// Ask field + example questions + the answer card.
struct AskPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var text = ""
    @State private var answer: DataAnswer?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Ask about your data")
            HStack(spacing: 10) {
                Image(systemName: "text.magnifyingglass").foregroundStyle(look.mute)
                TextField("", text: $text, prompt: Text("Does sleep affect my lifts?").foregroundStyle(look.faint))
                    .font(TypeScale.body).foregroundStyle(look.ink)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { ask(text) }
                if !text.isEmpty {
                    Button { ask(text) } label: {
                        Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.onAccent)
                            .frame(width: 34, height: 34).background(Circle().fill(look.accent))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ask")
                }
            }
            .padding(.leading, 16).padding(.trailing, 7).frame(height: 50)
            .glassEffect(.regular.interactive(), in: .capsule)

            if let answer {
                AnswerCard(answer: answer, onClear: { withAnimation { self.answer = nil; text = "" } })
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            } else {
                VStack(spacing: 0) {
                    ForEach(DataAsk.examples.prefix(4), id: \.self) { q in
                        Button { text = q; ask(q) } label: {
                            Line(symbol: "bubble.left", title: q, chevron: true)
                        }
                        .buttonStyle(.plain)
                        if q != DataAsk.examples[3] { Rule(inset: 34) }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .task {
            if Variant.current == .b, let question = LaunchArgs.value("--data-ask") { text = question; ask(question) }
        }
    }

    func ask(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        focused = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { answer = DataAsk.answer(t, store: store) }
    }
}

struct AnswerCard: View {
    var answer: DataAnswer
    var onClear: () -> Void
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Text("“\(answer.question)”").font(.system(size: 22, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(action: onClear) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.mute)
                        .frame(width: 30, height: 30).background(Circle().fill(look.raise))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
            Text(answer.text).font(.system(size: 16)).foregroundStyle(answer.known ? look.ink : look.mute).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if !isNone {
                Panel(padding: 14, radius: 18) {
                    Text(answer.chartTitle).font(TypeScale.label).foregroundStyle(look.mute)
                    chart.padding(.top, 10)
                    if !answer.legend.isEmpty {
                        HStack(spacing: 14) {
                            ForEach(answer.legend.indices, id: \.self) { i in
                                HStack(spacing: 6) {
                                    Circle().fill(answer.legend[i].flagged ? look.amber : look.ink).frame(width: 7, height: 7)
                                    Text(answer.legend[i].text).font(TypeScale.caption).foregroundStyle(look.mute)
                                }
                            }
                        }
                        .padding(.top, 10)
                    }
                }
            }
            if !answer.basedOn.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(look.mute).padding(.top, 2)
                    Text(answer.basedOn).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !answer.sources.isEmpty {
                HStack(spacing: 8) { ForEach(answer.sources.indices, id: \.self) { i in Chip(text: answer.sources[i].1, symbol: answer.sources[i].0) } }
            }
        }
    }

    var isNone: Bool { if case .none = answer.chart { return true }; return false }

    @ViewBuilder var chart: some View {
        switch answer.chart {
        case .scatter(let pts, _, _, let th):
            Chart {
                RuleMark(x: .value("7 h", th)).foregroundStyle(look.mute.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                RuleMark(y: .value("avg", 0)).foregroundStyle(look.rule)
                ForEach(pts.indices, id: \.self) { i in
                    PointMark(x: .value("Sleep", pts[i].x), y: .value("%", pts[i].y))
                        .symbolSize(40).foregroundStyle(pts[i].flagged ? look.amber : look.ink)
                }
            }
            .chartXScale(domain: ((pts.map(\.x).min() ?? 6) - 0.2)...((pts.map(\.x).max() ?? 8) + 0.2))
            .chartXAxis {
                AxisMarks(values: [5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5, 9.0].filter { x in
                    x >= (pts.map(\.x).min() ?? 6) - 0.2 && x <= (pts.map(\.x).max() ?? 8) + 0.2
                }) { v in
                    AxisValueLabel { Text(String(format: "%.1f h", v.as(Double.self) ?? 0)).font(.system(size: 10)).foregroundStyle(look.faint) }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                    AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%").font(.system(size: 10)).foregroundStyle(look.faint) }
                }
            }
            .frame(height: 170)
        case .bars(let p, let color, let target):
            DayBars(points: p, color: color(look), target: target, height: 130)
        case .weight(let raw, let avg):
            TrendWeightChart(raw: raw, avg: avg, height: 150)
        case .baseline(let p):
            BaselineChart(points: p, color: look.ink, height: 130)
        case .none:
            EmptyView()
        }
    }
}
