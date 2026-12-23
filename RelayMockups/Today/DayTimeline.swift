import SwiftUI

// T3: the timeline of the day, built live from the store.
// sleep → wake → weigh-in → supplements → meals → workout → check-in → tonight; past solid, planned outlined.

struct TimelineEvent: Identifiable {
    enum Tint { case sleep, protein, accent, mute }
    enum Action { case meal(FoodEntry), logMeal(Meal), startWorkout, openWorkout, workout(Workout), supplements([Supplement]) }
    var id: String
    var time: Date
    var symbol: String
    var tint: Tint
    var title: String
    var detail: String
    var value: String? = nil
    var past: Bool
    var sleepBar = false
    var action: Action? = nil
    /// Short word for the folded "Earlier today" summary.
    var fold: String? = nil
    /// Planned but its usual time has passed: shown after the now-marker with "Due" instead of a time.
    var due = false
}

extension AppStore {
    var timeline: [TimelineEvent] {
        var e: [TimelineEvent] = []
        let day = todayKey
        let now = self.now

        // Sleep and wake
        if let d = body.today {
            let gap = d.sleepHours - PlanTargets.sleepHours
            e.append(.init(id: "sleep", time: d.bedtime, symbol: "moon.fill", tint: .sleep, title: "Slept \(Fmt.hm(d.sleepHours))",
                           detail: "Deep \(Fmt.hm(d.deep)) · REM \(Fmt.hm(d.rem))",
                           value: gap >= 0 ? "over 7.5 h" : "\(Fmt.n(-gap * 60))m short", past: true, sleepBar: true, fold: "sleep"))
            e.append(.init(id: "wake", time: d.wake, symbol: "sunrise", tint: .mute, title: "Woke · recovery \(Fmt.n(d.recovery))%",
                           detail: "HRV \(Fmt.n(d.hrv)) ms · RHR \(Fmt.n(d.rhr)) bpm", past: d.wake <= now, fold: nil))
        }
        // Weigh-in
        if let t = todayWeighInTime, let w = todayWeight, t <= now {
            var detail = "7-day average \(weightAverage().map { weightUnit.number($0) } ?? "–")"
            if let a = weightAverage(), let b = weightAverage(endingOffset: -7) { detail += " · \(weightUnit.delta(a - b)) this week" }
            e.append(.init(id: "weigh", time: t, symbol: "scalemass", tint: .mute, title: "Weighed \(weightUnit.show(w))", detail: detail, past: true, fold: "weigh-in"))
        } else if clock.isMorning, let wake = body.today?.wake {
            e.append(.init(id: "weigh", time: max(now.addingTimeInterval(60), wake.addingTimeInterval(22 * 60)), symbol: "scalemass", tint: .mute,
                           title: "Weigh in", detail: "Judge the 7-day average", past: false))
        }
        // Supplements taken, grouped by minute
        let doses = dosesSoFar(day)
        let groups = Dictionary(grouping: doses) { Clock.time($0.time) }
        for (_, ds) in groups {
            let names = ds.compactMap { care.supplement($0.supplementID)?.name }
            e.append(.init(id: "dose-\(ds[0].id)", time: ds.map(\.time).min()!, symbol: "pills", tint: .mute,
                           title: names.count == 1 ? names[0] : "\(names.count) supplements",
                           detail: names.count == 1 ? ds[0].dose : names.joined(separator: ", "), past: true, fold: "supplements"))
        }
        // Supplements to come, grouped by planned time
        let sc = supplementClock
        let toCome = Dictionary(grouping: supplementsToCome) { plannedTime($0, clock: sc) }
        for (t, sups) in toCome {
            let overdue = t < now
            e.append(.init(id: "sup-plan-\(t.timeIntervalSince1970)", time: overdue ? now.addingTimeInterval(30) : t, symbol: "pills", tint: .mute,
                           title: sups.count == 1 ? sups[0].name : sups.map(\.name).joined(separator: ", "),
                           detail: (overdue ? "Usually \(Clock.time(t)) · " : "") + "Tap when you take \(sups.count == 1 ? "it" : "them")", past: false,
                           action: .supplements(sups), due: overdue))
        }
        // Meals logged
        for entry in foodSoFar(day) {
            let m = entry.macros
            e.append(.init(id: "meal-\(entry.id)", time: entry.time, symbol: entry.meal == .snack ? "cup.and.saucer" : "fork.knife", tint: .protein,
                           title: "\(entry.meal.title) · \(entry.displayTitle)", detail: "\(Fmt.n(m.kcal)) kcal" + (entry.heard != nil ? " · captured" : ""),
                           value: "\(Fmt.n(m.protein)) g P", past: true, action: .meal(entry), fold: entry.meal.title.lowercased()))
        }
        // Meals to come (usual time and protein from the last two weeks)
        for meal in mealsToCome {
            guard let u = usual(meal) else { continue }
            let t = today(minutes: u.minutes)
            let late = t < now.addingTimeInterval(-45 * 60)
            if late && meal == .snack { continue }
            e.append(.init(id: "plan-\(meal.rawValue)", time: late ? now.addingTimeInterval(20) : t, symbol: meal == .snack ? "cup.and.saucer" : "fork.knife",
                           tint: .protein, title: meal.title, detail: late ? "Not logged · usually \(Clock.time(t))" : "Your usual time · tap to log",
                           value: "~\(Fmt.n(u.protein)) g P", past: false, action: .logMeal(meal), due: late))
        }
        // Workouts
        for w in workoutsSoFar(day, includeLoose: true) {
            if w.name == TrainingModel.looseName {
                let sets = w.exercises.flatMap { ex in ex.sets.map { "\(ex.name) \($0.text(unit: weightUnit))" } }
                e.append(.init(id: "w-\(w.id)", time: w.start, symbol: "dumbbell.fill", tint: .accent, title: "Single sets",
                               detail: sets.suffix(2).joined(separator: ", "), value: "\(sets.count) set\(sets.count == 1 ? "" : "s")", past: true, action: .workout(w), fold: "sets"))
            } else {
                e.append(.init(id: "w-\(w.id)", time: w.start, symbol: "dumbbell.fill", tint: .accent, title: "\(w.name) · \(w.minutes) min",
                               detail: "\(w.doneSets) sets" + (w.headline.map { " · \($0)" } ?? ""),
                               value: "\(sessionsThisWeek) of 4", past: true, action: .workout(w), fold: "lift"))
            }
        }
        if let w = training.active {
            let last = w.exercises.flatMap { ex in ex.sets.filter(\.done).map { (ex.name, $0) } }.max { ($0.1.loggedAt ?? .distantPast) < ($1.1.loggedAt ?? .distantPast) }
            e.append(.init(id: "active", time: min(w.start, now), symbol: "dumbbell.fill", tint: .accent, title: "\(w.name) · in progress",
                           detail: "\(w.doneSets) of \(w.totalSets) sets" + (last.map { " · last \($0.0) \($0.1.text(unit: weightUnit))" } ?? ""),
                           value: "Open", past: true, action: .openWorkout))
        } else if trainingDue, let r = training.nextRoutine {
            let usualStart = usualTrainingStart ?? clock.at(hour: 17, minute: 30)
            let late = usualStart < now
            e.append(.init(id: "plan-lift", time: late ? now.addingTimeInterval(40) : usualStart, symbol: "dumbbell", tint: .mute,
                           title: r.name + (movedFromYesterday == r.name ? " · moved from yesterday" : ""),
                           detail: (late ? "Usually \(Clock.time(usualStart)) · " : "") + "\(r.exercises.count) exercise\(r.exercises.count == 1 ? "" : "s") · tap to start",
                           value: "~\(usualMinutes(of: r.name) ?? r.minutes) min", past: false, action: .startWorkout, due: late))
        } else if let moved = movedWorkoutToday {
            e.append(.init(id: "moved", time: usualTrainingStart ?? clock.at(hour: 17, minute: 30), symbol: "arrow.turn.down.right", tint: .mute,
                           title: "\(moved) moved to tomorrow", detail: "Approved from the brief", past: false))
        }
        // Check-in saved
        if let c = care.checkIn(on: day), c.time <= now {
            e.append(.init(id: "checkin", time: c.time, symbol: "text.bubble", tint: .mute, title: "Wind-down",
                           detail: c.scores.map { "\($0.kind.title) \($0.value)/5" }.joined(separator: " · "), past: true))
        }
        // Tonight
        e.append(.init(id: "wind", time: windDown, symbol: "iphone.slash", tint: .sleep, title: "Wind down", detail: "Phone on the charger", past: windDown <= now))
        e.append(.init(id: "lights", time: plannedLightsOut, symbol: "bed.double", tint: .sleep, title: "Lights out",
                       detail: lightsOutShift > 0 ? "Moved \(lightsOutShift) min earlier" : "7.5 h chance before \(Clock.time(usualWake))", past: false))
        return e.sorted { $0.time < $1.time }
    }
}

struct DayTimeline: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var expanded = false

    var body: some View {
        let events = store.timeline
        let now = store.now
        let past = events.filter { $0.time <= now }
        // Keep it scannable when long: fold all but the last three past events into one line.
        let folding = past.count > 6 && !expanded
        let folded = folding ? Array(past.prefix(past.count - 3)) : []
        let shown = events.filter { ev in !folded.contains { $0.id == ev.id } }
        let nowIndex = shown.firstIndex { $0.time > now } ?? shown.count

        VStack(spacing: 0) {
            if folding { foldRow(folded) }
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, ev in
                if i == nowIndex { nowMarker(now) }
                row(ev, last: i == shown.count - 1)
            }
            if nowIndex == shown.count { nowMarker(now) }
            if expanded && past.count > 6 {
                Button { withAnimation(reduceMotion ? nil : .snappy) { expanded = false } } label: {
                    Text("Fold earlier events").font(typeScale.label).foregroundStyle(look.accentInk).padding(.top, 6)
                }
                .buttonStyle(.plain)
            }
        }
    }

    func foldRow(_ folded: [TimelineEvent]) -> some View {
        let words = folded.compactMap(\.fold).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return Button { withAnimation(reduceMotion ? nil : .snappy) { expanded = true } } label: {
            HStack(alignment: .top, spacing: 0) {
                Text("Earlier").font(.system(size: 12 * fontScale)).foregroundStyle(look.mute)
                    .frame(width: 66, alignment: .leading).padding(.top, 3)
                VStack(spacing: 0) {
                    Circle().fill(look.mute).frame(width: 9, height: 9).padding(.top, 6)
                    Rectangle().fill(look.rule.opacity(3)).frame(width: 1.5).frame(maxHeight: .infinity)
                }
                .frame(width: 14)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "ellipsis.circle").font(.system(size: 14)).foregroundStyle(look.mute).frame(width: 20).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Earlier today · \(folded.count) entries").font(typeScale.body).foregroundStyle(look.ink)
                        Text(words.joined(separator: ", ").capitalizedFirst).font(typeScale.label).foregroundStyle(look.faint)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint).padding(.top, 4)
                }
                .padding(.leading, 10).padding(.bottom, 18)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func nowMarker(_ now: Date) -> some View {
        HStack(spacing: 0) {
            Text(Clock.time(now)).font(.system(size: 12 * fontScale, weight: .semibold).monospacedDigit()).foregroundStyle(look.onAccent)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 7).frame(height: 22).background(Capsule().fill(look.accent))
                .frame(width: 70, alignment: .leading)
            Circle().fill(look.accent).frame(width: 9, height: 9)
            Rectangle().fill(look.accent).frame(height: 1.5)
        }
        .padding(.vertical, 6)
        .accessibilityLabel("Now, \(Clock.time(now))")
    }

    func color(_ t: TimelineEvent.Tint) -> Color {
        switch t {
        case .sleep: return Domain.sleep(look)
        case .protein: return Domain.protein(look)
        case .accent: return look.accentInk
        case .mute: return look.mute
        }
    }

    @ViewBuilder func row(_ e: TimelineEvent, last: Bool) -> some View {
        let content = rowContent(e, last: last)
        switch e.action {
        case .meal(let entry):
            NavigationLink { MealDetailView(entryID: entry.id) } label: { content }.buttonStyle(.plain)
        case .workout(let w):
            NavigationLink { WorkoutDetailView(workout: w) } label: { content }.buttonStyle(.plain)
        case .logMeal(let meal):
            Button { store.capture.beginTyping(source: .food(meal)) } label: { content }.buttonStyle(.plain)
        case .startWorkout:
            Button { store.startPlannedWorkout() } label: { content }.buttonStyle(.plain)
        case .openWorkout:
            Button { store.ui.showWorkout = true } label: { content }.buttonStyle(.plain)
        case .supplements(let s):
            Button { store.logSupplements(s) } label: { content }.buttonStyle(.plain)
        case nil:
            content
        }
    }

    func rowContent(_ e: TimelineEvent, last: Bool) -> some View {
        let past = e.past
        let c = color(e.tint)
        return HStack(alignment: .top, spacing: 0) {
            Text(e.due ? "Due" : Clock.time(e.time)).font(.system(size: 12 * fontScale, weight: e.due ? .medium : .regular).monospacedDigit())
                .foregroundStyle(e.due ? look.amber : (past ? look.mute : look.faint))
                .lineLimit(1).fixedSize()
                .frame(width: 66, alignment: .leading).padding(.top, 3)
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(past ? c : look.bg).frame(width: 9, height: 9)
                    if !past { Circle().strokeBorder(look.faint, lineWidth: 1.2).frame(width: 9, height: 9) }
                }
                .padding(.top, 6)
                if !last {
                    Rectangle().fill(past ? look.rule.opacity(3) : look.rule)
                        .frame(width: past ? 1.5 : 1)
                        .frame(maxHeight: .infinity)
                        .overlay { if e.sleepBar { RoundedRectangle(cornerRadius: 3).fill(Domain.sleep(look).opacity(0.75)).frame(width: 5) } }
                }
            }
            .frame(width: 14)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: e.symbol).font(.system(size: 14)).foregroundStyle(past ? c : look.faint)
                    .frame(width: 20).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(typeScale.body).foregroundStyle(past ? look.ink : look.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(e.detail).font(typeScale.label).foregroundStyle(look.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if let v = e.value {
                    Text(v).font(.system(size: 13 * fontScale, weight: e.action != nil && !past ? .medium : .regular).monospacedDigit())
                        .foregroundStyle(past ? look.mute : (e.action != nil ? look.accentInk : look.faint)).padding(.top, 2)
                        .lineLimit(1).fixedSize()
                }
            }
            .padding(.leading, 10)
            .padding(.bottom, e.sleepBar ? 34 : 18)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
