import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct RecoveryDriversTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }
    private func day(_ offset: Int) -> Date {
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        return calendar.date(byAdding: .day, value: offset, to: start)!
    }
    private func fixture(count: Int = 60, effect: Double = 8, withCount: Int? = nil)
        -> (readings: [RecoveryDrivers.Reading], behaviour: RecoveryDrivers.Behaviour) {
        var readings: [RecoveryDrivers.Reading] = []
        var days: [Date: Bool] = [:]
        for i in 0..<count {
            let taken = withCount.map { i < $0 } ?? i.isMultiple(of: 2)
            days[day(i)] = taken
            // The same noise distribution in each alternating group.
            let noise = Double((i / 2) % 5 - 2)
            readings.append(.init(date: day(i + 1), recovery: 60 + noise + (taken ? effect : 0)))
        }
        return (readings, .init(id: "supplement:magnesium", title: "Magnesium", days: days))
    }
    private func compute(_ readings: [RecoveryDrivers.Reading], _ behaviours: [RecoveryDrivers.Behaviour], through: Int = 60) -> [RecoveryDrivers.Driver] {
        RecoveryDrivers.compute(readings: readings, behaviours: behaviours, through: day(through), calendar: calendar)
    }

    @Test func magnesiumHasEightPointAssociationOverSixtyNights() throws {
        let input = fixture()
        let driver = try #require(compute(input.readings, [input.behaviour]).first)
        #expect(driver.behaviour == "supplement:magnesium")
        #expect(driver.diff == 8 && driver.withMean == 68 && driver.withoutMean == 60)
        #expect(driver.nWith == 30 && driver.nWithout == 30)
        #expect(driver.label == "Magnesium: +8 recovery the next morning (30 nights vs 30)")
    }

    @Test func noEffectAndSmallEffectsReturnNothing() {
        for effect in [0.0, 3.0, -3.0] {
            let input = fixture(effect: effect)
            #expect(compute(input.readings, [input.behaviour]).isEmpty)
        }
    }

    @Test func bothGroupsNeedSixNights() {
        for count in [5, 55] {
            let input = fixture(withCount: count)
            #expect(compute(input.readings, [input.behaviour]).isEmpty)
        }
        let input = fixture(withCount: 6)
        #expect(compute(input.readings, [input.behaviour]).first?.nWith == 6)
    }

    @Test func pairingUsesNextCalendarMorningAcrossDSTAndGaps() throws {
        var input = fixture(effect: -8)
        // Missing March 9 recovery does not pair March 8's dose with March 10.
        input.readings.removeAll { $0.date == day(8) }
        let driver = try #require(compute(input.readings, [input.behaviour]).first)
        #expect(driver.diff < -7 && driver.nWith == 30 && driver.nWithout == 29)
        #expect(driver.label.contains("−"))
        // Same-day pairing on this alternating fixture would reverse the sign.
        #expect(calendar.dateComponents([.hour], from: day(7), to: day(8)).hour == 23)
    }

    @Test func unknownDaysInvalidRecoveriesAndDuplicateMorningsDoNotInflateCounts() throws {
        var input = fixture()
        input.behaviour.days.removeValue(forKey: day(0))
        input.readings += [input.readings[2], .init(date: day(2), recovery: .nan), .init(date: day(4), recovery: 101)]
        let driver = try #require(compute(input.readings, [input.behaviour]).first)
        #expect(driver.nWith == 29 && driver.nWithout == 30)
    }

    @Test func windowIsNinetyCalendarDaysAndExcludesFutureReadings() throws {
        var input = fixture(count: 102)
        // Last recovery in the window is day 100; days 1...10 and 101...102 are excluded.
        input.readings[0].recovery = 0
        let driver = try #require(compute(input.readings, [input.behaviour], through: 100).first)
        #expect(driver.nWith == 45 && driver.nWithout == 45 && driver.diff == 8)
    }

    @Test func welchUsesStudentTAndRejectsNoisyDifferences() {
        #expect(abs(RecoveryDrivers.twoSidedProbability(t: 2, degreesOfFreedom: 10) - 0.0733880347707404) < 1e-12)
        #expect(abs(RecoveryDrivers.twoSidedProbability(t: 1, degreesOfFreedom: 1) - 0.5) < 1e-12)
        #expect(RecoveryDrivers.twoSidedProbability(t: 0, degreesOfFreedom: 10) == 1)
        var input = fixture(count: 12)
        for i in 0..<12 { input.readings[i].recovery = Double((i / 2) * 16 + (i.isMultiple(of: 2) ? 8 : 0)) }
        #expect(compute(input.readings, [input.behaviour]).isEmpty)
        // Different constant groups have a zero-variance limit, rather than producing NaN.
        for i in 0..<12 { input.readings[i].recovery = i.isMultiple(of: 2) ? 68 : 60 }
        #expect(compute(input.readings, [input.behaviour]).first?.diff == 8)
        // Unequal variances/counts: df = 5, t = 1.9. A normal approximation would pass p < .1;
        // Welch correctly excludes it. Moving the control mean to 45 makes t = 2.5 qualify.
        var unequal = fixture(count: 16, withCount: 6)
        for i in 0..<16 { unequal.readings[i].recovery = i < 6 ? (i == 5 ? 70 : 50) : 47 }
        #expect(compute(unequal.readings, [unequal.behaviour]).isEmpty)
        for i in 6..<16 { unequal.readings[i].recovery = 45 }
        #expect(compute(unequal.readings, [unequal.behaviour]).first?.nWithout == 10)
    }

    @Test func returnsAtMostFiveInDescendingAbsoluteEffect() {
        let input = fixture()
        let behaviours = (0..<7).map { index in
            RecoveryDrivers.Behaviour(id: "habit-\(index)", title: "Habit \(index)",
                                      days: input.behaviour.days.mapValues { index.isMultiple(of: 2) ? $0 : !$0 })
        }
        let drivers = compute(input.readings, behaviours)
        #expect(drivers.count == 5)
        #expect(drivers.map(\.behaviour) == (0..<5).map { "habit-\($0)" })
        #expect(drivers.map(\.diff) == [8, -8, 8, -8, 8])
        let readings = (0..<60).map { RecoveryDrivers.Reading(date: day($0 + 1), recovery: $0 < 30 ? 80 : 40) }
        let ranked = (0..<7).reversed().map { index in
            RecoveryDrivers.Behaviour(id: "rank-\(index)", title: "Habit \(index)",
                                      days: Dictionary(uniqueKeysWithValues: (0..<60).map { (day($0), $0 < 30 - index * 4) }))
        }
        let result = compute(readings, ranked)
        #expect(result.map(\.behaviour) == (0..<5).map { "rank-\($0)" })
        #expect(zip(result, result.dropFirst()).allSatisfy { abs($0.diff) > abs($1.diff) })
    }

    @Test func alcoholMatchesWholeWordsOnly() {
        for word in RecoveryDrivers.alcoholWords { #expect(RecoveryDrivers.containsAlcohol("One \(word.uppercased()).")) }
        for name in ["ginger", "rumble bar", "protein", "champagneberry"] {
            #expect(!RecoveryDrivers.containsAlcohol(name))
        }
    }
}

@MainActor @Suite(.serialized)
struct RecoveryDriversStoreTests {
    private let magnesium = Supplement(id: "mag", name: "Magnesium", dose: "1", timing: "Bedtime", aliases: [])
    private var calendar: Calendar { LiveMapper.calendar }
    private func day(_ offset: Int, hour: Int = 0, minute: Int = 0) -> Date {
        let start = LiveMapper.date("2026-07-01")!
        let date = calendar.date(byAdding: .day, value: offset, to: start)!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date)!
    }
    private func store() -> AppStore {
        let now = day(60, hour: 12)
        let store = AppStore(usesLiveData: true, persists: false, liveStore: nil, clock: Clock(realNow: { now }))
        store.care.supplements = []; store.care.doses = []; store.training.history = []; store.food.entries = []
        store.food.targets = .init(kcal: 2000, protein: 100)
        store.food.targetHistory = []
        store.body.setDays((0..<60).map { i in
            let date = day(i + 1)
            return BodyDay(day: JSONValue.personDay(date), date: date, sleepHours: 8, bedtime: day(i, hour: 23), wake: day(i + 1, hour: 7),
                           deep: 2, rem: 2, light: 4, awake: 0, hrv: 50, rhr: 60,
                           recovery: i.isMultiple(of: 2) ? 68 : 60, strain: 0, steps: 0)
        })
        return store
    }
    private func meal(_ i: Int, hour: Int = 18, minute: Int = 0, name: String = "Dinner", kcal: Double = 2000, protein: Double = 80) -> FoodEntry {
        .init(day: JSONValue.personDay(day(i)), meal: .dinner, time: day(i, hour: hour, minute: minute),
              items: [.init(name: name, amount: "1 serving", kcal: kcal, protein: protein, carbs: 100, fat: 50, source: .estimate)])
    }

    @Test func coachAndCatalogUseTheSameDriversWithoutAddingADefaultCard() throws {
        let store = store()
        store.care.supplements = [magnesium]
        store.care.doses = stride(from: 0, to: 60, by: 2).map {
            SupplementDose(supplementID: magnesium.id, day: JSONValue.personDay(day($0)), time: day($0, hour: 22), dose: "1")
        }
        let driver = try #require(store.recoveryDrivers().first)
        #expect(driver.diff == 8 && driver.nWith == 30 && driver.nWithout == 30)
        let outcome = ToolRunner(store: store).run(name: "get_recovery_drivers", arguments: "{}")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(outcome.output.utf8)) as? [String: Any])
        let rows = try #require(json["drivers"] as? [[String: Any]])
        #expect(outcome.ok && rows.count == 1)
        #expect(rows[0]["label"] as? String == driver.label && rows[0]["diff"] as? Double == driver.diff)
        #expect(rows[0]["nWith"] as? Int == 30 && rows[0]["nWithout"] as? Int == 30)
        #expect(json["footer"] as? String == RecoveryDrivers.footer)
        #expect(EngineTools.readNames.contains("get_recovery_drivers"))
        let card = try #require(TodayCatalog.items(store).first { $0.card.kind == .recoveryDrivers }?.card)
        #expect(card.title == "Roots")
        let layout = TodayLayout(defaults: nil)
        #expect(!layout.state.cards.contains { $0.kind == .recoveryDrivers })
        layout.add(card, to: [.day])
        #expect(layout.visible(.day, day: store.todayKey).contains { $0.kind == .recoveryDrivers })
    }

    @Test func foodBehavioursRespectTimesTargetsAndMissingLogs() throws {
        for behaviour in ["late-eating", "protein-target", "calories-over-target", "alcohol"] {
            let store = store()
            store.food.entries = (0..<60).map { i in
                let with = i.isMultiple(of: 2)
                return meal(i, hour: behaviour == "late-eating" ? 21 : 18,
                            minute: behaviour == "late-eating" && with ? 1 : 0,
                            name: behaviour == "alcohol" && with ? "Wine" : "Ginger rice",
                            kcal: behaviour == "calories-over-target" ? (with ? 2301 : 2300) : 2000,
                            protein: behaviour == "protein-target" && with ? 100 : 80)
            }
            let driver = try #require(store.recoveryDrivers().first { $0.behaviour == behaviour })
            #expect(driver.diff == 8 && driver.nWith == 30 && driver.nWithout == 30)
            store.food.entries.removeAll { $0.day == JSONValue.personDay(day(1)) }
            #expect(store.recoveryDrivers().first { $0.behaviour == behaviour }?.nWithout == 29)
        }
    }

    @Test func historicalTargetsAreUsed() throws {
        let store = store()
        store.food.targetHistory = [
            .init(from: JSONValue.personDay(day(0)), targets: .init(kcal: 2000, protein: 80)),
            .init(from: JSONValue.personDay(day(30)), targets: .init(kcal: 2400, protein: 120))
        ]
        store.food.entries = (0..<60).map { i in
            let target = i < 30 ? 80.0 : 120.0
            return meal(i, kcal: i < 30 ? 2000 : 2400, protein: target - (i.isMultiple(of: 2) ? 0 : 10))
        }
        let driver = try #require(store.recoveryDrivers().first { $0.behaviour == "protein-target" })
        #expect(driver.diff == 8 && driver.nWith == 30 && driver.nWithout == 30)
    }

    @Test func lateTrainingComparesOnlyTrainingDays() throws {
        let store = store()
        store.training.history = (0..<60).map { i in
            .init(name: "Workout", start: day(i, hour: 19, minute: i.isMultiple(of: 2) ? 1 : 0), end: day(i, hour: 20), exercises: [])
        }
        let late = try #require(store.recoveryDrivers().first { $0.behaviour == "late-training" })
        #expect(late.diff == 8 && late.nWith == 30 && late.nWithout == 30)
        store.training.history.removeAll { calendar.component(.minute, from: $0.start) == 0 }
        let trained = try #require(store.recoveryDrivers().first { $0.behaviour == "trained" })
        #expect(trained.diff == 8 && trained.nWith == 30 && trained.nWithout == 30)
        #expect(!store.recoveryDrivers().contains { $0.behaviour == "late-training" })
    }
}
