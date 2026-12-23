import SwiftUI

// The key charts under Ask: weight trend + 7-day average, the commandments as 30-day routine bars, HRV against
// your normal, and sleep. All computed from the store.

extension AppStore {
    struct Habit { var name: String; var summary: String; var marks: [DayMark] }

    /// The measurable commandments over the 30 days ending yesterday.
    var habits: [Habit] {
        let days = (1...30).reversed().map { clock.day(-$0) }
        let keys = days.map(Clock.key)
        let floor = food.targets.proteinFloor
        let protein: [DayMark] = keys.map { k in
            if food.entries(on: k).isEmpty { return .none }
            let p = food.totals(on: k).protein
            return p >= floor ? .hit : (p >= floor * 0.85 ? .partial : .miss)
        }
        let logged = protein.filter { $0 != .none }.count
        let sleep: [DayMark] = keys.map { k in
            guard let d = body.day(k) else { return .none }
            return d.sleepHours >= PlanTargets.sleepHours ? .hit : (d.sleepHours >= 7 ? .partial : .miss)
        }
        let steps: [DayMark] = keys.map { k in
            guard let d = body.day(k) else { return .none }
            return Double(d.steps) >= PlanTargets.steps ? .hit : (Double(d.steps) >= 6000 ? .partial : .miss)
        }
        let lift: [DayMark] = keys.map { k in workoutsSoFar(k).isEmpty ? .miss : .hit }
        let weigh: [DayMark] = keys.map { body.weight(on: $0) == nil ? .miss : .hit }
        func count(_ m: [DayMark]) -> Int { m.filter { $0 == .hit }.count }
        return [
            Habit(name: "Protein floor \(Fmt.n(floor)) g", summary: "\(count(protein)) of \(logged) logged", marks: protein),
            Habit(name: "Sleep 7.5 h or more", summary: "\(count(sleep)) of 30", marks: sleep),
            Habit(name: "8–10k steps", summary: "\(count(steps)) of 30", marks: steps),
            Habit(name: "Lift 4× a week", summary: "\(count(lift)) sessions", marks: lift),
            Habit(name: "Weigh daily", summary: "\(count(weigh)) of 30", marks: weigh),
        ]
    }
}

struct WeightTrendPanel: View {
    var showsRangeChange = false

    var body: some View {
        Panel { WeightTrendBody(days: BodyModel.history, height: 140, showsRangeChange: showsRangeChange) }
    }
}

struct WeightTrendBody: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var days: Int
    var height: CGFloat
    var showsRangeChange = false

    var body: some View {
        let data = ChartSeries(store: store, spec: ChartSpec(metric: .weight, days: days))
        let raw = data.current.compactMap { point in point.value.map { Sample.Point(date: point.date, value: $0) } }
        let avg = store.body.weightAverage.filter { point in
            guard let first = raw.first, let last = raw.last else { return false }
            return (first.date...last.date).contains(point.date)
        }.map { Sample.Point(date: $0.date, value: $0.value) }

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Weight").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                if showsRangeChange {
                    if let latest = raw.last, let first = raw.first {
                        Text(WeightTrendText.rangeChange(latest: latest.value, first: first.value, since: first.date, unit: store.weightUnit))
                            .font(TypeScale.secondary.monospacedDigit()).foregroundStyle(look.mute)
                    }
                } else if let progress = store.startingWeightProgress {
                    Text("\(store.weightUnit.delta(progress.change)) \(store.weightUnit.symbol) since \(Fmt.short(progress.start.time))")
                        .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                } else if let a = avg.last, let f = avg.first {
                    Text("\(store.weightUnit.show(a.value)) · \(store.weightUnit.delta(a.value - f.value)) in \(days) days")
                        .font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute)
                }
            }
            if raw.isEmpty {
                Text("No weight data in this range.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            } else {
                Text(showsRangeChange ? "Dots are weigh-ins, the line is the average of your last 7"
                     : "Dots are weigh-ins, the line is the 7-day average")
                    .font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
                TrendWeightChart(raw: raw, avg: avg, height: height,
                                 rangeEnd: store.clock.day(1)).padding(.top, 10)
                if let since = data.since {
                    Text("Since \(Fmt.short(since))").font(TypeScale.caption).foregroundStyle(look.faint)
                }
            }
        }
    }
}

struct HabitsPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Panel {
            Text("Your commandments · 30 days").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
            Text("Full bar: kept. Faint: close. Empty: missed or not logged.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            VStack(spacing: 14) {
                ForEach(store.habits, id: \.name) { h in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(h.name).font(TypeScale.secondary).foregroundStyle(look.ink)
                            Spacer()
                            Text(h.summary).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        }
                        RoutineBars(marks: h.marks, height: 14)
                    }
                }
            }
            .padding(.top, 14)
        }
    }
}

struct SleepTrendPanel: View {
    var nights = 30
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let n = store.body.last(nights)
        let avg = n.map(\.sleepHours).reduce(0, +) / Double(max(1, n.count))
        Panel {
            HStack(alignment: .firstTextBaseline) {
                Text("Sleep").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text("\(Fmt.hm(avg)) average · \(n.count) nights").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute)
            }
            DayBars(points: points(n) { $0.sleepHours }, color: Domain.sleep(look), target: PlanTargets.sleepHours).padding(.top, 10)
        }
    }
}

struct HRVTrendPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let h = store.normal { $0.hrv }
        Panel {
            HStack(alignment: .firstTextBaseline) {
                Text("Heart rate variability").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                if let d = store.body.today { Text("\(Fmt.n(d.hrv)) ms").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute) }
            }
            Text("Shaded: your normal, \(Fmt.n(h.lo))–\(Fmt.n(h.hi)) ms").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            BaselineChart(points: points(store.body.last(30)) { $0.hrv }, color: look.ink, height: 120).padding(.top, 10)
        }
    }
}
