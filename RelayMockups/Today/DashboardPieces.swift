import SwiftUI

// T2 dashboard pieces, all live from the store. Used by Today (A), Do (B) and Understand's sections.

func points(_ days: [BodyDay], _ metric: (BodyDay) -> Double) -> [Sample.Point] {
    days.map { Sample.Point(date: $0.date, value: metric($0)) }
}

struct LiveSleepStages: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var day: BodyDay
    @Environment(\.look) var look
    var body: some View {
        let parts: [(String, Double)] = [("Awake", day.awake), ("REM", day.rem), ("Light", day.light), ("Deep", day.deep)]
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
                            Text(parts[i].0).font(typeScale.caption).foregroundStyle(look.mute)
                        }
                        Text(Fmt.hm(parts[i].1).replacingOccurrences(of: "0h ", with: "")).font(.system(size: 14 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

struct SleepPanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        if let d = store.body.today {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Sleep", detail: "last night")
                Panel {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Fmt.hm(d.sleepHours)).font(typeScale.serifBig).foregroundStyle(look.ink)
                        Text("asleep").font(typeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("Line 7.5 h").font(typeScale.label).foregroundStyle(look.mute)
                            Text("\(Clock.time(d.bedtime)) – \(Clock.time(d.wake))").font(typeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                        }
                    }
                    Ticks(value: d.sleepHours, target: PlanTargets.sleepHours, color: Domain.sleep(look), count: 48, height: 10).padding(.top, 10)
                    LiveSleepStages(day: d).padding(.top, 18)
                }
            }
        }
    }
}

struct LiveRecoveryCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var day: BodyDay
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let c = Domain.recovery(day.recovery, look)
        let h = store.normal { $0.hrv }, r = store.normal { $0.rhr }
        Panel(padding: 16, radius: 18) {
            Text("Recovery").font(typeScale.label).foregroundStyle(look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Fmt.n(day.recovery)).font(typeScale.serifBig).foregroundStyle(look.ink)
                Text("%").font(typeScale.secondary).foregroundStyle(look.mute)
            }
            .padding(.top, 4)
            Ticks(value: day.recovery, target: 100, color: c, count: 22, height: 12).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                metric("HRV", "\(Fmt.n(day.hrv)) ms", day.hrv - h.mean, higherGood: true)
                metric("RHR", "\(Fmt.n(day.rhr)) bpm", day.rhr - r.mean, higherGood: false)
            }
            .padding(.top, 12)
        }
    }
    func metric(_ k: String, _ v: String, _ d: Double, higherGood: Bool) -> some View {
        HStack(spacing: 6) {
            Text(k).font(typeScale.caption).foregroundStyle(look.mute).frame(width: 30, alignment: .leading)
            Text(v).font(.system(size: 13 * fontScale).monospacedDigit()).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Delta(text: Fmt.delta(d, digits: 0), good: abs(d) < 0.5 ? nil : ((d > 0) == higherGood))
        }
    }
}

struct LiveStrainCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var day: BodyDay
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let days = store.body.days
        let yesterday = days.count > 1 ? days[days.count - 2].strain : nil
        let avg = store.normal { $0.strain }.mean
        Panel(padding: 16, radius: 18) {
            Text("Strain").font(typeScale.label).foregroundStyle(look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Fmt.one(day.strain)).font(typeScale.serifBig).foregroundStyle(look.ink)
                Text("so far").font(typeScale.secondary).foregroundStyle(look.mute)
            }
            .padding(.top, 4)
            Ticks(value: day.strain, target: 21, color: Domain.strain(look), count: 22, height: 12).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                row("Yesterday", yesterday.map(Fmt.one) ?? "–")
                row("30-day avg", Fmt.one(avg))
            }
            .padding(.top, 12)
        }
    }
    func row(_ k: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(typeScale.caption).foregroundStyle(look.mute)
            Spacer()
            Text(v).font(.system(size: 13 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
        }
    }
}

/// HRV and RHR against "your normal" (30-day mean ± 1 sd), last 14 days.
struct HeartPanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var days = 30
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        if let d = store.body.today {
            let h = store.normal { $0.hrv }, r = store.normal { $0.rhr }
            let span = store.body.last(days)
            Panel {
                header("Heart rate variability", "\(Fmt.n(d.hrv)) ms", "Your normal \(Fmt.n(h.lo))–\(Fmt.n(h.hi)) ms · 30 days")
                BaselineChart(points: points(span) { $0.hrv }, color: look.ink, height: 92).padding(.top, 10)
                Rule().padding(.vertical, 14)
                header("Resting heart rate", "\(Fmt.n(d.rhr)) bpm", "Your normal \(Fmt.n(r.lo))–\(Fmt.n(r.hi)) bpm · 30 days")
                BaselineChart(points: points(span) { $0.rhr }, color: look.ink, height: 92).padding(.top, 10)
            }
        }
    }
    func header(_ t: String, _ v: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(t).font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text(v).font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
            }
            Text(sub).font(typeScale.caption).foregroundStyle(look.mute)
        }
    }
}

struct NutritionPanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let day = store.todayKey
        let t = store.totalsSoFar(day)
        let g = store.todayTargets
        let meals = Set(store.foodSoFar(day).map(\.meal)).count
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "Nutrition", detail: "\(meals) of 4 meals")
                Button { store.ui.openCapture() } label: {
                    Text("Log food").font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
                }
                .buttonStyle(.plain).padding(.trailing, 4)
            }
            Panel {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.n(t.kcal)).font(typeScale.serifBig).foregroundStyle(look.ink)
                    Text("of \(Fmt.n(g.kcal)) kcal").font(typeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    Text(t.kcal <= g.kcal ? "\(Fmt.n(g.kcal - t.kcal)) left" : "\(Fmt.n(t.kcal - g.kcal)) over")
                        .font(.system(size: 14 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(t.kcal <= g.kcal ? Domain.calories(look) : look.amber)
                }
                Ticks(value: t.kcal, target: g.kcal, color: Domain.calories(look), count: 48, height: 22, arch: true).padding(.top, 10)
                VStack(spacing: 16) {
                    MacroRow(name: "Protein · floor \(Fmt.n(g.proteinFloor))", value: t.protein, target: g.protein, color: Domain.protein(look))
                    MacroRow(name: "Carbs", value: t.carbs, target: g.carbs, color: Domain.carbs(look))
                    MacroRow(name: "Fat", value: t.fat, target: g.fat, color: Domain.fat(look))
                }
                .padding(.top, 22)
            }
        }
    }
}

/// The commandments as today's checklist (CareModel ticks), with a live hint where the data holds one.
struct PlanChecklist: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let day = store.todayKey
        let items = store.care.commandments
        let done = items.indices.filter { store.care.isDone($0, on: day) }.count
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Plan", detail: "\(done) of \(items.count) done")
            Panel(padding: 16) {
                ForEach(items.indices, id: \.self) { i in
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { store.chat.perform(.tickPlan(index: i, on: !store.care.isDone(i, on: day))) }
                    } label: {
                        CheckLine(done: store.care.isDone(i, on: day), title: items[i], detail: hint(i, items[i]))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: store.care.isDone(i, on: day))
                    if i < items.count - 1 { Rule(inset: 34) }
                }
            }
        }
    }

    func hint(_ i: Int, _ text: String) -> String? {
        let t = text.lowercased()
        if t.contains("protein") { return "\(Fmt.n(store.totalsSoFar(store.todayKey).protein)) / \(Fmt.n(store.todayTargets.proteinFloor)) g so far" }
        if t.contains("sleep") { return store.body.today.map { "Last night \(Fmt.hm($0.sleepHours))" } }
        if t.contains("steps") || t.contains("walk") { return store.body.today.map { "\(Fmt.n($0.steps)) so far" } }
        if t.contains("lift") {
            if let m = store.movedWorkoutToday { return "\(store.sessionsThisWeek) in the last 7 days · \(m) moved to tomorrow" }
            return "\(store.sessionsThisWeek) in the last 7 days"
        }
        if t.contains("weigh") { return store.weighedToday ? store.todayWeight.map { "Weighed \(store.weightUnit.show($0))" } : "Not yet today" }
        return nil
    }
}

struct TonightPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let shift = store.lightsOutShift
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Tonight")
            Panel(padding: 16) {
                Line(symbol: "moon", symbolColor: Domain.sleep(look), title: "Wind down", detail: "Phone on the charger") { Value(text: Clock.time(store.windDown)) }
                Rule(inset: 34)
                Line(symbol: "bed.double", symbolColor: Domain.sleep(look), title: "Lights out",
                     detail: shift > 0 ? "Moved \(shift) min earlier" : "\(store.plannedTimeInBed) in bed before your usual wake") { Value(text: Clock.time(store.plannedLightsOut)) }
                Rule(inset: 34)
                Line(symbol: "alarm", symbolColor: look.mute, title: "Wake", detail: "Your 7-day average") { Value(text: Clock.time(store.usualWake)) }
            }
        }
    }
}

/// Monday: a card that opens the week story.
struct WeekStoryCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let s = store.weekStory
        NavigationLink {
            WeekStoryPage()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                OrbView(state: .idle, size: 26).padding(.top, 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your week, \(s.range)").font(typeScale.label).foregroundStyle(look.mute)
                    Text(s.verdict).font(.system(size: 19 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    Text("Read the week story").font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint).padding(.top, 4)
            }
            .padding(16)
            .relaySurface(radius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
