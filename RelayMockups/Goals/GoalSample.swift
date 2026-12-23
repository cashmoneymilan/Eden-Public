#if DEBUG
import Foundation

enum GoalSample {
    static func seed(_ store: AppStore) {
        guard !store.usesLiveData else { return }
        let day = store.todayKey
        let monday = GoalProgress.monday(day)
        let habit = Goal(id: "sample-read", title: "Read 20 minutes", kind: .doIt, startsOn: GoalProgress.adding(-42, to: monday))
        let water = Goal(id: "sample-water", title: "Water", kind: .number, target: .init(value: 3, unit: "L"), startsOn: GoalProgress.adding(-42, to: monday))
        let weight = Goal(id: "sample-weight", title: "Reach 175 lb", kind: .byDate,
            target: .init(value: 175, unit: "lb", direction: .at_most, period: .by_date, startValue: 190, metric: .weight_lb),
            startsOn: GoalProgress.adding(-21, to: day), endsOn: GoalProgress.adding(42, to: day), backing: .weigh_in)
        store.care.goals = [habit, water, weight]
        store.care.commandments = [habit.title, water.title, weight.title]; store.care.planItemIDs = [habit.id, water.id, weight.id]
        store.care.done = [:]; store.care.goalValues = []
        for offset in 1...42 {
            let d = GoalProgress.adding(-offset, to: monday)
            store.care.goalValues.append(.init(goalID: water.id, day: d, time: GoalProgress.date(d)!, value: 3))
        }
        store.care.goalValues.append(.init(goalID: water.id, day: day, time: store.now, value: 1.5))
        store.goalSuggestionPrefs.dismissed = [:]
        store.goalSuggestionPrefs.selected = [:]; store.goalSuggestionPrefs.answered = []
    }
}
#endif
