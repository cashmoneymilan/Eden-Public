import ActivityKit
import Combine
import Foundation
import Observation
import WidgetKit

/// Connects the app to its widgets, Live Activity and Control Center controls (docs/design/widgets/widgets.html):
/// - writes `EdenSnapshot` to the App Group whenever the data it shows changes, then reloads the widgets;
/// - runs the workout Live Activity while a workout is active;
/// - performs widget and Siri actions in the app's process, through the same actions as a tap in the app.
@MainActor
final class WidgetBridge: EdenActionHost.Performer {
    static let shared = WidgetBridge()
    private weak var store: AppStore?
    private var plusChanges: AnyCancellable?
    private var lastSnapshot: EdenSnapshot?
    private var activity: Activity<WorkoutActivityAttributes>?
    private var pendingWrite: Task<Void, Never>?

    func attach(_ store: AppStore) {
        self.store = store
        if AppIdentity.isPublic {
            plusChanges = store.plus.objectWillChange.sink { [weak self] in self?.scheduleSync() }
        }
        EdenActionHost.performer = self
        activity = Activity<WorkoutActivityAttributes>.activities.first
        observe()
    }

    // MARK: Observation

    /// Re-arms after every change; writes are debounced so a burst of edits reloads widgets once.
    private func observe() {
        guard let store else { return }
        withObservationTracking {
            _ = Self.snapshot(store)
            _ = store.training.active
            _ = store.training.restEndsAt
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.scheduleSync()
                self?.observe()
            }
        }
        scheduleSync()
    }

    private func scheduleSync() {
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.sync()
        }
    }

    func sync() {
        guard let store else { return }
        let snap = Self.snapshot(store)
        // Only the content counts: a new timestamp alone doesn't reload widgets.
        var comparable = snap; comparable.updatedAt = lastSnapshot?.updatedAt ?? snap.updatedAt
        if comparable != lastSnapshot {
            lastSnapshot = snap
            EdenShared.write(snap)
            WidgetCenter.shared.reloadAllTimelines()
        }
        syncActivity(store)
    }

    // MARK: Snapshot

    static func snapshot(_ store: AppStore) -> EdenSnapshot {
        let day = store.todayKey
        let now = store.now
        let totals = store.food.totals(on: day)
        let targets = store.todayTargets
        let body = store.body.today
        let recovery = body.flatMap { $0.recovery > 0 ? $0.recovery : nil }
        let hrvNote: String? = body.flatMap { b in
            guard b.hrv > 0, let range = store.normalRange({ $0.hrv }) else { return nil }
            return range.note(b.hrv)
        }
        let items = OpenItems.compute(store: store, now: now)
        var next: [EdenSnapshot.Item] = items.prefix(4).map {
            EdenSnapshot.Item(id: $0.id, title: Self.short($0.title), time: $0.detail)
        }
        if let routine = store.training.nextRoutine, store.training.workouts(on: day).isEmpty, store.training.active == nil {
            next.insert(.init(id: "routine.\(routine.name)", title: routine.name, time: nil), at: 0)
        }
        let (dueCount, dueLabel) = supplementsDue(store, now: now)
        let usual = usualMeal(store, now: now)
        return EdenSnapshot(
            updatedAt: .now,
            signedIn: store.live.map { $0.signedIn } ?? true,
            appName: AppIdentity.name, coachName: "Eden",
            recovery: recovery, recoverySource: recovery == nil ? nil : "WHOOP",
            sleepHours: body.flatMap { $0.sleepHours > 0 ? $0.sleepHours : nil },
            hrv: body.flatMap { $0.hrv > 0 ? $0.hrv : nil }, hrvNote: hrvNote,
            kcal: totals.kcal, kcalTarget: targets.kcal, protein: totals.protein, proteinTarget: targets.protein,
            carbs: totals.carbs, carbsTarget: targets.carbs, fat: totals.fat, fatTarget: targets.fat,
            daybreakAccessUntil: store.plus.accessUntil,
            briefLine: store.plus.isPlus ? LTBrief(store, day: day).line : nil,
            next: Array(next.prefix(4)),
            usualMealName: usual?.meal.name, usualMealLabel: usual.map { "Usual \($0.slot.title.lowercased())" },
            supplementsDue: dueCount, supplementsLabel: dueLabel,
            lastWeight: store.body.weights.last?.value, weightUnit: store.weightUnit.rawValue,
            supplements: supplementList(store, now: now),
            weekSessions: Streaks.sessionsThisWeek(store), weekTarget: PlanTargets.sessionsPerWeek,
            streakWeeks: Streaks.training(store).weeks, weekDays: weekDays(store),
            nextRoutine: store.training.nextRoutine?.name, workoutActive: store.training.active != nil,
            steps: body.map { Double($0.steps) }, stepsTarget: Double(PlanTargets.steps),
            strain: body.flatMap { $0.strain > 0 ? $0.strain : nil },
            weights: Array(store.body.days.suffix(30).compactMap(\.weight)), weightTrendPerWeek: weightTrend(store),
            nextDoseName: store.care.peptides.first?.product,
            nextDoseWhen: store.care.peptides.first.flatMap { MedicationLevels.countdown(plan: $0, after: now, doses: store.care.peptideDoses) }
                .map { $0.replacingOccurrences(of: "Next dose ", with: "").replacingOccurrences(of: "Next dose · ", with: "") },
            lastSite: store.care.peptideDoses.max(by: { $0.time < $1.time })?.site,
            verdict: store.plus.isPlus ? LTBrief(store, day: day).verdict : nil,
            priorities: store.plus.isPlus ? store.brief.priorities.prefix(3).map(\.title) : nil,
            trainingAt: store.trainingDue && store.training.nextRoutine != nil ? store.usualTrainingStart : nil,
            windDownAt: store.windDown, lightsOutAt: store.plannedLightsOut,
            doseAt: store.care.peptides.first.flatMap { MedicationLevels.nextDose(plan: $0, after: now, doses: store.care.peptideDoses) })
    }

    /// Today's supplements with their usual time, not yet taken first.
    static func supplementList(_ store: AppStore, now: Date) -> [EdenSnapshot.Supplement] {
        let sc = store.supplementClock
        let rows = store.care.supplements.map { s -> (EdenSnapshot.Supplement, Int) in
            let minute = sc.nudge(s, doses: store.care.doses, now: now)
            let time = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now).map(Clock.time)
            let at = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now)
            return (.init(id: s.id, name: SupplementNames.short(s.name), time: time, taken: store.care.taken(s.id, on: store.todayKey) != nil, at: at), minute)
        }
        return rows.sorted { ($0.0.taken ? 1 : 0, $0.1) < ($1.0.taken ? 1 : 0, $1.1) }.map(\.0)
    }

    /// Monday-first days of this week that had a workout.
    static func weekDays(_ store: AppStore) -> [Bool] {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2; cal.timeZone = PersonZone.current
        guard let start = cal.dateInterval(of: .weekOfYear, for: store.now)?.start else { return [] }
        return (0..<7).map { i in
            guard let d = cal.date(byAdding: .day, value: i, to: start) else { return false }
            return !store.training.workouts(on: Clock.key(d)).isEmpty
        }
    }

    /// Change in the 7-day average weight per week over the last 3 weeks (lb), when there's enough data.
    static func weightTrend(_ store: AppStore) -> Double? {
        let w = store.body.days.suffix(28).compactMap(\.weight)
        guard w.count >= 10 else { return nil }
        let first = w.prefix(7).reduce(0, +) / Double(min(7, w.count)), last = w.suffix(7).reduce(0, +) / Double(min(7, w.count))
        return (last - first) / 3
    }

    private static func short(_ title: String) -> String {
        title.replacingOccurrences(of: "Supplements not ticked: ", with: "")
    }

    /// Supplements whose reminder time has passed (or comes within the hour) and aren't ticked today.
    static func dueSupplements(_ store: AppStore, now: Date, lookAheadMinutes: Int = 60) -> [Supplement] {
        let calendar = Calendar.current
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let sc = store.supplementClock
        return store.care.supplements.filter {
            sc.nudge($0, doses: store.care.doses, now: now) <= minute + lookAheadMinutes && store.care.taken($0.id, on: store.todayKey) == nil
        }
    }

    private static func supplementsDue(_ store: AppStore, now: Date) -> (Int, String?) {
        let due = dueSupplements(store, now: now)
        let hour = Calendar.current.component(.hour, from: now)
        let label = hour < 11 ? "Morning supps" : hour < 16 ? "Midday supps" : hour < 21 ? "Evening supps" : "Bedtime supps"
        return (due.count, label)
    }

    static func usualMeal(_ store: AppStore, now: Date) -> (meal: UsualMeal, slot: Meal)? {
        let slot = Meal.at(now, calendar: store.clock.calendar)
        return store.usualMeal(slot).map { ($0, slot) }
    }

    // MARK: Live Activity

    private func syncActivity(_ store: AppStore) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let workout = store.training.active else {
            if let id = activity?.id {
                activity = nil
                // Activity isn't Sendable: look it up again inside the task instead of capturing it.
                Task { for a in Activity<WorkoutActivityAttributes>.activities where a.id == id { await a.end(nil, dismissalPolicy: .immediate) } }
            }
            return
        }
        let state = Self.activityState(store, workout: workout)
        if let id = activity?.id {
            Task { for a in Activity<WorkoutActivityAttributes>.activities where a.id == id { await a.update(ActivityContent(state: state, staleDate: nil)) } }
        } else {
            activity = try? Activity.request(attributes: WorkoutActivityAttributes(routine: workout.name),
                                             content: ActivityContent(state: state, staleDate: nil))
        }
    }

    static func activityState(_ store: AppStore, workout: Workout) -> WorkoutActivityAttributes.ContentState {
        let current = workout.currentExerciseIndex.map { workout.exercises[$0] } ?? workout.exercises.last
        let index = current?.currentSetIndex
        let working = current?.sets.filter { !$0.warmup } ?? []
        let doneWorking = working.filter(\.done).count
        let setLabel = current.map { _ in "Set \(min(doneWorking + 1, max(working.count, 1))) of \(max(working.count, 1))" } ?? ""
        var nextLine: String?
        if let c = current, let i = index {
            let planned = c.sets[i]
            let prev = store.training.previous(c.name, setIndex: max(0, doneWorking), warmup: planned.warmup)
            let plan = planned.weight.map { "\(store.weightUnit.load($0)) \(store.weightUnit.symbol) × \(planned.reps)" } ?? "\(planned.reps) reps"
            nextLine = plan + (prev.map { " · last time \(store.weightUnit.load($0.weight)) × \($0.reps)" } ?? "")
        }
        let resting = store.training.restEndsAt.flatMap { $0 > .now ? $0 : nil }
        return .init(restEndsAt: resting, restDuration: store.training.restDuration,
                     exercise: current?.name ?? workout.name, setLabel: setLabel, nextLine: nextLine, startedAt: workout.start)
    }

    // MARK: Actions (widgets, Live Activity, Control Center, Siri)

    func perform(_ action: EdenQuickAction) async -> String {
        guard let store else { return "Open the app to finish setting up." }
        if let live = store.live, !live.signedIn { return "Open the app and sign in first." }
        let now = store.now
        defer { sync() }
        switch action {
        case .usualMeal:
            guard let usual = Self.usualMeal(store, now: now) else {
                store.ui.pendingScreen = .search_food
                return "There's no usual meal for this time yet. Opening the food search."
            }
            let payload = LogPayload(heard: "The usual \(usual.meal.name)", meal: usual.slot, foods: usual.meal.items, usualName: usual.meal.name, recordApproval: false)
            guard store.chat.perform(.log(payload)) != nil else { return "That didn't save. Open the app to try again." }
            return "Logged \(usual.meal.name) for \(usual.slot.title.lowercased()). Undo it in the app if that's wrong."
        case .supplements:
            let due = Self.dueSupplements(store, now: now)
            guard !due.isEmpty else { return "Nothing is due right now." }
            let payload = LogPayload(heard: "Took them all", meal: Meal.at(now), supplements: due.map { .init(supplementID: $0.id, dose: $0.dose) }, recordApproval: false)
            guard store.chat.perform(.log(payload)) != nil else { return "That didn't save. Open the app to try again." }
            return "Ticked \(due.map(\.name).joined(separator: ", "))."
        case .logSet:
            guard let workout = store.training.active, let index = workout.currentExerciseIndex else { return "No set to log." }
            let ex = workout.exercises[index]
            guard let i = ex.currentSetIndex else { return "No set to log." }
            _ = store.chat.perform(.toggleSet(exercise: ex.id, set: ex.sets[i].id))
            return "Logged."
        case .extendRest:
            store.training.adjustRest(.extend)
            return "Added \(WorkoutRestAdjustment.step) seconds."
        case .shortenRest:
            store.training.adjustRest(.shorten)
            return "Took off \(WorkoutRestAdjustment.step) seconds."
        case .talk:
            store.ui.requestVoice = true
            return ""
        case .weighIn:
            store.ui.pendingScreen = .weigh_in
            return ""
        case .startWorkout:
            if store.training.active != nil { store.ui.showWorkout = true; return "" }
            store.ui.pendingWorkoutStart = true
            return ""
        case .open:
            return ""
        }
    }

    func tickSupplement(_ id: String) async -> String {
        guard let store else { return "Open the app to finish setting up." }
        defer { sync() }
        guard let s = store.care.supplements.first(where: { $0.id == id }) else { return "That supplement isn't in your list." }
        if store.care.taken(id, on: store.todayKey) != nil { return "\(s.name) is already ticked." }
        let payload = LogPayload(heard: "Took \(s.name)", meal: Meal.at(store.now), supplements: [.init(supplementID: s.id, dose: s.dose)], recordApproval: false)
        guard store.chat.perform(.log(payload)) != nil else { return "That didn't save. Open the app to try again." }
        return "Ticked \(s.name)."
    }

    /// eden://today, eden://food, eden://talk from widget taps.
    func open(_ url: URL) {
        guard let store, url.scheme == EdenShared.urlScheme else { return }
        switch url.host() {
        case "daybreak":
            if store.requirePlus() { store.ui.pendingScreen = .today }
        case "talk": store.ui.requestVoice = true
        case "food": store.ui.pendingScreen = .food_day
        case "weigh-in": store.ui.pendingScreen = .weigh_in
        case "supplements": store.ui.pendingScreen = .supplements
        case "training": store.ui.pendingScreen = .training_history
        case "peptides": store.ui.pendingScreen = .peptides
        case "body": store.ui.pendingScreen = .body
        default: store.ui.pendingScreen = .today
        }
    }
}
