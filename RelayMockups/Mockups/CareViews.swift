import SwiftUI
import Charts

struct Commandment: View {
    var n: Int
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(roman(n)).font(.system(size: 14, weight: .regular, design: .serif)).foregroundStyle(look.faint)
                .frame(width: 30, alignment: .trailing)
            Text(text).font(TypeScale.serifBody).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 9)
    }
    func roman(_ n: Int) -> String { ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"][n - 1] }
}

struct HabitLine: View {
    var title: String
    var detail: String
    var streak: String
    var marks: [DayMark]
    var done: Bool
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().strokeBorder(done ? look.accent : look.faint, lineWidth: 1.5)
                    if done {
                        Circle().fill(look.accent)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent)
                    }
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(TypeScale.body).foregroundStyle(look.ink)
                    Text(detail).font(TypeScale.label).foregroundStyle(look.mute)
                }
                Spacer()
                Text(streak).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute)
            }
            RoutineBars(marks: marks, height: 14).padding(.leading, 34)
        }
        .padding(.vertical, 12)
    }
}

struct CareView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            PageHeader(title: "Care", subtitle: "Your plan, check-ins and health records").appear()

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "My plan", detail: "\(Sample.commandments.count) commandments", action: "See all")
                Panel(padding: 16) {
                    ForEach(0..<3, id: \.self) { i in
                        Commandment(n: i + 1, text: Sample.commandments[i])
                        if i < 2 { Rule(inset: 44) }
                    }
                }
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Checklist", detail: "today · 2 of 5", action: "Edit")
                Panel(padding: 16) {
                    HabitLine(title: "Creatine 5 g", detail: "Morning", streak: "26 days", marks: Sample.proteinFloor, done: true)
                    Rule(inset: 34)
                    HabitLine(title: "Vitamin D3 2,000 IU", detail: "With breakfast", streak: "12 days", marks: Sample.steps, done: true)
                    Rule(inset: 34)
                    HabitLine(title: "Walk after lunch", detail: "10 minutes", streak: "3 days", marks: Sample.training, done: false)
                    Rule(inset: 34)
                    HabitLine(title: "Lights out by 11", detail: "Phone on the charger", streak: "4 days", marks: Sample.sleepTarget, done: false)
                }
            }
            .id("checklist")

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Check-in", detail: "yesterday 9:12 PM")
                Panel {
                    HStack(spacing: 0) {
                        score("Energy", 4); score("Mood", 4); score("Soreness", 2); score("Stress", 3)
                    }
                    Rule().padding(.vertical, 14)
                    HStack {
                        Text("Today's check-in takes ten seconds.").font(TypeScale.label).foregroundStyle(look.mute)
                        Spacer()
                        Button("Check in") {}.buttonStyle(RelayButton(kind: .primary)).controlSize(.small)
                            .scaleEffect(0.88, anchor: .trailing)
                    }
                }
            }
            .id("checkin")

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Journal", action: "Write")
                Panel {
                    Text("Monday, October 5").font(TypeScale.caption).foregroundStyle(look.faint)
                    Text("Slept badly after the late espresso. Legs felt fine on Lower B anyway. Need to stop the 4 PM coffee — it's not worth it.")
                        .font(TypeScale.serifBody).foregroundStyle(look.ink).lineSpacing(3).padding(.top, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Supplements", detail: "today", action: "Timeline")
                Panel(padding: 16) { SupplementTimeline(compact: true) }
            }
            .id("supplements")

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Labs", detail: "latest Aug 12", action: "See all")
                Panel {
                    LabMarkerChart()
                }
            }
            .id("labs")

            HStack(spacing: 6) {
                Image(systemName: "checkmark.icloud").font(.system(size: 12)).foregroundStyle(look.faint)
                Text("Synced 9:38 AM").font(TypeScale.caption).foregroundStyle(look.faint)
            }
            .frame(maxWidth: .infinity)
        }
    }
    func score(_ k: String, _ v: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(k).font(TypeScale.caption).foregroundStyle(look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(v)").font(TypeScale.serifMid).foregroundStyle(look.ink)
                Text("/5").font(TypeScale.caption).foregroundStyle(look.faint)
            }
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { i in
                    Capsule().fill(i <= v ? look.ink.opacity(0.85) : look.track).frame(width: 9, height: 4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Supplement timeline

struct SupplementTimeline: View {
    var compact = false
    @Environment(\.look) var look
    struct Item { let time: String; let name: String; let dose: String; let state: Int } // 0 taken, 1 ask, 2 later
    var items: [Item] {
        let all = [
            Item(time: "8:02 AM", name: "Creatine monohydrate", dose: "5 g", state: 0),
            Item(time: "8:02 AM", name: "Vitamin D3", dose: "2,000 IU", state: 0),
            Item(time: "1:00 PM", name: "Fish oil", dose: "2 g EPA/DHA", state: 1),
            Item(time: "9:30 PM", name: "Magnesium glycinate", dose: "400 mg", state: 2),
        ]
        return all
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let it = items[i]
                HStack(alignment: .top, spacing: 14) {
                    Text(it.time).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                        .frame(width: 58, alignment: .trailing).padding(.top, 3)
                    VStack(spacing: 0) {
                        Circle()
                            .fill(it.state == 0 ? look.accent : (it.state == 1 ? look.amber : Color.clear))
                            .overlay(Circle().strokeBorder(it.state == 2 ? look.faint : .clear, lineWidth: 1.5))
                            .frame(width: 10, height: 10).padding(.top, 5)
                        if i < items.count - 1 { Rectangle().fill(look.rule).frame(width: 1).frame(maxHeight: .infinity) }
                    }
                    .frame(width: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(TypeScale.body).foregroundStyle(it.state == 2 ? look.mute : look.ink)
                        Text(it.dose + (it.state == 0 ? " · taken" : it.state == 2 ? " · with dinner" : "")).font(TypeScale.label).foregroundStyle(look.mute)
                        if it.state == 1 {
                            HStack(spacing: 8) {
                                Text("Did you take it?").font(TypeScale.label).foregroundStyle(look.amber)
                                Spacer()
                                Text("No").font(.system(size: 14, weight: .medium)).foregroundStyle(look.mute)
                                    .padding(.horizontal, 14).frame(height: 30)
                                    .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.16)))
                                Text("Yes").font(.system(size: 14, weight: .medium)).foregroundStyle(look.onPrimary)
                                    .padding(.horizontal, 14).frame(height: 30)
                                    .background(Capsule().fill(look.primaryFill))
                            }
                            .padding(.top, 8)
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
    }
}

struct SupplementsView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "Supplements", subtitle: "Tuesday, October 6").appear()
            Panel { SupplementTimeline() }.appear(0.03)
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Last 30 days")
                Panel {
                    VStack(alignment: .leading, spacing: 16) {
                        row("Creatine", "28 of 30", Sample.proteinFloor)
                        row("Vitamin D3", "26 of 30", Sample.steps)
                        row("Fish oil", "19 of 30", Sample.sleepTarget)
                        row("Magnesium", "24 of 30", Sample.proteinFloor.reversed())
                    }
                }
            }
            Text("Only what you record counts. Scheduled isn't the same as taken.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
    }
    func row(_ n: String, _ v: String, _ m: [DayMark]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack { Text(n).font(TypeScale.secondary).foregroundStyle(look.ink); Spacer(); Text(v).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute) }
            RoutineBars(marks: m, height: 16)
        }
    }
}

// MARK: Labs

struct LabMarkerChart: View {
    var tall = false
    @Environment(\.look) var look
    let pts: [(String, Double)] = [("Nov '25", 24), ("Feb '26", 31), ("May '26", 42), ("Aug '26", 48)]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vitamin D, 25-OH").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Text("Range on report 30–100 ng/mL").font(TypeScale.caption).foregroundStyle(look.mute)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("48").font(TypeScale.serifMid).foregroundStyle(look.ink)
                    Text("ng/mL").font(TypeScale.caption).foregroundStyle(look.mute)
                }
            }
            Chart {
                RectangleMark(xStart: nil, xEnd: nil, yStart: .value("lo", 30), yEnd: .value("hi", 60))
                    .foregroundStyle(look.good.opacity(look.isGlass ? 0.1 : 0.1))
                ForEach(pts, id: \.0) { p in
                    LineMark(x: .value("d", p.0), y: .value("v", p.1)).foregroundStyle(look.ink)
                    PointMark(x: .value("d", p.0), y: .value("v", p.1)).foregroundStyle(p.1 < 30 ? look.amber : look.ink).symbolSize(30)
                }
            }
            .chartYScale(domain: 15...60)
            .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
            .chartYAxis { AxisMarks(position: .trailing, values: [20, 30, 40, 50]) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule); AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
            .frame(height: tall ? 170 : 120).padding(.top, 12)
            Text("Shaded: in range · confirmed against your Quest reports").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
        }
    }
}

struct LabsView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "Labs", subtitle: "4 reports · latest August 12").appear()
            Panel { LabMarkerChart(tall: true) }.appear(0.03)
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "August 12, 2026", detail: "Quest Diagnostics")
                VStack(spacing: 0) {
                    lab("Ferritin", "84", "ng/mL", "30–400", true); Rule()
                    lab("LDL cholesterol", "112", "mg/dL", "< 100", false); Rule()
                    lab("HDL cholesterol", "58", "mg/dL", "> 39", true); Rule()
                    lab("Hemoglobin A1c", "5.1", "%", "< 5.7", true); Rule()
                    lab("Testosterone, total", "612", "ng/dL", "264–916", true); Rule()
                    lab("TSH", "1.8", "mIU/L", "0.4–4.5", true)
                }
                .padding(.horizontal, 4)
            }
            VStack(spacing: 0) {
                Line(symbol: "doc.text", title: "Quest report, Aug 12", detail: "PDF · 6 pages · 11 values confirmed", chevron: true)
                Rule(inset: 34)
                Line(symbol: "doc.text", title: "Quest report, May 20", detail: "PDF · 4 pages · 8 values confirmed", chevron: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 4).relaySurface(radius: 16)
        }
    }
    func lab(_ n: String, _ v: String, _ u: String, _ r: String, _ ok: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink)
                Text("Range \(r)").font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Spacer()
            if !ok { Text("Above range").font(TypeScale.caption).foregroundStyle(look.amber) }
            Text(v).font(.system(size: 16, weight: .medium).monospacedDigit()).foregroundStyle(ok ? look.ink : look.amber)
            Text(u).font(TypeScale.caption).foregroundStyle(look.mute).frame(width: 44, alignment: .leading)
        }
        .padding(.vertical, 10)
    }
}

// MARK: Plan

struct PlanView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "My plan", subtitle: "From your workbook · updated Sept 21").appear()
            Panel(padding: 18) {
                ForEach(Sample.commandments.indices, id: \.self) { i in
                    Commandment(n: i + 1, text: Sample.commandments[i]).appear(Double(i) * 0.02)
                    if i < Sample.commandments.count - 1 { Rule(inset: 44) }
                }
            }
            Text("Eden reads this plan before every answer.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
    }
}

// MARK: Journal

struct JournalView: View {
    @Environment(\.look) var look
    let entries: [(String, String)] = [
        ("Monday, October 5", "Slept badly after the late espresso. Legs felt fine on Lower B anyway. Need to stop the 4 PM coffee — it's not worth it."),
        ("Saturday, October 3", "Good week. Bench moved well, 190 felt light for the first set. Shoulder is quiet."),
        ("Thursday, October 1", "Travel day tomorrow. Packed the shaker and two bars. Plan: hotel gym before the 10 AM."),
    ]
    var body: some View {
        Page {
            DetailHeader(title: "Journal", subtitle: "Private · only you can read this").appear()
            HStack(spacing: 10) {
                Text("How's it going?").font(TypeScale.serifBody).foregroundStyle(look.faint)
                Spacer()
                Image(systemName: "mic").foregroundStyle(look.mute)
            }
            .padding(.horizontal, 16).frame(height: 52).relaySurface(radius: 16)
            ForEach(entries.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    Text(entries[i].0).font(TypeScale.caption).foregroundStyle(look.faint)
                    Text(entries[i].1).font(TypeScale.serifBody).foregroundStyle(look.ink).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                if i < entries.count - 1 { Rule() }
            }
        }
    }
}

// MARK: Check-in sheet

struct CheckInSheet: View {
    @Environment(\.look) var look
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Check in").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                    Text("Tuesday, 9:41 AM").font(TypeScale.subtitle).foregroundStyle(look.mute)
                }
                scale("Energy", 4, ["Drained", "Great"])
                scale("Mood", 3, ["Low", "Great"])
                scale("Soreness", 2, ["None", "Very sore"])
                scale("Stress", 3, ["Calm", "Overloaded"])
                HStack {
                    Text("Add a note").font(TypeScale.body).foregroundStyle(look.faint)
                    Spacer()
                    Image(systemName: "mic").foregroundStyle(look.mute)
                }
                .padding(.horizontal, 14).frame(height: 48).relaySurface(radius: 14)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.top, 4)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) {}.tint(look.ink) }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {}.fontWeight(.medium).buttonStyle(.glassProminent).tint(look.accent) }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.fraction(0.78)])
    }
    func scale(_ name: String, _ v: Int, _ ends: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(name).font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text("\(ends[0]) – \(ends[1])").font(TypeScale.caption).foregroundStyle(look.faint)
            }
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { i in
                    Text("\(i)").font(.system(size: 17, weight: i == v ? .semibold : .regular, design: .serif))
                        .foregroundStyle(i == v ? look.onPrimary : look.ink)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(i == v ? look.primaryFill : look.track.opacity(0.7)))
                }
            }
        }
    }
}
