import SwiftUI
import Charts

// MARK: D2 Ask-first

struct AskTrendsView: View {
    var step: Int
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 22) {
            PageHeader(title: "Trends", subtitle: step == 1 ? "Four things that matter, and anything you ask" : "Answer").appear()
            if step == 1 { home } else { answer }
        }
    }

    var askField: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.magnifyingglass").foregroundStyle(look.mute)
            Text("Ask about your data").font(TypeScale.body).foregroundStyle(look.faint)
            Spacer()
            Image(systemName: "mic.fill").font(.system(size: 15)).foregroundStyle(look.onAccent)
                .frame(width: 34, height: 34).background(Circle().fill(look.accent))
        }
        .padding(.leading, 16).padding(.trailing, 7).frame(height: 50)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    var home: some View {
        VStack(alignment: .leading, spacing: 22) {
            askField.appear(0.02)
            Panel {
                HStack(alignment: .firstTextBaseline) {
                    Text("Weight").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Spacer()
                    Text("179.1 lb · ▼ 3.4 in 60 days").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute)
                }
                WeightChart(raw: Sample.weight, avg: Sample.weightAvg, height: 120).padding(.top, 10)
            }
            .appear(0.04)
            Panel {
                Text("Your commandments · 30 days").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                VStack(spacing: 14) {
                    habit("Protein floor 180 g", "24 of 30", Sample.proteinFloor)
                    habit("Sleep 7.5 h or more", "21 of 30", Sample.sleepTarget)
                    habit("8–10k steps", "22 of 30", Sample.steps)
                    habit("Lift 4× a week", "13 sessions", Sample.training)
                }
                .padding(.top, 14)
            }
            .appear(0.06)
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "You asked")
                VStack(spacing: 0) {
                    Line(symbol: "bubble.left", title: "Does short sleep hurt my bench?", detail: "Yesterday · pinned", chevron: true)
                    Rule(inset: 34)
                    Line(symbol: "bubble.left", title: "Coffee after 2 PM and my sleep", detail: "Sept 30", chevron: true)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    func habit(_ n: String, _ v: String, _ m: [DayMark]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(n).font(TypeScale.secondary).foregroundStyle(look.ink)
                Spacer()
                Text(v).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            RoutineBars(marks: m, height: 14)
        }
    }

    var answer: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("“Does short sleep hurt my bench?”").font(.system(size: 24, design: .serif)).foregroundStyle(look.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("A little. After nights under 7 hours, your top bench set came out about 3% lighter: estimated 1RM 228 lb versus 235 lb.")
                .font(.system(size: 17)).foregroundStyle(look.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Panel {
                HStack {
                    Text("Sleep the night before vs bench e1RM").font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                }
                SleepBenchScatter().padding(.top, 10)
                HStack(spacing: 14) {
                    legend(look.amber, "under 7 h · 9 sessions")
                    legend(look.ink, "7 h or more · 15")
                }
                .padding(.top, 10)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(look.mute).padding(.top, 2)
                Text("24 sessions since July. Small sample: treat it as a hint, not a rule. Recovery and time of day weren't controlled for.")
                    .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
            }
            FlowChips(items: [("moon", "WHOOP sleep"), ("dumbbell", "Bench · 24 sessions")])
            HStack(spacing: 10) {
                Button("Ask a follow-up") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Pin to Trends") {}.buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }
        .appear(0.03)
    }

    func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) { Circle().fill(c).frame(width: 7, height: 7); Text(t).font(TypeScale.caption).foregroundStyle(look.mute) }
    }
}

struct SleepBenchScatter: View {
    @Environment(\.look) var look
    var pts: [(Double, Double)] {
        (0..<24).map { i in
            let sleep = 5.9 + 2.5 * (0.5 + 0.5 * Sample.rand(i, 4.4))
            let e = 222 + (sleep - 6) * 4.2 + 3.5 * Sample.rand(i, 8.1)
            return (sleep, e)
        }
    }
    var body: some View {
        Chart {
            RuleMark(x: .value("7 h", 7.0)).foregroundStyle(look.mute.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ForEach(pts.indices, id: \.self) { i in
                PointMark(x: .value("Sleep", pts[i].0), y: .value("e1RM", pts[i].1))
                    .symbolSize(40)
                    .foregroundStyle(pts[i].0 < 7 ? look.amber : look.ink)
            }
        }
        .chartXScale(domain: 5.8...8.5)
        .chartYScale(domain: 215...245)
        .chartXAxis {
            AxisMarks(values: [6, 7, 8]) { v in
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0) h").font(.system(size: 10)).foregroundStyle(look.faint) }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [220, 230, 240]) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: 170)
    }
}

// MARK: D3 Weekly story

struct WeeklyStoryView: View {
    var step: Int
    @Environment(\.look) var look

    func week(_ vals: [Double]) -> [Sample.Point] {
        vals.enumerated().map { Sample.Point(date: Sample.day($0.offset - 7), value: $0.element) }
    }

    var body: some View {
        Page(spacing: 22) {
            PageHeader(title: "This week", subtitle: "Sep 29 – Oct 5 · written Monday, 7:00 AM").appear()
            Text("A solid week. You lifted four times, held protein on five of six logged days and the trend kept moving down. Sleep is the one thing that slipped.")
                .font(.system(size: 21, design: .serif)).foregroundStyle(look.ink).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .appear(0.02)
            story("Weight kept falling, a little slower than planned.", "7-day average 179.1 lb · ▼ 0.6 this week") {
                WeightChart(raw: Sample.weight.suffix(28).map { $0 }, avg: Sample.weightAvg.suffix(28).map { $0 }, height: 130)
            }
            story("Protein held on 5 of 6 days.", "Sunday 162 g; Wednesday partial, not counted") {
                BarsChart(points: week([186, 191, 140, 182, 188, 185, 162]), color: Domain.protein(look), height: 110, target: 180)
            }
            story("Sleep slipped: 2 of 7 nights over 7.5 h.", "Average 7h 03m · late nights Thu and Fri") {
                BarsChart(points: week([7.6, 6.9, 7.2, 6.4, 6.6, 7.8, 6.9]), color: Domain.sleep(look), height: 110, target: 7.5)
            }
            .id("c3")
            story("Steps were steady.", "Average 9,140 · under 8k only on Sunday") {
                BarsChart(points: week([9800, 10400, 8900, 9300, 8600, 9900, 7100]), color: look.mute, height: 110, target: 8000)
            }
            Panel {
                HStack(spacing: 10) {
                    OrbView(state: .idle, size: 24)
                    Text("Next week, one thing").font(TypeScale.label).foregroundStyle(look.mute)
                }
                Text("Lights out by 10:30 on weeknights. Everything else, keep doing.")
                    .font(.system(size: 19, design: .serif)).foregroundStyle(look.ink).padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer()
                    Text("Add to plan").font(.system(size: 14, weight: .medium)).foregroundStyle(look.onPrimary)
                        .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(look.primaryFill))
                }
                .padding(.top, 12)
            }
        }
    }

    func story<C: View>(_ head: String, _ sub: String, @ViewBuilder chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(head).font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Text(sub).font(TypeScale.label).foregroundStyle(look.mute)
            }
            .padding(.horizontal, 4)
            Panel(padding: 14, radius: 18) { chart() }
        }
    }
}
