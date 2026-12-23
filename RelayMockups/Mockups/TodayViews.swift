import SwiftUI

// MARK: Shared nutrition pieces

struct MacroRow: View {
    var name: String
    var value: Double
    var target: Double
    var color: Color
    var unit = "g"
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(color).frame(width: 7, height: 7).offset(y: -1)
                Text(name).font(TypeScale.secondary).foregroundStyle(look.ink)
                Spacer()
                Text("\(Fmt.n(value))").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                + Text(target > 0 ? " / \(Fmt.n(target)) \(unit)" : " \(unit)").font(.system(size: 13).monospacedDigit()).foregroundStyle(look.mute)
            }
            // No target (e.g. carbs/fat on the user's server): the amount alone, no bar to fill.
            if target > 0 { Ticks(value: value, target: target, color: color, count: 44, height: 10) }
        }
    }
}

struct CaloriesHero: View {
    var eaten: Double = 1640
    var target: Double = 2450
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("1,640").font(TypeScale.serifBig).foregroundStyle(look.ink)
                Text("of 2,450 kcal").font(TypeScale.secondary).foregroundStyle(look.mute)
                Spacer()
                Text("810 left").font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(Domain.calories(look))
            }
            Ticks(value: eaten, target: target, color: Domain.calories(look), count: 48, height: 22, arch: true)
        }
    }
}

struct CheckLine: View {
    var done: Bool
    var title: String
    var detail: String?
    var trailing: String? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().strokeBorder(done ? look.accent : look.faint, lineWidth: 1.5)
                if done {
                    Circle().fill(look.accent)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent)
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(TypeScale.body).foregroundStyle(done ? look.mute : look.ink)
                if let detail { Text(detail).font(TypeScale.label).foregroundStyle(look.faint) }
            }
            Spacer()
            if let trailing { Text(trailing).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute) }
        }
        .padding(.vertical, 10)
    }
}

// MARK: Sleep

struct SleepStages: View {
    @Environment(\.look) var look
    // minutes: awake, rem, light, deep
    let parts: [(String, Double)] = [("Awake", 26), ("REM", 98), ("Light", 232), ("Deep", 88)]
    var body: some View {
        let total = parts.map(\.1).reduce(0, +)
        let sleep = Domain.sleep(look)
        let shades: [Color] = [look.faint.opacity(0.6), sleep.opacity(0.95), sleep.opacity(0.55), sleep.opacity(0.3)]
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(parts.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(shades[i])
                            .frame(width: max(4, (g.size.width - 6) * parts[i].1 / total))
                    }
                }
            }
            .frame(height: 10)
            HStack(spacing: 0) {
                ForEach(parts.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 1.5).fill(shades[i]).frame(width: 8, height: 8)
                            Text(parts[i].0).font(TypeScale.caption).foregroundStyle(look.mute)
                        }
                        Text(fmt(parts[i].1)).font(.system(size: 14).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
    func fmt(_ m: Double) -> String { let h = Int(m) / 60, mm = Int(m) % 60; return h > 0 ? "\(h)h \(mm)m" : "\(mm)m" }
}

// MARK: Recovery / strain equal cards

struct RecoveryCard: View {
    @Environment(\.look) var look
    var body: some View {
        let c = Domain.recovery(64, look)
        Panel(padding: 16, radius: 18) {
            HStack {
                Text("Recovery").font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("64").font(TypeScale.serifBig).foregroundStyle(look.ink)
                Text("%").font(TypeScale.secondary).foregroundStyle(look.mute)
            }
            .padding(.top, 4)
            Ticks(value: 64, target: 100, color: c, count: 22, height: 12).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                metric("HRV", "41 ms", "▲ 2")
                metric("RHR", "54 bpm", "▼ 2")
            }
            .padding(.top, 12)
        }
    }
    func metric(_ k: String, _ v: String, _ d: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(TypeScale.caption).foregroundStyle(look.mute).frame(width: 30, alignment: .leading)
            Text(v).font(.system(size: 13).monospacedDigit()).foregroundStyle(look.ink)
            Spacer()
            Text(d).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.good)
        }
    }
}

struct StrainCard: View {
    @Environment(\.look) var look
    var body: some View {
        Panel(padding: 16, radius: 18) {
            HStack {
                Text("Strain").font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("8.4").font(TypeScale.serifBig).foregroundStyle(look.ink)
                Text("so far").font(TypeScale.secondary).foregroundStyle(look.mute)
            }
            .padding(.top, 4)
            Ticks(value: 8.4, target: 21, color: Domain.strain(look), count: 22, height: 12).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                row("Target", "12–14")
                row("Active", "1h 12m")
            }
            .padding(.top, 12)
        }
    }
    func row(_ k: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(TypeScale.caption).foregroundStyle(look.mute)
            Spacer()
            Text(v).font(.system(size: 13).monospacedDigit()).foregroundStyle(look.ink)
        }
    }
}

// MARK: Today

struct TodayView: View {
    @Environment(\.look) var look
    var offline: Bool { Mock.current.state == "offline" || Mock.current.screen == "offline" }

    var body: some View {
        Page {
            PageHeader(title: "Today", subtitle: "Tuesday, October 6", orb: offline ? .idle : .idle)
                .appear()

            if offline { OfflineStrip().appear(0.02) }

            // Sleep first
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Sleep", detail: "WHOOP · last night", action: "Details")
                Panel {
                    HStack(alignment: .firstTextBaseline) {
                        Text("7h 24m").font(TypeScale.serifBig).foregroundStyle(look.ink)
                        Text("asleep").font(TypeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("Target 8h 00m").font(TypeScale.label).foregroundStyle(look.mute)
                            Text("10:52 PM – 6:41 AM").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                        }
                    }
                    Ticks(value: 7.4, target: 8, color: Domain.sleep(look), count: 48, height: 10).padding(.top, 10)
                    SleepStages().padding(.top, 18)
                }
            }
            .appear(0.04)
            .id("sleep")

            // Recovery and strain, equal size
            HStack(spacing: 12) {
                RecoveryCard()
                StrainCard()
            }
            .appear(0.06)
            .id("recovery")

            // Inline HRV/RHR
            Panel {
                HStack(alignment: .firstTextBaseline) {
                    Text("Heart rate variability").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Spacer()
                    Text("41 ms").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                }
                Text("Your normal 33–44 ms · 30 days").font(TypeScale.caption).foregroundStyle(look.mute).padding(.top, 2)
                BaselineChart(points: Array(Sample.hrv.suffix(14)), color: look.ink, height: 92).padding(.top, 10)
                Rule().padding(.vertical, 14)
                HStack(alignment: .firstTextBaseline) {
                    Text("Resting heart rate").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Spacer()
                    Text("54 bpm").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                }
                Text("Your normal 54–59 bpm · 30 days").font(TypeScale.caption).foregroundStyle(look.mute).padding(.top, 2)
                BaselineChart(points: Array(Sample.rhr.suffix(14)), color: look.ink, height: 92).padding(.top, 10)
            }
            .appear(0.08)

            // Nutrition with inline targets
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Nutrition", detail: "3 of 4 meals", action: "Log food")
                Panel {
                    CaloriesHero()
                    VStack(spacing: 16) {
                        MacroRow(name: "Protein", value: 128, target: 180, color: Domain.protein(look))
                        MacroRow(name: "Carbs", value: 152, target: 240, color: Domain.carbs(look))
                        MacroRow(name: "Fat", value: 51, target: 75, color: Domain.fat(look))
                    }
                    .padding(.top, 22)
                }
            }
            .id("nutrition")

            // Plan checklist
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Plan", detail: "3 of 6 done", action: "Edit")
                Panel(padding: 16) {
                    CheckLine(done: true, title: "Creatine 5 g", detail: "Taken 8:02 AM")
                    Rule(inset: 34)
                    CheckLine(done: true, title: "Vitamin D3 2,000 IU", detail: "Taken 8:02 AM")
                    Rule(inset: 34)
                    CheckLine(done: true, title: "Lift", detail: "Upper A in progress")
                    Rule(inset: 34)
                    CheckLine(done: false, title: "Protein floor", detail: "52 g to go", trailing: "128 / 180 g")
                    Rule(inset: 34)
                    CheckLine(done: false, title: "Walk after lunch", detail: "10 minutes")
                    Rule(inset: 34)
                    CheckLine(done: false, title: "Magnesium glycinate", detail: "With dinner")
                }
            }
            .id("plan")

            // Tonight
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Tonight", action: "Adjust")
                Panel(padding: 16) {
                    Line(symbol: "moon", symbolColor: Domain.sleep(look), title: "Wind down", detail: "Dim lights, phone on the charger") { Value(text: "10:15 PM") }
                    Rule(inset: 34)
                    Line(symbol: "bed.double", symbolColor: Domain.sleep(look), title: "In bed", detail: "8h 00m sleep opportunity") { Value(text: "10:45 PM") }
                    Rule(inset: 34)
                    Line(symbol: "alarm", symbolColor: look.mute, title: "Wake", detail: "Same as yesterday") { Value(text: "6:45 AM") }
                }
            }
            .id("tonight")

            // Body
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Body")
                Panel(padding: 16) {
                    Line(symbol: "scalemass", title: "Weight", detail: "7-day average 179.1 · ▼ 0.6 this week", chevron: true) { Value(text: "178.4", unit: "lb") }
                }
            }
        }
    }
}

struct OfflineStrip: View {
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
            VStack(alignment: .leading, spacing: 1) {
                Text("Offline").font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                Text("2 saves wait on this iPhone and send when you're back").font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Spacer()
            Badge(kind: .queued, text: "2 queued")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .relaySurface(radius: 14)
    }
}

// MARK: Recovery detail

struct RecoveryDetailView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "Recovery", subtitle: "Tuesday, October 6 · WHOOP").appear()
            HStack(spacing: 12) { RecoveryCard(); StrainCard() }
            Panel {
                Text("Heart rate variability").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("41").font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text("ms").font(TypeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    Delta(text: "▲ 2 ms vs 30-day average", good: true)
                }
                BaselineChart(points: Sample.hrv, color: look.ink, height: 150).padding(.top, 8)
                Text("Shaded: your normal range over 30 days").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
            }
            Panel {
                Text("Resting heart rate").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("54").font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text("bpm").font(TypeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    Delta(text: "▼ 2 bpm vs 30-day average", good: true)
                }
                BaselineChart(points: Sample.rhr, color: look.ink, height: 150).padding(.top, 8)
            }
        }
    }
}
