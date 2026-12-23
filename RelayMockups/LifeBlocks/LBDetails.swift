import SwiftUI

// Small detail pages the Life blocks open (Life Next and Life Canvas): a plan item (what ticks it, today, the last
// 7 days) and a routine (its exercises with last time's numbers, Start). Each is presented as a sheet by the block
// itself, so it works in any shell.

/// A sheet with its own navigation stack and a close button.
struct LBSheet<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) var look
    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.tint(look.ink) }
                }
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: Plan item

/// One plan item on one day, as the detail's history lists it.
struct LBPlanDay {
    var key: DayKey
    /// nil when there's no data to decide (no sleep record, no steps).
    var met: Bool?
    var value: String
}

extension AppStore {
    /// Plan item `i` on `key`: met or not, and the figure that decided it. Today uses the live readers.
    func lbPlanDay(_ i: Int, key: DayKey) -> LBPlanDay {
        if key == todayKey {
            let s = lbPlanStatus(i)
            return LBPlanDay(key: key, met: s.met, value: s.tag ?? (s.met ? "Ticked" : "Not yet"))
        }
        if care.planItemIDs.indices.contains(i) ? care.planItemIDs[i].flatMap({ care.goal($0) }) == nil : true,
           let sup = care.planSupplement(care.commandments[i]) {
            if let dose = care.taken(sup.id, on: key) { return LBPlanDay(key: key, met: true, value: "Taken \(Clock.time(dose.time))") }
            return LBPlanDay(key: key, met: false, value: "Not taken")
        }
        let backing = chat.backing(for: care.commandments[i])
        switch backing {
        case .manual:
            let done = care.isDone(i, on: key)
            return LBPlanDay(key: key, met: done, value: done ? "Ticked" : "Not ticked")
        case .protein:
            let goal = todayTargets.proteinFloor > 0 ? todayTargets.proteinFloor : todayTargets.protein
            guard !food.entries(on: key).isEmpty else { return LBPlanDay(key: key, met: nil, value: "Nothing logged") }
            let p = food.totals(on: key).protein
            return LBPlanDay(key: key, met: goal > 0 ? p >= goal : nil, value: "\(Fmt.n(p)) g")
        case .sleep:
            guard let d = body.day(key) else { return LBPlanDay(key: key, met: nil, value: "No data") }
            return LBPlanDay(key: key, met: d.sleepHours >= PlanTargets.sleepHours, value: Fmt.hm(d.sleepHours))
        case .steps:
            let steps = usesLiveData ? healthSteps.days[key] : body.day(key)?.steps
            guard let steps else { return LBPlanDay(key: key, met: nil, value: "No data") }
            return LBPlanDay(key: key, met: Double(steps) >= PlanTargets.steps, value: "\(Fmt.n(steps)) steps")
        case .training:
            if let w = training.workouts(on: key).last { return LBPlanDay(key: key, met: true, value: w.name) }
            return LBPlanDay(key: key, met: false, value: "No workout")
        case .weigh_in:
            if let w = body.weight(on: key) { return LBPlanDay(key: key, met: true, value: weightUnit.show(w)) }
            return LBPlanDay(key: key, met: false, value: "No weigh-in")
        }
    }
}

/// What ticks a plan item, where it stands today and the last 7 days.
struct LBPlanItemDetail: View {
    var index: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if store.care.commandments.indices.contains(index) {
            let s = store.lbPlanStatus(index)
            let text = store.care.commandments[index]
            let days = (0..<7).map { store.lbPlanDay(index, key: store.clock.key(-$0)) }
            let met = days.filter { $0.met == true }.count
            Page(spacing: 22) {
                DetailHeader(title: s.title, subtitle: s.supplementID != nil ? "Supplement" : s.backing.title).appear()
                if text.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) != s.title {
                    Text(text).font(TypeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -10)
                }
                Panel(padding: 16) {
                    HStack(spacing: 14) {
                        LBTickRing(done: s.met, progress: s.progress, dataBacked: s.backing != .manual, size: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Today").font(TypeScale.label).foregroundStyle(look.mute)
                            Text(s.met ? "Done" + (s.tag.map { " · \($0)" } ?? "") : (s.tag ?? "Not yet"))
                                .font(.system(size: 17).monospacedDigit()).foregroundStyle(look.ink)
                        }
                        Spacer(minLength: 0)
                    }
                    Text(s.supplementID != nil ? "Ticks when you log this supplement anywhere: here, the Supplements page, Today or Eden."
                         : Self.explanation(s.backing, store: store)).font(TypeScale.caption).foregroundStyle(look.faint)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                    if s.backing == .manual {
                        Button(s.supplementID != nil ? (s.met ? "Didn't take it" : "Took it now") : (s.met ? "Untick for today" : "Tick for today")) {
                            withAnimation(.snappy) { store.tickPlanItem(index, s) }
                        }
                        .buttonStyle(RelayButton(kind: s.met ? .secondary : .accent, full: true))
                        .padding(.top, 14)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: "Last 7 days", detail: "\(met) of 7")
                    VStack(spacing: 0) {
                        ForEach(Array(days.enumerated()), id: \.element.key) { i, d in
                            HStack(spacing: 12) {
                                LBTickRing(done: d.met == true, progress: nil, dataBacked: d.met != nil, size: 18)
                                Text(dayLabel(d.key)).font(TypeScale.secondary).foregroundStyle(look.ink)
                                Spacer()
                                Text(d.value).font(.system(size: 14).monospacedDigit())
                                    .foregroundStyle(d.met == nil ? look.faint : look.mute).lineLimit(1)
                            }
                            .padding(.vertical, 10)
                            if i < days.count - 1 { Rule(inset: 30) }
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        } else {
            Page { DetailHeader(title: "Plan item removed", subtitle: nil) }
        }
    }

    func dayLabel(_ key: DayKey) -> String {
        guard let d = Clock.date(key) else { return key }
        let r = store.clock.relativeDay(d)
        return r == "Today" || r == "Yesterday" ? r : Clock.format(d, "EEE, MMM d")
    }

    static func explanation(_ b: PlanBacking, store: AppStore) -> String {
        switch b {
        case .manual: return "Nothing in your data proves this one, so it ticks when you tap it."
        case .protein:
            let t = store.todayTargets
            let goal = t.proteinFloor > 0 ? t.proteinFloor : t.protein
            return goal > 0 ? "Ticks itself when the food diary reaches \(Fmt.n(goal)) g of protein." : "Ticks itself from the food diary."
        case .sleep: return "Ticks itself when last night's sleep reaches \(Fmt.hm(PlanTargets.sleepHours))."
        case .steps: return "Ticks itself at \(Fmt.n(PlanTargets.steps)) steps\(store.usesLiveData ? " from Apple Health" : "")."
        case .training: return "Ticks itself when a workout is finished that day."
        case .weigh_in: return "Ticks itself when a weigh-in lands."
        }
    }
}

// MARK: Routine

/// A routine: its exercises with the planned sets and last time's numbers, and Start.
struct LBRoutineDetail: View {
    var routine: Routine
    var subtitle: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let r = store.training.routines.first { $0.id == routine.id } ?? routine
        Page(spacing: 22) {
            DetailHeader(title: r.name, subtitle: subtitle ?? "\(r.exercises.count) exercise\(r.exercises.count == 1 ? "" : "s") · \(r.totalSets) sets · about \(r.minutes) min").appear()
            if store.training.active == nil {
                Button {
                    dismiss()
                    startRoutine(r, store: store)
                } label: { Label("Start \(r.name) now", systemImage: "play.fill") }
                .buttonStyle(RelayButton(kind: .accent, full: true))
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Exercises")
                VStack(spacing: 0) {
                    ForEach(Array(r.exercises.enumerated()), id: \.offset) { i, e in
                        NavigationLink { ExerciseDetailPage(name: e.name) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(e.name).font(TypeScale.body).foregroundStyle(look.ink)
                                    Spacer(minLength: 8)
                                    Text("\(e.sets) × \(e.reps)\(e.weight.map { " · \(store.weightUnit.show($0))" } ?? "")")
                                        .font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute).fixedSize()
                                }
                                if let last = lastTime(e.name) {
                                    Text(last).font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(2)
                                }
                            }
                            .padding(.vertical, 11)
                        }.buttonStyle(.plain)
                        if i < r.exercises.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    func lastTime(_ name: String) -> String? {
        guard let (w, ex) = store.training.lastPerformance(of: name) else { return nil }
        let sets = ex.sets.filter { $0.done && !$0.warmup }
        guard !sets.isEmpty else { return nil }
        return "Last time, \(Clock.format(w.start, "MMM d")): " + sets.map { $0.text(unit: store.weightUnit) }.joined(separator: ", ")
    }
}
