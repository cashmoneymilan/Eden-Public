import Foundation
import Observation
import Testing
@testable import RelayMockups

@MainActor struct PerformanceTests {
    @Test func planAndDiaryFollowCorrectionsAndUndo() {
        let store = AppStore(usesLiveData: true, persists: false)
        let day = store.todayKey
        store.care.commandments = ["Protein floor"]
        store.chat.setBacking("Protein floor", .protein)
        store.food.targets.proteinFloor = 20
        let item = FoodItem(name: "Eggs", amount: "2", kcal: 144, protein: 14, carbs: 1, fat: 10, source: .library)
        let entry = store.food.add(FoodEntry(day: day, meal: .breakfast, time: store.now, items: [item]))
        #expect(store.totalsSoFar(day).protein == 14)
        #expect(!store.lbPlanStatus(0).met)
        store.food.entries[0].items[0].protein = 21
        #expect(store.lbPlanStatus(0).met)
        #expect(store.totalsSoFar(day).protein == 21)
        store.food.remove(entry.id)
        #expect(store.totalsSoFar(day) == .empty)
        #expect(!store.lbPlanStatus(0).met)
    }

    @Test func weightAverageTracksImportedAndLocalReadings() {
        let body = BodyModel(liveMode: true)
        let now = Date(), day = JSONValue.personDay(now)
        body.setDays([BodyDay(day: day, date: now, sleepHours: 7, bedtime: now, wake: now, deep: 1,
                              rem: 2, light: 4, awake: 0, hrv: 50, rhr: 60, recovery: 70, strain: 6, steps: 4000)])
        body.importedWeights = [day: WeighIn(day: day, time: now, weight: 180)]
        #expect(body.weightAverage.last?.value == 180)
        let local = body.addWeighIn(185, at: now)
        #expect(body.weightAverage.last?.value == 185)
        body.removeWeighIn(local.id)
        #expect(body.weightAverage.last?.value == 180)
        body.importedWeights = [:]
        #expect(body.weightAverage.isEmpty)
    }

    @Test func dosesMoveBetweenDaysAndShoppingCopiesKeepTheirOwnLists() throws {
        let care = CareModel()
        let day = "2026-10-18", next = "2026-10-19"
        care.doses = [SupplementDose(supplementID: "creatine", day: day, time: .now, dose: "5 g")]
        care.peptideDoses = [PeptideDose(product: "sample", amountMg: 1, day: day, time: .now)]
        #expect(care.doses(on: day).count == 1 && care.peptideDoses(on: day).count == 1)
        care.doses[0].day = next
        care.peptideDoses[0].day = next
        #expect(care.doses(on: day).isEmpty && care.peptideDoses(on: day).isEmpty)
        #expect(care.taken("creatine", on: next) != nil && care.peptideDoses(on: next).count == 1)

        var groceries = GroceryModel.sample(day: day)
        let previous = groceries
        let id = try #require(previous.needed.first?.id)
        #expect(groceries.bought(on: day).isEmpty)
        groceries.shopping[0].status = "bought"
        groceries.shopping[0].boughtDay = day
        #expect(previous.needed.first?.id == id && previous.bought(on: day).isEmpty)
        #expect(!groceries.needed.contains { $0.id == id } && groceries.bought(on: day).map(\.id) == [id])
        let oldDate = previous.checkedByDay[day]?.count
        groceries.orders[0].date = next
        #expect(oldDate != nil && groceries.checkedByDay[next]?.count == oldDate)
        #expect(previous.checkedByDay[next] == nil)
        let reopened = try JSONDecoder().decode(GroceryModel.self, from: JSONEncoder().encode(groceries))
        #expect(reopened.needed == groceries.needed && reopened.bought(on: day) == groceries.bought(on: day))
    }

    @Test func trainingTargetsTrackWorkoutCompletionMoveAndRemoval() {
        let store = AppStore(usesLiveData: true, persists: false)
        let day = store.clock.key(-2), next = store.clock.key(-1)
        var rest = DayTargets(store.food.targets)
        rest.kcal = 1900
        var trained = rest
        trained.kcal = 2300
        store.food.targets.schedule = TargetSchedule(mode: .training_rest, variants: ["training": trained, "rest": rest])
        store.training.history = [Workout(name: "Upper A", start: store.clock.day(-2), exercises: [])]
        #expect(store.targets(for: day).kcal == 1900 && store.training.finished.isEmpty)
        store.training.history[0].end = store.clock.day(-2)
        #expect(store.targets(for: day).kcal == 2300 && store.training.finished.count == 1)
        store.training.history[0].start = store.clock.day(-1)
        #expect(store.targets(for: day).kcal == 1900 && store.targets(for: next).kcal == 2300)
        store.training.history.removeAll()
        #expect(store.targets(for: next).kcal == 1900 && store.training.finished.isEmpty)
    }

    @Test func todayKeyFollowsMidnightAndAClockCorrection() throws {
        let start = try #require(Clock.date(fromKey: "2026-10-18"))
        var instant = start.addingTimeInterval(-1)
        let clock = Clock(realNow: { instant })
        #expect(clock.todayKey == "2026-10-17")
        instant = start
        #expect(clock.todayKey == "2026-10-18")
        instant = start.addingTimeInterval(-1)
        #expect(clock.todayKey == "2026-10-17")
    }

    @Test func chatRenderingTracksTextChangesUnderTheSameID() {
        var message = ChatMessage(role: .assistant, text: "**First**")
        let first = ChatAnswerView.rendered(message)
        #expect(first.plain == "First" && ChatAnswerView.rendered(message) === first)
        message.text = "**Second**"
        #expect(ChatAnswerView.rendered(message).plain == "Second")
    }
}
