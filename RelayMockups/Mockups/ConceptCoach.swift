import SwiftUI
import Charts

// MARK: K1 Sheet from orb (current)

struct CoachSheetConcept: View {
    var body: some View {
        AppShell(selected: 0) { TodayView() }
            .autoSheet([.large]) { CoachSheet(showMemory: false) }
    }
}

// MARK: K2 Coach is the home tab

let coachTabs: [(String, String)] = [("Eden", "text.bubble"), ("Food", "fork.knife"), ("Training", "dumbbell"),
                                      ("Trends", "chart.xyaxis.line"), ("Care", "heart.text.square")]

struct CoachHomeConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        AppShell(tabs: coachTabs, selected: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        OrbView(state: step == 2 ? .speaking : .idle, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Eden").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                            Text("Tuesday, October 6").font(TypeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                    .padding(.top, 6).appear()
                    if step == 1 { morning } else { answer }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(PageBackground())
            .overlay(alignment: .top) { TopFade() }
            .safeAreaInset(edge: .bottom) { Composer().padding(.horizontal, 14).padding(.bottom, 8) }
        }
    }

    var morning: some View {
        VStack(alignment: .leading, spacing: 16) {
            say("Morning. Short night but a good one: 7h 24m, your most deep sleep in two weeks.")
            Panel(padding: 14, radius: 18) {
                HStack(spacing: 12) {
                    MiniStat(label: "Sleep", value: "7h 24m", target: "7.5h", color: Domain.sleep(look), progress: 0.987)
                    MiniStat(label: "Recovery", value: "64", unit: "%", color: Domain.recovery(64, look), progress: 0.64)
                    MiniStat(label: "Weight", value: "179.1", unit: "lb", note: "7-day ▼ 0.6", noteGood: true)
                }
            }
            say("Protein is the one to watch. You've missed 180 g two days running. Lunch and dinner are planned; they get you to 158 g.")
            Panel(padding: 14, radius: 18) {
                HStack {
                    Text("Protein").font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    (Text("38").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                     + Text(" + 120 planned / 180 g").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute))
                }
                PlannedTicks(done: 38, planned: 158, target: 180).padding(.top, 8)
            }
            say("Lower A is next in your rotation. Northside is usually quiet at 5:30.")
            HStack(spacing: 8) {
                pill("Plan it for 5:30", primary: true)
                pill("Not today", primary: false)
            }
        }
        .appear(0.03)
    }

    var answer: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Rectangle().fill(look.rule).frame(height: 0.5)
                Text("This morning · 4 messages").font(TypeScale.caption).foregroundStyle(look.faint).fixedSize()
                Rectangle().fill(look.rule).frame(height: 0.5)
            }
            UserBubble(text: "How's my protein been this week?")
            say("Good, with one miss. 5 of 6 logged days hit 180 g and the average is 184 g. Sunday was 162 g: lunch was late and small.")
            Panel(padding: 14, radius: 18) {
                HStack {
                    Text("Protein · last 7 days").font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    Text("floor 180 g").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                ProteinWeekChart().padding(.top, 8)
            }
            say("Today you're at 38 g. A shake at 4 PM keeps the streak.")
            FlowChips(items: [("fork.knife", "Food · 7 days"), ("target", "Your plan")])
            HStack(spacing: 8) {
                pill("Remind me at 4", primary: true)
                pill("Show Sunday", primary: false)
            }
        }
        .appear(0.03)
    }

    func say(_ t: String) -> some View {
        Text(t).font(.system(size: 17)).foregroundStyle(look.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
    func pill(_ t: String, primary: Bool) -> some View {
        Text(t).font(.system(size: 14, weight: .medium)).foregroundStyle(primary ? look.onPrimary : look.ink)
            .padding(.horizontal, 14).frame(height: 36)
            .background {
                if primary { Capsule().fill(look.primaryFill) }
                else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
            }
    }
}

/// Ticks that show eaten (solid), planned (outlined tint) and the gap.
struct PlannedTicks: View {
    var done: Double; var planned: Double; var target: Double
    @Environment(\.look) var look
    var body: some View {
        let n = 44
        HStack(spacing: 2.5) {
            ForEach(0..<n, id: \.self) { i in
                let pos = (Double(i) + 0.5) / Double(n) * target
                Capsule().fill(pos <= done ? Domain.protein(look) : (pos <= planned ? Domain.protein(look).opacity(0.35) : look.track))
            }
        }
        .frame(height: 10)
    }
}

struct ProteinWeekChart: View {
    @Environment(\.look) var look
    let days: [(String, Double)] = [("W", 186), ("T", 0), ("F", 191), ("S", 182), ("S", 162), ("M", 188), ("T", 185)]
    var body: some View {
        Chart {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                BarMark(x: .value("Day", "\(i)"), y: .value("g", d.1 == 0 ? 0 : d.1), width: .ratio(0.5))
                    .foregroundStyle(d.1 == 0 ? look.track : (d.1 >= 180 ? Domain.protein(look) : look.amber))
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            }
            RuleMark(y: .value("Floor", 180)).foregroundStyle(look.mute.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .chartYScale(domain: 0...220)
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self), let i = Int(s) {
                        Text(days[i].1 == 0 ? "\(days[i].0) partial" : days[i].0).font(.system(size: 10)).foregroundStyle(look.faint)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 90, 180]) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
            }
        }
        .frame(height: 120)
    }
}

// MARK: K3 Ambient

struct CoachAmbientConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        if step == 1 {
            LockScreen(time: "4:02") {
                VStack(spacing: 10) {
                    Spacer().frame(height: 210)
                    NotificationPlatter(title: "Morning brief", bodyText: "Short night, good quality. Two things today: protein to 180 g, and Lower A.", when: "6:52 AM")
                    VStack(spacing: 8) {
                        NotificationPlatter(title: "62 g protein to go", bodyText: "Dinner covers 48 g. A Core Power now closes the gap (42 g).", when: "now")
                        HStack(spacing: 8) {
                            action("Log Core Power")
                            action("Later")
                        }
                    }
                }
            }
        } else {
            AppShell(selected: 1) {
                Page(spacing: 22) {
                    PageHeader(title: "Food", subtitle: "Tuesday, October 6 · 4:02 PM").appear()
                    Panel {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("1,690").font(TypeScale.serifBig).foregroundStyle(look.ink)
                            Text("of 2,450 kcal").font(TypeScale.secondary).foregroundStyle(look.mute)
                            Spacer()
                            Text("760 left").font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(Domain.calories(look))
                        }
                        Ticks(value: 1690, target: 2450, color: Domain.calories(look), count: 48, height: 22, arch: true).padding(.top, 10)
                        HStack(spacing: 14) {
                            MacroColumn(name: "Protein", value: 118, target: 180, color: Domain.protein(look))
                            MacroColumn(name: "Carbs", value: 171, target: 240, color: Domain.carbs(look))
                            MacroColumn(name: "Fat", value: 52, target: 75, color: Domain.fat(look))
                        }
                        .padding(.top, 20)
                    }
                    .appear(0.02)
                    MealBlock(title: "Breakfast", kcal: "412 kcal") {
                        FoodLine(name: "Usual breakfast", amount: "Oikos Pro, berries, granola, latte", kcal: 412)
                    }
                    MealBlock(title: "Lunch", kcal: "820 kcal") {
                        FoodLine(name: "Chicken burrito bowl", amount: "1 bowl · double chicken", kcal: 820, badge: (.estimate, "Estimate"))
                    }
                    MealBlock(title: "Snack", kcal: "458 kcal") {
                        FoodLine(name: "Apple, almonds, string cheese", amount: "3 items", kcal: 458)
                    }
                    CoachNote(text: "Dinner is planned (48 g), so you'd finish at 166 g, 14 g under your floor. Add a Core Power to this snack?",
                              actions: ["Add · 42 g", "Not today"], stamp: "Eden")
                        .appear(0.05)
                    MealBlock(title: "Dinner", kcal: "planned") {
                        HStack {
                            Text("Salmon, rice, greens").font(TypeScale.body).foregroundStyle(look.mute)
                            Spacer()
                            Text("Planned").font(TypeScale.label).foregroundStyle(look.faint)
                        }
                        .padding(.vertical, 11)
                    }
                }
            }
        }
    }
    func action(_ t: String) -> some View {
        Text(t).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial))
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.3)))
    }
}
