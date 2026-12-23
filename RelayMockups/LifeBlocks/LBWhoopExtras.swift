import SwiftUI

// What WHOOP adds beyond recovery, sleep and strain: what a workout did to the heart, last night's body signals,
// and energy out next to energy in. Everything renders from the store; nothing shows when WHOOP sent nothing.

/// Under a logged workout (or on its own for a WHOOP-only activity): strain, calories, heart rate and zones.
struct LBWhoopWorkoutPanel: View {
    var activity: WhoopWorkout
    var showsTitle = true
    @Environment(\.look) var look

    var body: some View {
        Panel(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                if showsTitle {
                    HStack(alignment: .firstTextBaseline) {
                        Text(activity.sourceName).font(TypeScale.label.weight(.medium)).foregroundStyle(look.mute)
                        Spacer()
                        Text("\(Clock.time(activity.start)) – \(Clock.time(activity.end))")
                            .font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                    }
                }
                HStack(alignment: .top, spacing: 0) {
                    if activity.source == nil {
                        Stat(label: "Strain", value: activity.strain.map(Fmt.one) ?? "–").frame(maxWidth: .infinity, alignment: .leading)
                    } else if let m = activity.distanceMeters {
                        Stat(label: "Distance", value: Fmt.one(m / 1000), unit: "km").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Stat(label: "Burned", value: activity.kcal.map(Fmt.int) ?? "–", unit: "kcal").frame(maxWidth: .infinity, alignment: .leading)
                    Stat(label: "Heart rate", value: activity.avgHR.map(String.init) ?? "–", unit: "avg",
                         note: activity.maxHR.map { "max \($0)" }).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let zones = activity.zoneMinutes, zones.reduce(0, +) > 0 { LBZoneBar(minutes: zones) }
            }
        }
    }
}

/// Minutes in heart-rate zones 1–5 as one bar (zone 0, below 50% of max, is left out like WHOOP does).
struct LBZoneBar: View {
    var minutes: [Double]
    @Environment(\.look) var look

    private var zones: [(zone: Int, minutes: Double)] { (1...5).map { ($0, minutes.indices.contains($0) ? minutes[$0] : 0) } }

    var body: some View {
        let total = max(zones.reduce(0) { $0 + $1.minutes }, 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(zones.filter { $0.minutes > 0 }, id: \.zone) { z in
                        Capsule().fill(color(z.zone))
                            .frame(width: max(3, (geo.size.width - 8) * z.minutes / total))
                    }
                }
            }
            .frame(height: 8)
            HStack(spacing: 0) {
                ForEach(zones, id: \.zone) { z in
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Zone \(z.zone)").font(TypeScale.caption).foregroundStyle(look.faint)
                        Text(z.minutes > 0 ? "\(Fmt.int(z.minutes)) min" : "–")
                            .font(TypeScale.caption.monospacedDigit()).foregroundStyle(z.minutes > 0 ? look.ink : look.faint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart-rate zones: " + zones.map { "zone \($0.zone) \(Fmt.int($0.minutes)) minutes" }.joined(separator: ", "))
    }

    /// One colour family (strain), getting stronger with effort; the top two zones turn warm.
    func color(_ zone: Int) -> Color {
        switch zone {
        case 1: return Domain.strain(look).opacity(0.35)
        case 2: return Domain.strain(look).opacity(0.6)
        case 3: return Domain.strain(look)
        case 4: return look.amber
        default: return Domain.calories(look)
        }
    }
}

/// Last night's signals WHOOP measures while you sleep. Skin temperature is shown against your own normal.
struct LBBodySignals: View {
    var day: BodyDay
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let rows = self.rows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "While you slept", detail: store.clock.relativeDay(day.date).lowercased())
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                        HStack(alignment: .firstTextBaseline) {
                            Text(r.title).font(TypeScale.secondary).foregroundStyle(look.ink)
                            if let note = r.note { Text(note).font(TypeScale.caption).foregroundStyle(r.noteColor ?? look.faint) }
                            Spacer()
                            Text(r.value).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                        }
                        .padding(.vertical, 9)
                        if i < rows.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    struct Row { var title: String; var value: String; var note: String? = nil; var noteColor: Color? = nil }

    var rows: [Row] {
        var out: [Row] = []
        if let need = day.sleepNeedHours {
            let short = need - day.sleepHours
            out.append(Row(title: "Sleep needed", value: "\(Fmt.hm(day.sleepHours)) of \(Fmt.hm(need))",
                           note: short >= 0.25 ? "\(Fmt.hm(short)) short" : nil, noteColor: look.amber))
        }
        if let debt = day.sleepDebtHours, debt >= 0.25 { out.append(Row(title: "Sleep debt", value: Fmt.hm(debt))) }
        if let p = day.sleepPerformance { out.append(Row(title: "Sleep performance", value: "\(Fmt.n(p))%")) }
        if let v = day.spo2 {
            out.append(Row(title: "Blood oxygen", value: "\(Fmt.one(v))%", note: v < 92 ? "lower than usual for most people" : nil,
                           noteColor: look.amber))
        }
        if let delta = store.body.skinTempDelta(on: day.day) {
            let note = delta >= 0.5 ? "warmer than your normal" : delta <= -0.5 ? "cooler than your normal" : nil
            out.append(Row(title: "Skin temperature", value: Metric.skinTemp.format(delta) + "C", note: note,
                           noteColor: delta >= 0.5 ? look.amber : look.faint))
        }
        if let r = day.respRate { out.append(Row(title: "Breathing rate", value: "\(Fmt.one(r)) /min")) }
        if let n = day.disturbances { out.append(Row(title: "Disturbances", value: "\(n)")) }
        return out
    }
}

/// Cardio fitness from the Apple Watch (WHOOP doesn't estimate VO2 max).
struct LBCardioFitness: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        if let v = store.healthSteps.vo2Max {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Cardio fitness", detail: "Apple Watch · \(store.clock.relativeDay(v.at).lowercased())")
                HStack(alignment: .firstTextBaseline) {
                    Text("VO2 max").font(TypeScale.secondary).foregroundStyle(look.ink)
                    Spacer()
                    Text("\(Fmt.one(v.value)) ml/kg/min").font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                }
                .padding(.vertical, 9).padding(.horizontal, 4)
            }
        }
    }
}

/// Eaten against burned for one day. WHOOP's burn is an estimate and only final once the day is over.
struct LBEnergyBalance: View {
    var day: DayKey
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if let d = store.body.day(day), let burned = d.burnedKcal, burned > 0 {
            let eaten = store.totalsSoFar(day).kcal
            let open = day == store.todayKey && d.dayComplete != true
            let diff = eaten - burned
            // One snack logged against a whole day's burn isn't a real gap: only compare once 2+ meals are in.
            let meals = store.foodSoFar(day).count
            let comparable = meals >= 2
            Panel(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 0) {
                        Stat(label: "Eaten", value: Fmt.int(eaten), unit: "kcal").frame(maxWidth: .infinity, alignment: .leading)
                        Stat(label: open ? "Burned so far" : "Burned", value: Fmt.int(burned), unit: "kcal")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Stat(label: !comparable ? "Balance" : diff <= 0 ? "Under" : "Over", value: comparable ? Fmt.int(abs(diff)) : "–", unit: comparable ? "kcal" : nil)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text(!comparable ? (meals == 0 ? "Nothing logged yet, so there's no balance to show." : "Only 1 meal logged, so there's no real balance to show yet.")
                         : open ? "WHOOP's estimate keeps rising until the day ends." : "WHOOP's estimate for the whole day.")
                        .font(TypeScale.caption).foregroundStyle(look.faint)
                }
            }
        }
    }
}

/// Activities WHOOP picked up that weren't logged as a workout in Life (walks, runs, sports).
struct LBWhoopOnlyActivities: View {
    var days: Int = 14
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let items = (0..<days).flatMap { store.unmatchedTrackedWorkouts(on: store.clock.key(-$0)).reversed() }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: items.contains { $0.source != nil } ? "Also tracked" : "Also tracked by WHOOP", detail: "last \(days) days")
                VStack(spacing: 0) {
                    ForEach(items) { a in
                        NavigationLink { LBWhoopActivityPage(activity: a) } label: {
                            Line(title: a.sport, detail: "\(store.clock.relativeDay(a.start)) · \(Int(a.end.timeIntervalSince(a.start) / 60)) min"
                                 + (a.source.map { " · \($0)" } ?? ""), chevron: true) {
                                if let strain = a.strain { Value(text: Fmt.one(strain), unit: "strain") }
                                else { Value(text: a.kcal.map(Fmt.int) ?? "–", unit: "kcal") }
                            }
                        }
                        .buttonStyle(.plain)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}

/// One WHOOP-only activity.
struct LBWhoopActivityPage: View {
    var activity: WhoopWorkout
    @Environment(AppStore.self) private var store
    var body: some View {
        Page {
            DetailHeader(title: activity.sport,
                         subtitle: "\(Clock.format(activity.start, "EEEE, MMMM d")) · \(Clock.time(activity.start)) – \(Clock.time(activity.end))").appear()
            LBWhoopWorkoutPanel(activity: activity, showsTitle: false).appear(0.03)
            if activity.source == nil, let m = activity.distanceMeters, m > 0 {
                Line(title: "Distance", detail: nil) { Value(text: Fmt.one(m / 1000), unit: "km") }.padding(.horizontal, 4)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
