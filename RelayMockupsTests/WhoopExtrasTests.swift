import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct WhoopExtrasTests {
    private func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
    private func day(_ key: DayKey, temp: Double? = nil) -> BodyDay {
        let date = LiveMapper.date(key)!
        return BodyDay(day: key, date: date, weight: nil, sleepHours: 7, bedtime: date, wake: date,
                       deep: 1, rem: 2, light: 4, awake: 0, hrv: 24.1, rhr: 80, recovery: 34,
                       strain: 4.21, steps: 0, skinTempC: temp)
    }
    private func trend(_ key: String) throws -> JSONValue {
        try json("""
        {"date":"\(key)","sleep_hours":7,"sleep_start":"2026-10-08T02:00:00Z",
         "sleep_end":"2026-10-08T09:00:00Z","stages_min":{"deep":60,"rem":120,"light":240,"awake":0},
         "hrv":24.1,"rhr":80,"recovery":34,"strain":4.21}
        """)
    }

    @Test func mapsRealRecordThroughCacheAndPreservesNulls() throws {
        let record = try json("""
        {"date":"2026-10-08","cycle":{"strain":4.21,"calories_kcal":1917.1,"day_completion":"completed_day"},
         "recovery":{"spo2":93.79,"skin_temp_celsius":32.34},
         "sleep":{"sleep_performance_percentage":72,"respiratory_rate":13.71,"disturbances":17,
          "sleep_needed":{"baseline_seconds":28757,"sleep_debt_seconds":7668,"recent_strain_seconds":185,"recent_nap_seconds":0}},
         "workouts":[{"id":"real","start":"2026-10-06T18:05:31.247Z","end":"2026-10-06T19:05:31.247Z",
          "sport_name":"weight_lifting","strain":13.45,"calories_kcal":442,"average_hr":128,"max_hr":161,
          "distance_meters":null,"zone_minutes":[10.3,32.8,18.4,3.9,0,0]},
          {"id":"bad","start":"invalid","end":"invalid"},
          {"id":"old","start":"2026-10-06T20:00:00Z","end":"2026-10-06T21:00:00Z"}]}
        """)
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache()
        cache.trends = .object(["whoop": .object(["days": .array([try trend("2026-10-08"), try trend("2026-10-09")])])])
        cache.health = .object(["sources": .object(["whoop": .object(["records": .array([record,
            try json(#"{"date":"2026-10-09","cycle":null,"recovery":null,"sleep":{}}"#)])])])])
        LiveMapper.apply(cache, to: store)
        let d = try #require(store.body.day("2026-10-08"))
        #expect(d.burnedKcal == 1917.1 && d.dayComplete == true)
        #expect(d.spo2 == 93.79 && d.skinTempC == 32.34 && d.respRate == 13.71)
        #expect(d.sleepNeedHours == 36610.0 / 3600 && d.sleepDebtHours == 7668.0 / 3600)
        #expect(d.sleepPerformance == 72 && d.disturbances == 17)
        let workouts = try #require(d.whoopWorkouts)
        #expect(workouts.count == 2 && workouts[0].sport == "Weight Lifting")
        #expect(workouts[0].strain == 13.45 && workouts[0].kcal == 442)
        #expect(workouts[0].avgHR == 128 && workouts[0].maxHR == 161)
        #expect(workouts[0].zoneMinutes == [10.3,32.8,18.4,3.9,0,0] && workouts[0].distanceMeters == nil)
        #expect(workouts[1].sport == "Activity" && workouts[1].zoneMinutes == nil)
        let empty = try #require(store.body.day("2026-10-09"))
        #expect(empty.burnedKcal == nil && empty.dayComplete == nil && empty.spo2 == nil)
        #expect(empty.respRate == nil && empty.skinTempC == nil && empty.sleepNeedHours == nil && empty.whoopWorkouts == nil)
        #expect(store.whoopWorkouts(on: "2026-10-06").count == 2)
    }

    @Test func rejectsInvalidRangesAndIncompleteSleepNeed() throws {
        let record = try json("""
        {"date":"2026-10-08","cycle":{"calories_kcal":-1,"day_completion":"pending"},
         "recovery":{"spo2":69,"skin_temp_celsius":41},"sleep":{"respiratory_rate":41,"sleep_needed":{"baseline_seconds":28757}},
         "workouts":[{"id":"w","start":"2026-10-08T18:00:00Z","end":"2026-10-08T19:00:00Z",
          "strain":22,"calories_kcal":-2,"zone_minutes":[1,2,3,4,5,null]}]}
        """)
        let d = try #require(LiveMapper.bodyDays([try trend("2026-10-08")], body: .null, steps: [:], whoopRecords: [record]).first)
        #expect(d.burnedKcal == nil && d.dayComplete == false && d.spo2 == nil && d.skinTempC == nil && d.respRate == nil)
        #expect(d.sleepNeedHours == nil && d.sleepDebtHours == nil)
        #expect(d.whoopWorkouts?.first?.strain == nil && d.whoopWorkouts?.first?.kcal == nil && d.whoopWorkouts?.first?.zoneMinutes == nil)
    }

    @Test func nonFiniteValuesAndZoneLengthsAreRejected() throws {
        let record: JSONValue = .object([
            "date": .string("2026-10-08"),
            "cycle": .object(["calories_kcal": .number(.infinity)]),
            "recovery": .object(["spo2": .number(.nan), "skin_temp_celsius": .number(.infinity)]),
            "sleep": .object(["respiratory_rate": .number(.nan)]),
            "workouts": .array([.object(["id": .string("w"), "start": .string("2026-10-08T18:00:00Z"),
                "end": .string("2026-10-08T19:00:00Z"), "strain": .number(.infinity),
                "zone_minutes": .array((0..<7).map { .number(Double($0)) })])])
        ])
        let d = try #require(LiveMapper.bodyDays([try trend("2026-10-08")], body: .null, steps: [:], whoopRecords: [record]).first)
        #expect(d.burnedKcal == nil && d.spo2 == nil && d.skinTempC == nil && d.respRate == nil)
        #expect(d.whoopWorkouts?.first?.strain == nil && d.whoopWorkouts?.first?.zoneMinutes == nil)
    }

    @Test func oldJSONDecodesAndSampleStaysEmpty() throws {
        let data = Data("""
        {"day":"2026-10-08","date":0,"sleepHours":7,"bedtime":0,"wake":0,
         "deep":1,"rem":2,"light":4,"awake":0,"hrv":24.1,"rhr":80,"recovery":34,"strain":4.21,"steps":0}
        """.utf8)
        let d = try JSONDecoder().decode(BodyDay.self, from: data)
        #expect(d.burnedKcal == nil && d.whoopWorkouts == nil && d.sleepNeedHours == nil)
        let sample = AppStore(usesLiveData: false, persists: false)
        #expect(sample.body.days.allSatisfy { $0.burnedKcal == nil && $0.spo2 == nil && $0.skinTempC == nil && $0.whoopWorkouts == nil })
    }

    @Test func temperatureRequiresFivePriorReadingsWithinFourteenDays() throws {
        let model = BodyModel(liveMode: true)
        var days = (1...4).map { day("2026-10-0\($0)", temp: 32) }
        days += [day("2026-09-01", temp: 40), day("2026-10-06"), day("2026-10-08", temp: 32.4), day("2026-10-09", temp: 40)]
        model.setDays(days)
        #expect(model.skinTempDelta(on: "2026-10-08") == nil)
        days.append(day("2026-10-05", temp: 32)); model.setDays(days)
        #expect(abs(try #require(model.skinTempDelta(on: "2026-10-08")) - 0.4) < 0.00001)
        #expect(model.skinTempDelta(on: "2026-10-06") == nil)
    }

    @Test func matchingIsGreedyOneToOneAndUsesTorontoStartDay() {
        let store = AppStore(usesLiveData: true, persists: false)
        let start = LiveMapper.date("2026-10-08T18:00:00Z")!
        let w = WhoopWorkout(id: "w", start: start, end: start.addingTimeInterval(3600), sport: "Weightlifting")
        var d = day("2026-10-09"); d.whoopWorkouts = [w]; store.body.setDays([d])
        let strongest = Workout(name: "Full", start: start, end: w.end, exercises: [])
        let weaker = Workout(name: "Short", start: start.addingTimeInterval(1800), end: w.end, exercises: [])
        store.training.history = [weaker, strongest]
        #expect(store.whoopMatch(for: strongest)?.id == "w" && store.whoopMatch(for: weaker) == nil)
        #expect(store.unmatchedWhoopWorkouts(on: "2026-10-08").isEmpty)
        let near = Workout(name: "Near", start: start.addingTimeInterval(-1200), end: start.addingTimeInterval(-900), exercises: [])
        store.training.history = [near]
        #expect(store.whoopMatch(for: near)?.id == "w")
        let far = Workout(name: "Far", start: start.addingTimeInterval(-1201), end: start.addingTimeInterval(-900), exercises: [])
        store.training.history = [far]
        #expect(store.whoopMatch(for: far) == nil && store.unmatchedWhoopWorkouts(on: "2026-10-08").count == 1)
        let nextDay = Workout(name: "Other day", start: start.addingTimeInterval(86400), end: nil, exercises: [])
        #expect(store.whoopMatch(for: nextDay) == nil)
        let midnight = LiveMapper.date("2026-10-09 00:05")!
        d.whoopWorkouts = [WhoopWorkout(id: "midnight", start: midnight, end: midnight.addingTimeInterval(3600), sport: "Activity")]
        store.body.setDays([d])
        let priorDay = Workout(name: "Prior day", start: midnight.addingTimeInterval(-600), end: midnight.addingTimeInterval(1800), exercises: [])
        #expect(store.whoopMatch(for: priorDay) == nil)
    }

    @Test func overlapThresholdAndLargestOverlap() {
        let store = AppStore(usesLiveData: true, persists: false)
        let start = LiveMapper.date("2026-10-08 12:00")!
        let activity = WhoopWorkout(id: "long", start: start, end: start.addingTimeInterval(3600), sport: "Activity")
        var d = day("2026-10-08"); d.whoopWorkouts = [activity]; store.body.setDays([d])
        let ten = Workout(name: "Ten", start: start.addingTimeInterval(3000), end: activity.end, exercises: [])
        #expect(store.whoopMatch(for: ten)?.id == "long")
        let short = Workout(name: "Under ten", start: start.addingTimeInterval(3001), end: activity.end, exercises: [])
        #expect(store.whoopMatch(for: short) == nil)
        d.whoopWorkouts?.append(WhoopWorkout(id: "short", start: start.addingTimeInterval(3000),
            end: start.addingTimeInterval(3300), sport: "Activity"))
        store.body.setDays([d]); store.training.history = [ten]
        #expect(store.whoopMatch(for: ten)?.id == "long")
        #expect(store.unmatchedWhoopWorkouts(on: "2026-10-08").map(\.id) == ["short"])
    }

    @Test func openWorkoutUsesNow() {
        let store = AppStore(usesLiveData: true, persists: false)
        let now = store.clock.now
        let previous = LiveMapper.calendar.date(byAdding: .day, value: -1, to: now)!
        let start = LiveMapper.date(JSONValue.personDay(previous) + " 12:00")!
        var d = day(JSONValue.personDay(start))
        d.whoopWorkouts = [WhoopWorkout(id: "open", start: start, end: now, sport: "Activity")]
        store.body.setDays([d])
        let active = Workout(name: "Active", start: start.addingTimeInterval(1500), end: nil, exercises: [])
        store.training.active = active
        #expect(store.whoopMatch(for: active)?.id == "open")
    }

    @Test func coachUsesOnlyTodaysStoredNumbers() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var today = day(store.todayKey, temp: 32.4)
        today.burnedKcal = 1917.1; today.spo2 = 93.79; today.respRate = 13.71
        today.sleepNeedHours = 9; today.sleepDebtHours = 2
        let start = LiveMapper.date(store.todayKey + " 10:00")!
        today.whoopWorkouts = [WhoopWorkout(id: "coach", start: start, end: start.addingTimeInterval(3600),
            sport: "Weightlifting", strain: 13.45, kcal: 442, avgHR: 128, maxHR: 161)]
        let baseline = (1...5).map { day(store.clock.key(-$0), temp: 32) }
        store.body.setDays(baseline + [today])
        let summary = ToolRunner(store: store).todaySummary()
        #expect(summary["burned_kcal_so_far"] as? Int == 1917 && summary["body_day"] as? String == "today")
        #expect(summary["spo2_pct"] as? Double == 93.79 && summary["breathing_rate_per_min"] as? Double == 13.71)
        #expect(summary["skin_temp_delta_celsius"] as? Double == 0.4 && summary["sleep_debt_hours"] as? Double == 2)
        let sleep = try #require(summary["sleep_need_vs_slept_hours"] as? [String: Double])
        #expect(sleep["needed"] == 9 && sleep["slept"] == 7)
        let workouts = try #require(summary["whoop_workouts"] as? [[String: Any]])
        #expect(workouts.first?["sport"] as? String == "Weightlifting" && workouts.first?["minutes"] as? Double == 60)
        #expect(workouts.first?["strain"] as? Double == 13.45 && workouts.first?["kcal"] as? Double == 442)
        #expect(workouts.first?["avg_hr"] as? Int == 128 && workouts.first?["max_hr"] as? Int == 161)
        store.body.setDays(baseline)
        let stale = ToolRunner(store: store).todaySummary()
        // Today isn't scored yet: Coach still gets the latest night, labelled with its date, and no "so far".
        #expect(stale["burned_kcal_so_far"] == nil && stale["body_day"] as? String == store.clock.key(-1))
    }

    @Test func metricSeriesKeepsMissingAsNilAndEnergyAsIntake() {
        let store = AppStore(usesLiveData: true, persists: false)
        var today = day(store.todayKey); today.burnedKcal = 1917.1; today.spo2 = 93.79
        store.body.setDays([day(store.clock.key(-1)), today])
        let series = store.metricSeries(.burned, days: 3)
        // Missing days stay as nil points (never 0), like every other metric.
        #expect(series.count == 3 && series.compactMap(\.value) == [1917.1] && series.last?.partial == true)
        #expect(store.metricSeries(.spo2, days: 3).compactMap(\.value).count == 1)
        #expect(store.metricSeries(.respRate, days: 3).allSatisfy { $0.value == nil })
        #expect(store.metricSeries(.skinTemp, days: 3).allSatisfy { $0.value == nil })
        for name in ["calories burned", "burn", "energy out", "tdee"] { #expect(Metric(loose: name) == .burned) }
        for name in ["blood oxygen", "spo2", "oxygen"] { #expect(Metric(loose: name) == .spo2) }
        for name in ["respiratory rate", "breathing", "respRate"] { #expect(Metric(loose: name) == .respRate) }
        for name in ["skin temperature", "temperature", "skinTemp"] { #expect(Metric(loose: name) == .skinTemp) }
        #expect(Metric(loose: "energy") == .calories)
        #expect(Metric.skinTemp.format(0.4) == "+0.4°" && Metric.skinTemp.format(-0.4) == "-0.4°")
        #expect(Metric.burned.family == .body && Metric.calories.family == .food)
    }
}

@MainActor
struct WatchFallbackTests {
    private func day(_ key: DayKey) -> BodyDay {
        let date = LiveMapper.date(key)!
        return BodyDay(day: key, date: date, weight: nil, sleepHours: 7, bedtime: date, wake: date,
                       deep: 1, rem: 2, light: 4, awake: 0, hrv: 30, rhr: 60, recovery: 50, strain: 8, steps: 0)
    }

    @Test func whoopWinsAndTheWatchOnlyFillsGaps() {
        let store = AppStore(usesLiveData: true, persists: false)
        let key = store.clock.key(-1)
        let ten = LiveMapper.date(key + " 10:00")!, five = LiveMapper.date(key + " 17:00")!
        var d = day(key)
        d.whoopWorkouts = [WhoopWorkout(id: "w", start: ten, end: ten.addingTimeInterval(3600), sport: "Weightlifting", strain: 12)]
        store.body.setDays([d])
        store.healthSteps.setForTesting(watchWorkouts: [
            WhoopWorkout(id: "watch-a", start: ten.addingTimeInterval(120), end: ten.addingTimeInterval(3500), sport: "Strength", source: "Apple Watch"),
            WhoopWorkout(id: "watch-b", start: five, end: five.addingTimeInterval(1800), sport: "Running", kcal: 300, source: "Apple Watch"),
        ])
        let lift = Workout(name: "Upper A", start: ten, end: ten.addingTimeInterval(3600), exercises: [])
        let run = Workout(name: "Evening", start: five, end: five.addingTimeInterval(1800), exercises: [])
        store.training.history = [lift]
        #expect(store.trackedMatch(for: lift)?.id == "w")                    // WHOOP is the default
        #expect(store.unmatchedTrackedWorkouts(on: key).map(\.id) == ["watch-b"]) // the Watch copy of the lift isn't listed twice
        store.training.history = [lift, run]
        #expect(store.trackedMatch(for: run)?.id == "watch-b")               // WHOOP missed the run: the Watch fills in
        #expect(store.unmatchedTrackedWorkouts(on: key).isEmpty)
    }

    @Test func coachHearsWatchOnlyWorkoutsAndVO2Max() {
        let store = AppStore(usesLiveData: true, persists: false)
        let now = store.clock.now
        let start = LiveMapper.date(store.todayKey + " 06:00")!
        store.healthSteps.setForTesting(watchWorkouts: [
            WhoopWorkout(id: "watch-run", start: start, end: start.addingTimeInterval(1800), sport: "Running", kcal: 310.4,
                         avgHR: 150, maxHR: 171, source: "Apple Watch")], vo2Max: (now, 41.26))
        let summary = ToolRunner(store: store).todaySummary()
        let watch = summary["apple_watch_workouts_whoop_missed"] as? [[String: Any]]
        #expect(watch?.first?["sport"] as? String == "Running" && watch?.first?["kcal"] as? Int == 310)
        #expect((summary["vo2_max_apple_watch"] as? [String: Any])?["value"] as? Double == 41.3)
    }
}

struct VoiceTextTests {
    @Test func markdownIsCleanedForSpeech() {
        let s = VoiceText.speakable("## Today\n- **Protein:** 140 of 180 g\n- See [your plan](life://plan) → tomorrow\n1. `Upper A`")
        #expect(s == "Today\nProtein: 140 of 180 g\nSee your plan  to  tomorrow\nUpper A")
    }

    @Test func sentencesAreSpokenOnlyWhenComplete() {
        let t = "You slept 6.5 hours. Recovery is 34%"
        #expect(VoiceText.lastSentenceEnd(in: t, from: 0) == 20)            // "6.5" isn't a sentence end
        #expect(VoiceText.lastSentenceEnd(in: t, from: 20) == 20)           // the second sentence is still streaming
        #expect(VoiceText.lastSentenceEnd(in: "Done! Next? ", from: 0) == 11)
    }

    @Test func spokenYesNoToAProposal() {
        #expect(VoiceText.proposalAnswer("Yes.") == true)
        #expect(VoiceText.proposalAnswer("go ahead") == true)
        #expect(VoiceText.proposalAnswer("Not now") == false)
        #expect(VoiceText.proposalAnswer("yes but make it 150 grams") == nil)
    }
}
