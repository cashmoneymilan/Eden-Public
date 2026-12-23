import Foundation

enum NDKind: String, CaseIterable, Codable {
    case save, recovery, missedBreakfast, missedLunch, missedDinner, bedtime
    var setting: NudgeKind {
        switch self {
        case .save: .save
        case .recovery: .recovery
        case .missedBreakfast, .missedLunch, .missedDinner: .missedMeal
        case .bedtime: .bedtime
        }
    }
    var meal: Meal? {
        switch self {
        case .missedBreakfast: .breakfast
        case .missedLunch: .lunch
        case .missedDinner: .dinner
        default: nil
        }
    }
}

struct NDNudge: Equatable {
    var id: String
    var kind: NDKind
    var fireDate: Date
    var title: String
    var body: String
    var category: String

    var reminder: CareReminder {
        CareReminder(id: id, title: title, body: body, fireDate: fireDate, category: category)
    }
}

/// Values copied from the store before planning. `plan` only reads this value and `now`.
struct NDSnapshot {
    var day: DayKey
    var calendar: Calendar
    var quietStart: Int
    var quietEnd: Int
    var enabled = true
    var nudges = Set(NudgeKind.allCases)
    var workoutActive = false
    var saveProblem = false
    var blockedSave = false
    var recovery: Double?
    var routine: String?
    var routineTime: Date?
    var missedMeals: [(Meal, Date)] = []
    var yesterdayMeals: Set<Meal> = []
    var bedtimePattern: String?
    var usualBedtime: Date?
}

enum NDPlanner {
    static func plan(_ input: NDSnapshot, now: Date) -> [NDNudge] {
        guard input.enabled, !input.workoutActive else { return [] }
        let cal = input.calendar
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        return candidates(input, now: now).filter { $0.fireDate < tomorrow && !quiet($0.fireDate, input) }
    }

    /// Ranked, data-backed candidates before daily budget and quiet-hour filtering (also used by Debug screenshots).
    static func candidates(_ input: NDSnapshot, now: Date) -> [NDNudge] {
        guard input.enabled else { return [] }
        func make(_ kind: NDKind, _ date: Date, _ title: String, _ body: String, _ category: String = "") -> NDNudge {
            NDNudge(id: "nd.\(input.day).\(kind.rawValue)", kind: kind, fireDate: max(date, now.addingTimeInterval(5)),
                    title: title, body: body, category: category)
        }
        var candidates: [NDNudge] = []
        if input.saveProblem {
            candidates.append(make(.save, now, input.blockedSave ? "A save didn't go through." : "A save is still waiting.",
                                   "Open Life to review it."))
        }
        if let recovery = input.recovery, recovery < 34, let routine = input.routine {
            candidates.append(make(.recovery, input.routineTime ?? now, "Recovery \(Fmt.n(recovery))%. Make \(routine) 15% lighter?", "", "nd.recovery"))
        }
        for (meal, due) in input.missedMeals {
            let kind: NDKind = switch meal { case .breakfast: .missedBreakfast; case .lunch: .missedLunch; case .dinner: .missedDinner; case .snack: .missedLunch }
            candidates.append(make(kind, due, "Nothing logged for \(meal.title.lowercased()).", "",
                                   input.yesterdayMeals.contains(meal) ? "nd.missed" : "nd.missed.skipOnly"))
        }
        if let pattern = input.bedtimePattern, let bed = input.usualBedtime {
            candidates.append(make(.bedtime, bed.addingTimeInterval(-15 * 60), pattern, ""))
        }
        return candidates.filter { input.nudges.contains($0.kind.setting) }
    }

    private static func quiet(_ date: Date, _ input: NDSnapshot) -> Bool {
        let c = input.calendar.dateComponents([.hour, .minute], from: date)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return CheckInTiming(quietStart: input.quietStart, quietEnd: input.quietEnd).isQuiet(minute)
    }
}

extension NDSnapshot {
    @MainActor init(store: AppStore) {
        let now = store.clock.now, cal = store.clock.calendar
        day = store.todayKey; calendar = cal
        quietStart = store.settings.checkInTiming.quietStart
        quietEnd = store.settings.checkInTiming.quietEnd
        enabled = store.settings.edenEnabled
        nudges = store.settings.nudges
        workoutActive = store.training.active != nil
        blockedSave = (store.live?.blockedCount ?? 0) > 0
        saveProblem = blockedSave || (store.live?.queueItems.contains { now.timeIntervalSince($0.createdAt) > 6 * 3600 } ?? false)
        recovery = store.body.day(day)?.recovery
        routine = store.trainingDue ? store.training.nextRoutine?.name : nil
        routineTime = store.usualTrainingStart
        missedMeals = [Meal.dinner, .lunch, .breakfast].compactMap { meal in
            store.missedMealDue(meal, at: now).map { (meal, $0) }
        }
        yesterdayMeals = Set([Meal.breakfast, .lunch, .dinner].filter {
            !store.food.entries(on: store.clock.key(-1), meal: $0).isEmpty
        })
        if let p = LBBedtimePattern.find(store) {
            let rhythm = store.sleepRhythm
            let usual = store.today(minutes: rhythm.bedtimeMinute)
            let pattern = p.lateRate >= 0.5 ? "In bed after 11, you usually sleep under 7 h." : "In bed after 11, you sleep under 7 h more often."
            bedtimePattern = pattern + " Your usual bedtime is \(Clock.time(usual)); lights out tonight is \(Clock.time(store.plannedLightsOut))."
            let bed = store.plannedLightsOut
            if now <= bed.addingTimeInterval(-15 * 60) { usualBedtime = bed }
        }
    }
}
