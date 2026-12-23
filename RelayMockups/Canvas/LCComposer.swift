import Foundation

// Life Canvas · the composer of the page. A pure function of what the store holds and the time of day: which blocks
// show, in what order, for this moment. Views never decide this; they draw what `LCComposer.compose` returns.

/// The moment the page is arranged for.
enum LCMoment: String, CaseIterable, Codable {
    case morning, midday, gym, evening

    /// "arranged for the morning"
    var phrase: String {
        switch self {
        case .morning: "arranged for the morning"
        case .midday: "arranged for midday"
        case .gym: "arranged for the gym"
        case .evening: "arranged for the evening"
        }
    }
}

/// One block on the canvas. `name` is stable for the day, so answers and pins can refer to it.
enum LCBlock: String, CaseIterable, Codable {
    /// The serif brief line (last night + today's two things).
    case brief
    /// Today's plan, self-ticking.
    case plan
    /// Recovery and strain, side by side.
    case bodyPair = "body-pair"
    /// Meals logged so far.
    case meals
    /// kcal and macro progress.
    case nutrition
    /// "Nothing logged for lunch".
    case missedLog = "missed-log"
    /// The live (or ready) workout card.
    case workout
    /// Tonight's check-in.
    case checkIn = "check-in"
    /// Today in numbers.
    case summary
    /// Tomorrow's plan.
    case tomorrow
    /// A pattern Coach noticed in the data.
    case pattern
    /// Where answers to questions are inserted.
    case answers

    var name: String { rawValue }
}

/// Everything the composer looks at, read once from the store. Kept plain so ordering is testable without views.
struct LCInput: Equatable {
    var hour: Int
    var minute: Int = 0
    var workoutActive = false
    /// A lift is due today and its usual start is near (from 30 min before to 60 min after).
    var nearUsualLift = false
    var hasBodyToday = false
    var mealsToday = 0
    /// A meal window passed with nothing logged (and not marked skipped).
    var missedMeal = false
    var hasPattern = false
    /// Forces a moment (Debug `--lc-time`).
    var override: LCMoment? = nil
}

struct LCPage: Equatable {
    var moment: LCMoment
    var blocks: [LCBlock]
    var names: [String] { blocks.map(\.name) }
}

enum LCComposer {
    static func moment(_ i: LCInput) -> LCMoment {
        if i.workoutActive { return .gym }
        if let o = i.override { return o }
        if i.nearUsualLift { return .gym }
        if i.hour < 11 { return .morning }
        if i.hour < 18 { return .midday }
        return .evening
    }

    static func compose(_ i: LCInput) -> LCPage {
        let m = moment(i)
        var b: [LCBlock]
        switch m {
        case .morning:
            b = [.brief, .answers, .plan]
            if i.hasBodyToday { b.append(.bodyPair) }
            if i.mealsToday > 0 { b.append(.meals) }
        case .midday:
            b = [.nutrition, .answers]
            if i.mealsToday > 0 { b.append(.meals) }
            if i.missedMeal { b.append(.missedLog) }
            b.append(.plan)
        case .gym:
            b = [.workout, .answers, .nutrition, .plan]
        case .evening:
            b = [.checkIn, .answers, .summary, .tomorrow]
            if i.hasPattern { b.append(.pattern) }
        }
        return LCPage(moment: m, blocks: b)
    }
}

extension LCInput {
    /// Reads the store at its own clock. `skippedMeals` is the device-only "Skipped" list the missed-log card keeps.
    @MainActor init(store: AppStore, skippedMeals: String, override: LCMoment? = nil) {
        let now = store.clock.now
        let cal = store.clock.calendar
        hour = cal.component(.hour, from: now)
        minute = cal.component(.minute, from: now)
        workoutActive = store.training.active != nil
        if store.trainingDue, let start = store.usualTrainingStart {
            let d = now.timeIntervalSince(start)
            nearUsualLift = d >= -30 * 60 && d <= 60 * 60
        }
        hasBodyToday = store.lbBodyToday != nil
        mealsToday = store.food.entries(on: store.todayKey).count
        missedMeal = LBMissedLogCard.missed(store, skipped: skippedMeals) != nil
        hasPattern = LBBedtimePattern.find(store) != nil
        self.override = override
    }
}
