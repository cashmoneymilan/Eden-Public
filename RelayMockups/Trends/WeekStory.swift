import SwiftUI
import Charts

// D3: the week story, computed from the 7 days ending yesterday (on a Monday, that's exactly last Monday–Sunday).

struct WeekStory {
    struct Section { var headline: String; var sub: String }
    var range: String
    var verdict: String
    var paragraph: String
    var weight: Section, protein: Section, sleep: Section, steps: Section
    var nextThing: String
    var days: [Date]
    var proteinPoints: [Sample.Point]
    var sleepPoints: [Sample.Point]
    var stepPoints: [Sample.Point]
}

extension AppStore {
    var weekStory: WeekStory {
        let days = (1...7).reversed().map { clock.day(-$0) }
        let keys = days.map(Clock.key)
        let floor = food.targets.proteinFloor
        let range = "\(Fmt.short(days.first!)) – \(Fmt.short(days.last!))"

        // Weight
        let a = weightAverage(endingOffset: -1), b = weightAverage(endingOffset: -8)
        var weight = WeekStory.Section(headline: "No weigh-ins this week.", sub: "")
        var weightGood = false
        if let a, let b {
            let d = a - b
            weightGood = d < -0.05
            weight.headline = d < -0.8 ? "Weight fell faster than usual." : (d < -0.15 ? "Weight kept falling." : (d <= 0.15 ? "Weight held steady." : "Weight ticked up."))
            let weighs = keys.filter { body.weight(on: $0) != nil }.count
            weight.sub = "7-day average \(weightUnit.show(a)) · \(weightUnit.delta(d)) this week · weighed \(weighs) of 7 days"
        }

        // Protein
        let logged = keys.filter { !food.entries(on: $0).isEmpty }
        let protein = keys.map { food.totals(on: $0).protein }
        let hits = zip(keys, protein).filter { !food.entries(on: $0.0).isEmpty && $0.1 >= floor }.count
        let partial = logged.filter { food.entries(on: $0, meal: .dinner).isEmpty }
        var pSec = WeekStory.Section(headline: "No food logged this week.", sub: "")
        if !logged.isEmpty {
            pSec.headline = hits == logged.count ? "Protein held every logged day." : "Protein reached \(Fmt.n(floor)) g on \(hits) of \(logged.count) days."
            let lowIdx = keys.indices.filter { !food.entries(on: keys[$0]).isEmpty }.min { protein[$0] < protein[$1] }!
            pSec.sub = "Lowest \(Fmt.weekday(days[lowIdx])), \(Fmt.n(protein[lowIdx])) g"
            if let p = partial.first, let d = Clock.date(fromKey: p) { pSec.sub += " · \(Fmt.weekday(d)) has no dinner logged" }
        }

        // Sleep
        let nights = keys.compactMap { body.day($0) }
        let avgSleep = nights.map(\.sleepHours).reduce(0, +) / Double(max(1, nights.count))
        let over = nights.filter { $0.sleepHours >= PlanTargets.sleepHours }.count
        let shortest = nights.min { $0.sleepHours < $1.sleepHours }
        let sleepGood = over >= 5
        let sSec = WeekStory.Section(
            headline: over >= 5 ? "Sleep held: \(over) of 7 nights over 7.5 h." : (over >= 3 ? "Sleep was mixed: \(over) of 7 nights over 7.5 h." : "Sleep slipped: \(over) of 7 nights over 7.5 h."),
            sub: "Average \(Fmt.hm(avgSleep))" + (shortest.map { " · shortest \(Fmt.weekday($0.date)), \(Fmt.hm($0.sleepHours))" } ?? ""))

        // Steps
        let steps = nights.map { Double($0.steps) }
        let avgSteps = steps.reduce(0, +) / Double(max(1, steps.count))
        let stepDays = steps.filter { $0 >= PlanTargets.steps }.count
        let lowest = nights.min { $0.steps < $1.steps }
        let stepsGood = stepDays >= 5
        let stSec = WeekStory.Section(
            headline: stepDays >= 6 ? "Steps were steady." : "Steps reached 8k on \(stepDays) of 7 days.",
            sub: "Average \(Fmt.n(avgSteps))" + (lowest.map { " · lowest \(Fmt.weekday($0.date)), \(Fmt.n($0.steps))" } ?? ""))

        // Training
        let sessions = training.history.filter { w in w.end != nil && w.name != TrainingModel.looseName && (-7 ... -1).contains(clock.offset(of: w.start)) }.count
        let liftGood = sessions >= PlanTargets.sessionsPerWeek
        let proteinGood = !logged.isEmpty && Double(hits) / Double(logged.count) >= 0.7

        let wins = [weightGood, proteinGood, sleepGood, stepsGood, liftGood].filter { $0 }.count
        let verdict = wins >= 4 ? "A solid week." : (wins >= 2 ? "A mixed week." : "A hard week.")
        var para = verdict + " You lifted \(sessions == 1 ? "once" : "\(sessions) times")"
        if !logged.isEmpty { para += " and reached the protein floor on \(hits) of \(logged.count) logged days" }
        if let a, let b {
            para += abs(a - b) < 0.15 ? ", and the weight average held at \(weightUnit.show(a))." : ", and the weight average went \(a < b ? "down" : "up") \(weightUnit.show(abs(a - b)))."
        } else { para += "." }
        let slips = [(sleepGood, "Sleep"), (stepsGood, "Steps"), (liftGood, "Lifting"), (proteinGood || logged.isEmpty, "Protein")].filter { !$0.0 }.map(\.1)
        if slips.count == 1 { para += " \(slips[0]) is the one thing that slipped." }
        else if slips.count > 1 {
            let low = slips.map { $0.lowercased() }
            para += " " + (low.dropLast().joined(separator: ", ") + " and " + low.last! + " slipped.").capitalizedFirst
        }
        else { para += " Nothing slipped." }

        // Next week, one thing: the weakest area.
        let ratios: [(Double, String)] = [
            (Double(over) / 7, "Lights out by \(Clock.time(plannedLightsOut)) on weeknights."),
            (logged.isEmpty ? 1 : Double(hits) / Double(logged.count), "Pre-decide an afternoon protein snack, so dinner isn't carrying the floor."),
            (Double(stepDays) / 7, "A 10-minute walk after lunch, every day."),
            (Double(min(sessions, 4)) / 4, "Put four sessions in the calendar on Sunday night."),
        ]
        let weakest = ratios.min { $0.0 < $1.0 }!
        let next = weakest.0 >= 0.85 ? "Keep doing what you did. Nothing needs to change." : weakest.1 + (slips.count <= 1 ? " Everything else, keep doing." : "")

        return WeekStory(range: range, verdict: verdict, paragraph: para,
                         weight: weight, protein: pSec, sleep: sSec, steps: stSec, nextThing: next, days: days,
                         proteinPoints: zip(days, protein).map { Sample.Point(date: $0.0, value: $0.1) },
                         sleepPoints: nights.map { Sample.Point(date: $0.date, value: $0.sleepHours) },
                         stepPoints: nights.map { Sample.Point(date: $0.date, value: Double($0.steps)) })
    }
}

/// The story body: paragraph, four charts with one-line headlines, next week's one thing.
struct WeekStoryContent: View {
    var showHeader = true
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let s = store.weekStory
        VStack(alignment: .leading, spacing: 22) {
            if showHeader {
                VStack(alignment: .leading, spacing: 3) {
                    Text("This week").font(TypeScale.section).foregroundStyle(look.ink)
                    Text(s.range + " · from your sample data").font(TypeScale.label).foregroundStyle(look.faint)
                }
                .padding(.horizontal, 4)
            }
            Text(s.paragraph)
                .font(.system(size: 21, design: .serif)).foregroundStyle(look.ink).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            story(s.weight) {
                let w = store.body.weights.suffix(29).dropLast().map { Sample.Point(date: $0.date, value: $0.value) }
                let a = store.body.weightAverage.suffix(29).dropLast().map { Sample.Point(date: $0.date, value: $0.value) }
                TrendWeightChart(raw: Array(w), avg: Array(a), height: 130)
            }
            story(s.protein) { WeekBars(points: s.proteinPoints, color: Domain.protein(look), target: store.food.targets.proteinFloor, unit: "g") }
                .id("story-protein")
            story(s.sleep) { WeekBars(points: s.sleepPoints, color: Domain.sleep(look), target: PlanTargets.sleepHours, unit: "h") }
            story(s.steps) { WeekBars(points: s.stepPoints, color: look.mute, target: PlanTargets.steps, unit: "") }
            Panel {
                HStack(spacing: 10) {
                    OrbView(state: .idle, size: 24)
                    Text("Next week, one thing").font(TypeScale.label).foregroundStyle(look.mute)
                }
                Text(s.nextThing)
                    .font(.system(size: 19, design: .serif)).foregroundStyle(look.ink).padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func story<C: View>(_ sec: WeekStory.Section, @ViewBuilder chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(sec.headline).font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                if !sec.sub.isEmpty { Text(sec.sub).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 4)
            Panel(padding: 14, radius: 18) { chart() }
        }
    }
}

/// Pushed page (from Today's Monday card).
struct WeekStoryPage: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Page(spacing: 22) {
            DetailHeader(title: "This week", subtitle: store.weekStory.range + " · from your sample data").appear()
            WeekStoryContent(showHeader: false)
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
    }
}

// MARK: Charts

/// Seven daily bars with weekday initials and a dashed target line. Bars under target are faded.
struct WeekBars: View {
    var points: [Sample.Point]
    var color: Color
    var target: Double
    var unit: String
    var height: CGFloat = 110
    @Environment(\.look) var look
    var body: some View {
        Chart {
            ForEach(points) { p in
                BarMark(x: .value("Day", Clock.format(p.date, "EEEEE") + Clock.format(p.date, "d")), y: .value("Value", p.value), width: .ratio(0.55))
                    .foregroundStyle(p.value >= target ? color : color.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            RuleMark(y: .value("Target", target))
                .foregroundStyle(look.mute.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self) { Text(String(s.prefix(1))).font(.system(size: 10)).foregroundStyle(look.faint) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: height)
    }
}

/// Raw weigh-ins as dots plus the 7-day average line, with a domain fitted to the data.
struct TrendWeightChart: View {
    @Environment(AppStore.self) private var store
    var raw: [Sample.Point]
    var avg: [Sample.Point]
    var height: CGFloat = 170
    var rangeEnd: Date? = nil
    @Environment(\.look) var look
    var body: some View {
        let raw = raw.map { Sample.Point(date: $0.date, value: store.weightUnit.value($0.value)) }
        let avg = avg.map { Sample.Point(date: $0.date, value: store.weightUnit.value($0.value)) }
        let all = (raw + avg).map(\.value)
        let lo = ((all.min() ?? 170) - 0.8).rounded(.down), hi = ((all.max() ?? 190) + 0.8).rounded(.up)
        let first = raw.first?.date ?? store.clock.today
        let last = rangeEnd ?? raw.last?.date ?? first
        let end = last > first ? last : (store.clock.calendar.date(byAdding: .day, value: 1, to: first) ?? first)
        let span = Double(max(1, Calendar.current.dateComponents([.day], from: raw.first?.date ?? .now, to: raw.last?.date ?? .now).day ?? 1))
        Chart {
            ForEach(raw) { p in
                PointMark(x: .value("Day", p.date), y: .value(store.weightUnit.symbol, p.value))
                    .symbolSize(14)
                    .foregroundStyle(look.mute.opacity(0.55))
            }
            ForEach(avg) { p in
                LineMark(x: .value("Day", p.date), y: .value("avg", p.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(look.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            if let last = avg.last {
                PointMark(x: .value("Day", last.date), y: .value("avg", last.value)).symbolSize(36).foregroundStyle(look.ink)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXScale(domain: first...end)
        .chartXAxis {
            // Labels step back from a few days before the end, so the last one isn't clipped.
            AxisMarks(values: stride(from: span > 35 ? -9.0 : -6.0, to: -span, by: span > 35 ? -14 : -7).compactMap { o in
                raw.last.map { Calendar.current.date(byAdding: .day, value: Int(o), to: $0.date)! }
            }) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: false).font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: height)
    }
}

/// Daily bars over a few weeks with a dashed target. Axis labels step back from the end so none clip.
struct DayBars: View {
    var points: [Sample.Point]
    var color: Color
    var target: Double? = nil
    var height: CGFloat = 120
    @Environment(\.look) var look
    var body: some View {
        let n = points.count
        let step = n > 21 ? 7 : (n > 10 ? 4 : 2)
        let marks = stride(from: n - 1 - (n > 10 ? 3 : 1), through: 0, by: -step).map { points[$0].date }
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                BarMark(x: .value("Day", p.date, unit: .day), y: .value("Value", p.value), width: .ratio(0.55))
                    .foregroundStyle(i == n - 1 ? color : color.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(look.mute.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: marks) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true).font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: height)
    }
}
