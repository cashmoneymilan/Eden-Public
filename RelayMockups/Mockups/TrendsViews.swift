import SwiftUI
import Charts

struct MetricCard<ChartView: View>: View {
    var title: String
    var value: String
    var unit: String
    var change: String
    var good: Bool?
    var note: String
    @ViewBuilder var chart: ChartView
    @Environment(\.look) var look
    var body: some View {
        Panel {
            HStack {
                Text(title).font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(TypeScale.serifBig).foregroundStyle(look.ink)
                Text(unit).font(TypeScale.secondary).foregroundStyle(look.mute)
                Spacer()
                Delta(text: change, good: good)
            }
            .padding(.top, 2)
            chart.padding(.top, 10)
            Text(note).font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
        }
    }
}

struct TrendsView: View {
    @State private var range = 1
    @Environment(\.look) var look
    var body: some View {
        Page {
            PageHeader(title: "Trends", subtitle: "Sept 7 – Oct 6 · compared with the 30 days before").appear()
            Picker("Range", selection: $range) {
                Text("7D").tag(0); Text("30D").tag(1); Text("90D").tag(2); Text("1Y").tag(3)
            }
            .pickerStyle(.segmented)
            .appear(0.02)

            HStack(spacing: 12) {
                Panel(padding: 16, radius: 18) {
                    Text("Recovery").font(TypeScale.label).foregroundStyle(look.mute)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("58").font(TypeScale.serifBig).foregroundStyle(look.ink)
                        Text("% avg").font(TypeScale.label).foregroundStyle(look.mute)
                    }
                    MiniBars(points: Sample.recovery, colorFor: { Domain.recovery($0, look) }).padding(.top, 8)
                    Delta(text: "▲ 4 vs prior", good: true).padding(.top, 8)
                }
                Panel(padding: 16, radius: 18) {
                    Text("Strain").font(TypeScale.label).foregroundStyle(look.mute)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("11.2").font(TypeScale.serifBig).foregroundStyle(look.ink)
                        Text("avg").font(TypeScale.label).foregroundStyle(look.mute)
                    }
                    MiniBars(points: Sample.strain, colorFor: { _ in Domain.strain(look) }).padding(.top, 8)
                    Delta(text: "▼ 0.6 vs prior", good: nil).padding(.top, 8)
                }
            }
            .appear(0.04)

            MetricCard(title: "Heart rate variability", value: "39", unit: "ms avg", change: "▲ 3 ms vs prior 30 days", good: true,
                       note: "Shaded: your normal range · WHOOP, every night") {
                BaselineChart(points: Sample.hrv, color: look.ink, height: 130)
            }
            .appear(0.06)

            MetricCard(title: "Resting heart rate", value: "55", unit: "bpm avg", change: "▼ 2 bpm vs prior", good: true,
                       note: "Lower is usually better · WHOOP") {
                BaselineChart(points: Sample.rhr, color: look.ink, height: 130)
            }
            .id("rhr")

            MetricCard(title: "Weight", value: "178.4", unit: "lb", change: "▼ 2.1 lb in 30 days", good: true,
                       note: "Dots: each weigh-in · Line: 7-day average · RENPHO") {
                WeightChart(raw: Sample.weight, avg: Sample.weightAvg)
            }
            .id("weight")

            MetricCard(title: "Sleep", value: "7h 06m", unit: "avg", change: "54 min short of target", good: false,
                       note: "Dashed: your 8h target · last 14 nights") {
                BarsChart(points: Sample.sleepHours, color: Domain.sleep(look), height: 120, target: 8)
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Consistency", detail: "last 30 days")
                Panel {
                    consistency("Training days", "13", Sample.training)
                    consistency("Sleep target hit", "21", Sample.sleepTarget).padding(.top, 18)
                    consistency("Protein floor met", "22", Sample.proteinFloor).padding(.top, 18)
                    consistency("8,000 steps", "20", Sample.steps).padding(.top, 18)
                }
            }
            .id("consistency")

            VStack(spacing: 0) {
                NavigationLink(value: Route.measurements) {
                    Line(symbol: "ruler", title: "Measurements", detail: "Waist 33.5 in · Sept 29", chevron: true)
                }
                Rule(inset: 34)
                NavigationLink(value: Route.projections) {
                    Line(symbol: "chart.line.uptrend.xyaxis", title: "Projections", detail: "175 lb around Nov 24 at this pace", chevron: true)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .relaySurface(radius: 16)
            .buttonStyle(.plain)
        }
    }

    func consistency(_ name: String, _ n: String, _ marks: [DayMark]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).font(TypeScale.secondary).foregroundStyle(look.ink)
                Spacer()
                Text(n).font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                + Text(" of 30").font(TypeScale.caption).foregroundStyle(look.mute)
            }
            RoutineBars(marks: marks, height: 18)
        }
    }
}

struct MiniBars: View {
    var points: [Sample.Point]
    var colorFor: (Double) -> Color
    @Environment(\.look) var look
    var body: some View {
        let mx = points.map(\.value).max() ?? 1
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(points) { p in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(colorFor(p.value).opacity(0.85))
                    .frame(height: max(3, 44 * p.value / mx))
            }
        }
        .frame(height: 44, alignment: .bottom)
    }
}

// MARK: Measurements

struct MeasurementsView: View {
    @Environment(\.look) var look
    let waist: [Sample.Point] = (0..<8).map { i in Sample.Point(date: Sample.day(-49 + i * 7), value: 34.6 - Double(i) * 0.16 + 0.1 * sin(Double(i))) }
    var body: some View {
        Page {
            DetailHeader(title: "Measurements", subtitle: "Tape every Sunday morning · inches").appear()
            Panel {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Waist").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Spacer()
                    Delta(text: "▼ 1.1 in since Aug 17", good: true)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("33.5").font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text("in").font(TypeScale.secondary).foregroundStyle(look.mute)
                }
                Chart {
                    ForEach(waist) { p in
                        LineMark(x: .value("d", p.date), y: .value("in", p.value)).foregroundStyle(look.ink).interpolationMethod(.monotone)
                        PointMark(x: .value("d", p.date), y: .value("in", p.value)).foregroundStyle(look.ink).symbolSize(20)
                    }
                }
                .chartYScale(domain: 33...35)
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 14)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule); AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
                .frame(height: 140).padding(.top, 8)
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Latest", detail: "Sunday, Oct 4", action: "Add")
                VStack(spacing: 0) {
                    m("Chest", "41.0", "▲ 0.25"); Rule()
                    m("Upper arm, flexed", "15.25", "▲ 0.25"); Rule()
                    m("Waist at navel", "33.5", "▼ 0.25"); Rule()
                    m("Hips", "38.75", "–"); Rule()
                    m("Thigh", "23.5", "▲ 0.25"); Rule()
                    m("Neck", "15.5", "–")
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Body composition", detail: "scale estimate")
                VStack(spacing: 0) {
                    Line(title: "Body fat", detail: "RENPHO · bioimpedance, ±3%") { Value(text: "16.8", unit: "%") }
                    Rule()
                    Line(title: "Lean mass", detail: "Derived from weight and body fat") { Value(text: "148.4", unit: "lb") }
                }
                .padding(.horizontal, 4)
            }
        }
    }
    func m(_ n: String, _ v: String, _ d: String) -> some View {
        HStack {
            Text(n).font(TypeScale.body).foregroundStyle(look.ink)
            Spacer()
            Text(d).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute).frame(width: 60, alignment: .trailing)
            Text(v).font(.system(size: 16).monospacedDigit()).foregroundStyle(look.ink).frame(width: 60, alignment: .trailing)
        }
        .padding(.vertical, 11)
    }
}

// MARK: Projections

struct ProjectionsView: View {
    @Environment(\.look) var look
    let past = Array(Sample.weightAvg.suffix(42))
    var future: [(Date, Double, Double, Double)] {
        (0...8).map { w in
            let d = Calendar.current.date(byAdding: .day, value: w * 7, to: Sample.today)!
            let mid = 179.1 - 0.52 * Double(w)
            let spread = 0.25 * Double(w)
            return (d, mid, mid - spread, mid + spread)
        }
    }
    var body: some View {
        Page {
            DetailHeader(title: "Projections", subtitle: "If the last 6 weeks continue").appear()
            Panel {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("175").font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text("lb around Nov 24").font(TypeScale.secondary).foregroundStyle(look.mute)
                }
                Text("Range Nov 12 – Dec 9 · losing about 0.5 lb a week").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 2)
                Chart {
                    ForEach(past) { p in
                        LineMark(x: .value("d", p.date), y: .value("lb", p.value), series: .value("s", "past"))
                            .foregroundStyle(look.ink).interpolationMethod(.monotone)
                    }
                    ForEach(future, id: \.0) { f in
                        AreaMark(x: .value("d", f.0), yStart: .value("lo", f.2), yEnd: .value("hi", f.3))
                            .foregroundStyle(look.accent.opacity(0.16))
                        LineMark(x: .value("d", f.0), y: .value("lb", f.1), series: .value("s", "future"))
                            .foregroundStyle(look.accent).lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    }
                    RuleMark(y: .value("goal", 175)).foregroundStyle(look.mute.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        .annotation(position: .top, alignment: .leading) { Text("Goal 175").font(.system(size: 10)).foregroundStyle(look.mute) }
                }
                .chartYScale(domain: 172...183)
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 21)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule); AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
                .frame(height: 210).padding(.top, 14)
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Scenarios")
                VStack(spacing: 0) {
                    scen("Keep going as you are", "2,388 kcal on complete days", "Nov 24", true)
                    Rule(); scen("Eat 2,250 on training days", "about −140 kcal a day", "Nov 13", false)
                    Rule(); scen("Add two 30-minute walks", "about −250 kcal a week", "Nov 19", false)
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Strength")
                VStack(spacing: 0) {
                    Line(title: "Bench Press", detail: "est. 1RM 221 lb, gaining about 1.6 lb a week") { Value(text: "225 by Oct 20") }
                    Rule()
                    Line(title: "Squat", detail: "est. 1RM 287 lb, gaining about 2 lb a week") { Value(text: "300 by Nov 30") }
                }
                .padding(.horizontal, 4)
            }
            Text("Projections are a straight line through your recent average. They aren't advice and they'll move as you log.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
    }
    func scen(_ t: String, _ d: String, _ v: String, _ on: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(t).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
            Text(v).font(.system(size: 15, weight: on ? .medium : .regular).monospacedDigit()).foregroundStyle(on ? look.accentInk : look.ink)
        }
        .padding(.vertical, 11)
    }
}
