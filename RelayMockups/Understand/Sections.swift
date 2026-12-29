import SwiftUI

// Understand's sections (Life B), also reachable from Life A's Today (Body). Read-only views over the store.

// MARK: Body

struct BodyView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let b = store.body
        let composition = store.hasRealRecords ? store.healthSteps.bodyComposition : b.sampleComposition
        let weighIns = store.metricSeries(.weight, days: 30).reversed().compactMap { point in
            BodyWeighInRow(point: point, bodyFatPercent: composition[point.day]?.bodyFatPercent, unit: store.weightUnit)
        }
        Page(spacing: 22) {
            DetailHeader(title: "Body", subtitle: "\(weighIns.count) weigh-ins in the last 30 days").appear()
            HStack(spacing: 14) {
                Stat(label: "7-day average", value: store.weightAverage().map { store.weightUnit.number($0) } ?? "–", unit: store.weightUnit.symbol)
                Stat(label: "This week", value: change(7), unit: store.weightUnit.symbol)
                Stat(label: "4 weeks", value: change(28), unit: store.weightUnit.symbol)
            }
            .padding(.horizontal, 4)
            WeightTrendPanel(showsRangeChange: true)
            if let summary = BodyCompositionSummary(days: composition, recentStart: store.clock.key(-29),
                                                    through: store.todayKey, unit: store.weightUnit) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Body composition", detail: "from your scale via Apple Health")
                    HStack(spacing: 14) {
                        Stat(label: "Body fat", value: summary.bodyFat, unit: "%")
                        Stat(label: "Lean mass", value: summary.leanMass, unit: store.weightUnit.symbol)
                        Stat(label: "BMI", value: summary.bmi)
                    }
                    .padding(.horizontal, 4)
                    if let trend = summary.trend {
                        Text(trend).font(typeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Weigh-ins", detail: "last 30 days")
                VStack(spacing: 0) {
                    ForEach(weighIns) { reading in
                        HStack {
                            Text(reading.date).font(typeScale.secondary).foregroundStyle(look.ink)
                            Spacer()
                            if let bodyFat = reading.bodyFat {
                                Text(bodyFat).font(typeScale.label).foregroundStyle(look.mute)
                            }
                            Text(reading.weight).font(typeScale.body.monospacedDigit()).foregroundStyle(look.ink)
                        }
                        .padding(.vertical, 9)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Measurements", detail: "Sundays")
                VStack(spacing: 0) {
                    ForEach(b.measurements.suffix(6).reversed()) { m in
                        HStack {
                            Text(Fmt.short(m.date)).font(TypeScale.secondary).foregroundStyle(look.ink)
                            Spacer()
                            Text("Waist \(Fmt.one(m.waist)) in").font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                            Text("Chest \(Fmt.one(m.chest))").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute).frame(width: 82, alignment: .trailing)
                        }
                        .padding(.vertical, 9)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
    }
    func change(_ days: Int) -> String {
        guard let a = store.weightAverage(), let b = store.weightAverage(endingOffset: -days) else { return "–" }
        return store.weightUnit.delta(a - b)
    }
}

// MARK: Sleep & recovery

struct SleepRecoveryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Page(spacing: 22) {
            DetailHeader(title: "Sleep & recovery", subtitle: "Last night and the last 30 days").appear()
            SleepPanel()
            if let d = store.body.today {
                HStack(spacing: 12) { LiveRecoveryCard(day: d); LiveStrainCard(day: d) }
                LBBodySignals(day: d)
            }
            LBCardioFitness()
            SleepTrendPanel(nights: 14)
            HeartPanel(days: 30)
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Nights", detail: "last 7")
                VStack(spacing: 0) {
                    ForEach(store.body.last(7).reversed()) { d in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.clock.relativeDay(d.date)).font(TypeScale.secondary).foregroundStyle(look.ink)
                                Text("\(Clock.time(d.bedtime)) – \(Clock.time(d.wake))").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Fmt.hm(d.sleepHours)).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                                Text("Recovery \(Fmt.n(d.recovery))%").font(TypeScale.caption.monospacedDigit()).foregroundStyle(Domain.recovery(d.recovery, look))
                            }
                        }
                        .padding(.vertical, 9)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
    }
}

// MARK: Food

struct FoodHistoryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Page(spacing: 22) {
            DetailHeader(title: "Food", subtitle: "Diary by day · last 14 days").appear()
            VStack(spacing: 0) {
                ForEach(0..<14, id: \.self) { o in
                    let k = store.clock.key(-o), date = store.clock.day(-o)
                    let g = store.targets(for: k)
                    let t = store.totalsSoFar(k)
                    let n = store.foodSoFar(k).count
                    NavigationLink { FoodDayView(day: k) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.clock.relativeDay(date)).font(TypeScale.body).foregroundStyle(look.ink)
                                Text(n == 0 ? "Nothing logged" : "\(n) meal\(n == 1 ? "" : "s") · \(Fmt.n(t.kcal)) / \(Fmt.n(g.kcal)) kcal")
                                    .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                            }
                            Spacer()
                            if n > 0 {
                                Text("\(Fmt.n(t.protein)) g P").font(.system(size: 15).monospacedDigit())
                                    .foregroundStyle(t.protein >= g.proteinFloor ? Domain.protein(look) : look.mute)
                            }
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
                        }
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Rule()
                }
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Past check-ins", detail: "Mondays")
                if store.food.weeklyCheckIns.isEmpty {
                    Text("None yet. The Monday food check-in lands here once it's done.").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
                } else {
                    VStack(spacing: 0) {
                        ForEach(store.food.weeklyCheckIns.sorted { $0.key > $1.key }, id: \.key) { k, v in
                            let record = store.food.checkInRecords.last { $0.day == k }
                            let detail = record.map {
                                $0.accepted ? "Targets updated: \(Fmt.n($0.oldKcal)) → \(Fmt.n($0.newKcal)) kcal" : "Targets kept at \(Fmt.n($0.newKcal)) kcal"
                            } ?? (v == "accepted" ? "Targets updated" : "Targets kept")
                            Line(title: Clock.date(fromKey: k).map(Fmt.short) ?? k, detail: detail)
                            Rule()
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
    }
}

struct FoodDayView: View {
    var day: DayKey
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let date = Clock.date(fromKey: day) ?? store.clock.today
        let t = store.totalsSoFar(day)
        let g = store.targets(for: day)
        Page(spacing: 22) {
            DetailHeader(title: store.clock.relativeDay(date), subtitle: Clock.format(date, "EEEE, MMMM d")).appear()
            Panel {
                VStack(spacing: 14) {
                    MacroRow(name: "Calories", value: t.kcal, target: g.kcal, color: Domain.calories(look), unit: "kcal")
                    MacroRow(name: "Protein floor", value: t.protein, target: g.proteinFloor, color: Domain.protein(look))
                }
            }
            LBEnergyBalance(day: day)
            ForEach(Meal.allCases) { meal in
                let es = store.foodSoFar(day).filter { $0.meal == meal }
                if !es.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            SectionHeader(title: meal.title, detail: "\(Fmt.n(es.reduce(0) { $0 + $1.macros.kcal })) kcal")
                            if day < store.todayKey {
                                Menu {
                                    Button("Copy to today") { copy(from: day, meal: meal) }
                                } label: { Image(systemName: "ellipsis") }
                                .accessibilityLabel("\(meal.title) options")
                                .foregroundStyle(look.accentInk)
                            }
                        }
                        VStack(spacing: 0) {
                            ForEach(es) { e in
                                NavigationLink { MealDetailView(entryID: e.id) } label: {
                                    HStack(spacing: 12) {
                                    FoodIconView(name: e.items.first?.name ?? e.displayTitle, size: 30)
                                    Line(title: e.displayTitle, detail: Clock.time(e.time), chevron: true) {
                                        Value(text: Fmt.n(e.macros.protein), unit: "g P")
                                    }
                                    }
                                }
                                .buttonStyle(.plain)
                                Rule()
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                } else if day == store.todayKey {
                    let yesterday = store.clock.key(-1)
                    if !store.food.entries(on: yesterday, meal: meal).isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionHeader(title: meal.title)
                            Button("Same as yesterday") { copy(from: yesterday, meal: meal) }
                                .font(TypeScale.label).foregroundStyle(look.accentInk)
                        }
                    }
                }
            }
            if day < store.todayKey, !store.food.entries(on: day).isEmpty {
                Button("Copy this day to today") { copy(from: day) }
                    .font(TypeScale.body).foregroundStyle(look.accentInk)
            }
        }
    }
    private func copy(from source: DayKey, meal: Meal? = nil) {
        for action in MealCopy.actions(entries: store.food.entries(on: source), from: source, meal: meal) {
            guard case .log(let payload) = action, let applied = store.chat.perform(action) else { continue }
            store.capture.showToast(Toast(title: "Copied \(payload.meal.rawValue) to today", detail: nil, undo: applied.undo))
        }
    }
}

// MARK: Training

struct TrainingHistoryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let hist = store.training.history.filter { $0.end != nil }.sorted { $0.start > $1.start }
        Page(spacing: 22) {
            DetailHeader(title: "Training", subtitle: "\(store.sessionsThisWeek) sessions in the last 7 days · \(store.training.nextRoutine?.name ?? "") next").appear()
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Records", detail: "best top set")
                VStack(spacing: 0) {
                    ForEach(records(hist), id: \.0) { name, set, date in
                        Line(title: name, detail: Fmt.short(date)) { Value(text: set.text(unit: store.weightUnit)) }
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "History", detail: "\(hist.count) sessions")
                VStack(spacing: 0) {
                    ForEach(hist) { w in
                        NavigationLink { WorkoutDetailView(workout: w) } label: {
                            Line(title: w.name, detail: "\(store.clock.relativeDay(w.start)) · \(w.doneSets) sets · \(w.minutes) min", chevron: true) {
                                if let h = w.exercises.first?.topSet { Text(h.text(unit: store.weightUnit)).font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute) }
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

    /// Heaviest top set of each routine's first lift.
    func records(_ hist: [Workout]) -> [(String, WorkoutSet, Date)] {
        let mains = store.training.routines.compactMap { $0.exercises.first?.name }
        return mains.compactMap { name in
            var best: (WorkoutSet, Date)?
            for w in hist { if let e = w.exercises.first(where: { $0.name == name }), let t = e.topSet {
                if best == nil || (t.weight ?? 0, t.reps) > (best!.0.weight ?? 0, best!.0.reps) { best = (t, w.start) }
            } }
            return best.map { (name, $0.0, $0.1) }
        }
    }
}

// MARK: Care

struct CareHistoryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let c = store.care
        Page(spacing: 22) {
            DetailHeader(title: "Care", subtitle: "Journal, check-ins and supplements").appear()
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Check-ins", detail: "last 7")
                VStack(spacing: 0) {
                    ForEach(c.checkIns.sorted { $0.time > $1.time }.prefix(7)) { ci in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(store.clock.relativeDay(ci.time)).font(TypeScale.secondary).foregroundStyle(look.ink)
                            HStack(spacing: 14) {
                                ForEach(ci.scores, id: \.kind) { s in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(s.kind.title).font(TypeScale.caption).foregroundStyle(look.mute)
                                        Ticks(value: Double(s.value), target: 5, color: look.mute, count: 5, height: 7).frame(width: 52)
                                    }
                                }
                            }
                            if let q = ci.scores.compactMap(\.quote).first { Text("“\(q)”").font(TypeScale.caption).foregroundStyle(look.faint) }
                        }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Supplements", detail: "last 14 days")
                Panel {
                    VStack(spacing: 14) {
                        ForEach(c.supplements) { s in
                            let marks: [DayMark] = (0..<14).reversed().map { o in
                                let k = store.clock.key(-o)
                                if o == 0 && store.dosesSoFar(k).first(where: { $0.supplementID == s.id }) == nil { return .none }
                                return c.taken(s.id, on: k) != nil ? .hit : .miss
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("\(s.name) \(s.dose)").font(TypeScale.secondary).foregroundStyle(look.ink)
                                    Spacer()
                                    Text("\(marks.filter { $0 == .hit }.count) of 14").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                                }
                                RoutineBars(marks: marks, height: 12)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Journal")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(c.journal.sorted { $0.date > $1.date }) { j in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(store.clock.relativeDay(j.date)).font(TypeScale.caption).foregroundStyle(look.faint)
                            Text(j.text).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink).lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 12)
                        Rule()
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}
