import Foundation
import HealthKit
import Testing
@testable import RelayMockups

@MainActor
struct WeightTrendTests {
    private func store(unit: WeightUnit = .lb) throws -> AppStore {
        let monday = try #require(Clock.date(fromKey: "2026-09-14"))
        let noon = try #require(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: monday))
        let store = AppStore(usesLiveData: true, persists: false, clock: Clock(realNow: { noon }))
        store.clock.pretend = .now
        store.settings.weightUnit = unit
        return store
    }

    @Test func datedStartingWeightPersistsAndDefinesProgress() throws {
        let store = try store(unit: .kg)
        let startDay = store.clock.day(-4)
        #expect(store.body.startingWeighIn == nil)
        #expect(store.body.weighIns.isEmpty)

        let pounds = try #require(store.weightUnit.parse("100"))
        let applied = try store.chat.registry.perform(.startingWeight(pounds, date: startDay))
        let start = try #require(store.body.startingWeighIn)
        #expect(start.day == "2026-09-10")
        #expect(start.time == startDay)
        #expect(start.weight == WeightUnit.kg.toPounds(100))
        let write = try #require(applied.writes.first)
        let command = try #require(LiveCommands.build(write).first)
        let payload = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(command))["payload"]
        #expect(payload["date"] == .string("2026-09-10"))
        #expect(payload["pounds"] == .number(pounds))
        #expect(store.body.weights.first?.value == pounds)
        #expect(store.startingWeightProgress?.change == 0)

        var cache = ServiceCache()
        cache.body = .object(["appWeighIns": .object(["records": .array([.object([
            "id": .string("starting-weight"), "measuredAt": payload["measured_at"], "pounds": payload["pounds"],
            "revision": .number(1), "request_id": .string(write.requestID)
        ])])])])
        store.body.weighIns[0].requestID = write.requestID
        LiveMapper.apply(cache, to: store)
        #expect(store.body.startingWeighIn?.id == start.id)

        _ = try store.chat.registry.perform(.weighIn(207.4))
        #expect(store.startingWeightProgress?.change == 207.4 - pounds)

        let data = try JSONEncoder().encode(store.body.data)
        let restored = BodyModel(liveMode: true)
        restored.load(try JSONDecoder().decode(BodyModel.Data.self, from: data))
        #expect(restored.startingWeighIn == store.body.startingWeighIn)
        let oldSnapshot = Data(#"{"weighIns":[]}"#.utf8)
        restored.load(try JSONDecoder().decode(BodyModel.Data.self, from: oldSnapshot))
        #expect(restored.startingWeighIn == nil)

        #expect(throws: ActionRegistry.Failure.self) {
            try store.chat.registry.perform(.startingWeight(pounds, date: store.clock.day(1)))
        }
        applied.undo()
        #expect(store.body.startingWeighIn == nil)
        #expect(store.body.weighIns.map(\.weight) == [207.4])
    }

    @Test func newestHealthReadingShowsWithoutBodyDays() throws {
        let store = try store()
        let type = HKQuantityType(.bodyMass)
        func sample(_ pounds: Double, at date: Date) -> HKQuantitySample {
            HKQuantitySample(type: type, quantity: HKQuantity(unit: .pound(), doubleValue: pounds), start: date, end: date)
        }
        let friday = store.clock.at(hour: 9, minute: 0, dayOffset: -3)
        let earlier = friday.addingTimeInterval(-3600)
        let old = store.clock.at(hour: 9, minute: 0, dayOffset: -8)
        let weights = LiveHealthSteps.weightsByDay(newestFirst: [
            sample(207.4, at: friday), sample(208, at: earlier), sample(209, at: old)
        ])
        store.body.importedWeights = LiveMapper.importedWeights(.null, healthWeights: weights)
        #expect(store.body.days.isEmpty)
        #expect(store.body.weights.map(\.value) == [209, 207.4])
        #expect(store.lastWeightLabel == "Last 207.4 lb · Fri")
        #expect(store.weightDateLabel(store.clock.day(-1)) == "Yesterday")
        #expect(store.weightDateLabel(old) == "Sep 6")

        _ = try store.chat.registry.perform(.weighIn(207))
        #expect(store.lastWeightLabel == "Last 207.0 lb · Today")
        #expect(store.metricValue(.weight, on: store.todayKey)?.value == 207)
        store.settings.weightUnit = .kg
        #expect(store.lastWeightLabel == "Last 93.9 kg · Today")
    }

    @Test func lineAndWeightPlotsStartAtFirstReadingInSelectedRange() throws {
        let store = try store()
        let date = store.clock.day(-4)
        let day = Clock.key(date)
        store.body.setDays([BodyDay(day: day, date: date, sleepHours: 7, bedtime: date, wake: date,
            deep: 1, rem: 1, light: 5, awake: 0, hrv: 40, rhr: 55, recovery: 80, strain: 10, steps: 8000)])
        _ = try store.chat.registry.perform(.startingWeight(210, date: date))

        for metric in [Metric.hrv, .weight] {
            let week = ChartSeries(store: store, spec: ChartSpec(metric: metric, days: 7))
            #expect(week.current.count == 7)
            #expect(week.plotStart == date)
            #expect(week.since == date)

            let startsOnReading = ChartSeries(store: store, spec: ChartSpec(metric: metric, days: 5))
            #expect(startsOnReading.plotStart == date)
            #expect(startsOnReading.since == nil)
        }
        let bars = ChartSeries(store: store, spec: ChartSpec(metric: .steps, days: 7))
        #expect(bars.plotStart == store.clock.day(-6))
        #expect(bars.since == nil)
        let empty = ChartSeries(store: store, spec: ChartSpec(metric: .weight, days: 3))
        #expect(empty.stats.count == 0)
        #expect(empty.since == nil)
    }
}
