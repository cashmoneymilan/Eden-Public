import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct ProactiveRulesTests {
    private func date(_ hour: Int, _ minute: Int = 0, offset: Int = 0) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: offset, to: Clock.date(fromKey: "2026-10-18")!)!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }
    private func store(_ hour: Int = 19, _ minute: Int = 0) -> AppStore {
        let now = date(hour, minute)
        let s = AppStore(usesLiveData: true, persists: false, clock: Clock(realNow: { now }))
        s.clock.pretend = .now
        return s
    }
    private func food(_ name: String, protein: Double = 30) -> FoodItem {
        FoodItem(name: name, amount: "1", kcal: 400, protein: protein, carbs: 40, fat: 10, source: .library)
    }
    private func log(_ s: AppStore, _ items: [FoodItem], offset: Int, hour: Int = 18, minute: Int = 0, meal: Meal = .dinner) {
        s.food.add(FoodEntry(day: s.clock.key(-offset), meal: meal,
                             time: s.clock.at(hour: hour, minute: minute, dayOffset: -offset), items: items))
    }
    private func night(_ s: AppStore, offset: Int, bed: Int = 23 * 60, wake: Int = 7 * 60, hrv: Double = 50) -> BodyDay {
        BodyDay(day: s.clock.key(-offset), date: s.clock.day(-offset), weight: nil, sleepHours: 7,
                bedtime: s.clock.at(hour: bed / 60, minute: bed % 60, dayOffset: -offset - 1),
                wake: s.clock.at(hour: wake / 60, minute: wake % 60, dayOffset: -offset),
                deep: 1, rem: 1, light: 5, awake: 0, hrv: hrv, rhr: 60, recovery: 70, strain: 5, steps: 1000)
    }

    @Test func usualPrefersSavedMealAndSharesMacrosWithWidget() throws {
        let s = store()
        let saved = [food("Saved dinner", protein: 42)], raw = [food("Other dinner", protein: 10)]
        s.food.savedMeals = [SavedMeal(name: "My dinner", items: saved)]
        for offset in 1...2 { log(s, saved, offset: offset, hour: 18) }
        for offset in 3...5 { log(s, raw, offset: offset, hour: 19) }
        log(s, raw, offset: 31, hour: 23)
        let usual = try #require(s.usualMeal(.dinner))
        #expect(usual.name == "My dinner" && usual.items == saved && usual.daysLogged == 2)
        #expect(usual.minute == 19 * 60 && usual.protein == 42)
        #expect(s.usual(.dinner)?.protein == usual.protein)
        #expect(WidgetBridge.usualMeal(s, now: s.now)?.meal.items == usual.items)
        #expect(WidgetBridge.snapshot(s).usualMealName == usual.name)
        s.food.targets.proteinFloor = 180
        #expect(NDPlanner.candidates(NDSnapshot(store: s), now: s.now).allSatisfy { !$0.id.hasSuffix(".protein") })
        s.food.savedMeals = []
        #expect(s.usualMeal(.dinner)?.items == raw)
    }

    @Test func usualNeedsRepeatedFoodAndThreeRecentDaysAndUsesMedian() {
        let s = store(), items = [food("Dinner")]
        #expect(s.usualMeal(.dinner) == nil)
        log(s, items, offset: 1, hour: 18)
        log(s, items, offset: 2, hour: 19)
        #expect(s.usualMeal(.dinner) == nil)
        log(s, items, offset: 3, hour: 22)
        log(s, items, offset: 4, hour: 19, minute: 30)
        #expect(s.usualMeal(.dinner)?.minute == 19 * 60 + 15)
        s.food.entries = []
        for offset in 1...4 { log(s, [food("Dinner \(offset)")], offset: offset) }
        #expect(s.usualMeal(.dinner) == nil)
    }

    @Test func sleepWrapsMidnightFallsBackAndDerivesLightsOut() {
        let s = store()
        #expect(SleepRhythm.circularMedian([23 * 60 + 50, 20]) == 5)
        s.body.setDays((0..<4).map { night(s, offset: $0, wake: 8 * 60) })
        #expect(s.sleepRhythm.bedtimeMinute == 22 * 60 + 45 && s.sleepRhythm.wakeMinute == 6 * 60 + 45)
        s.body.setDays((0..<6).map { night(s, offset: $0, bed: $0 < 3 ? 23 * 60 + 50 : 20, wake: 7 * 60 + 12) })
        #expect(s.sleepRhythm.bedtimeMinute == 5 && s.usualWakeMinutes == 7 * 60 + 12)
        #expect(s.plannedLightsOut == date(23, 10))
        s.body.plan.lightsOutEarlier[s.todayKey] = 15
        #expect(s.plannedLightsOut == date(22, 55) && s.windDown == date(22, 25))
        #expect(WidgetBridge.snapshot(s).lightsOutAt == s.plannedLightsOut)
        #expect(WidgetBridge.snapshot(s).windDownAt == s.windDown)
    }

    @Test func sleepUsesLastFourteenNightsWithSleepEvenWhenDaysAreMissing() {
        let s = store()
        let recent = (0..<14).map { night(s, offset: $0 * 2, wake: 8 * 60) }
        var missing = night(s, offset: 1, wake: 5 * 60)
        missing.sleepHours = 0
        let older = (30..<50).map { night(s, offset: $0, wake: 5 * 60) }
        s.body.setDays(recent + older + [missing, night(s, offset: -1, wake: 5 * 60)])
        #expect(s.sleepRhythm.wakeMinute == 8 * 60)
    }

    @Test func quietSettingsAndSwitchesControlEveryNudge() throws {
        let s = store(21)
        s.settings.quietStart = 22 * 60; s.settings.quietEnd = 7 * 60
        var input = NDSnapshot(store: s)
        input.missedMeals = [(.dinner, date(22, 30))]
        #expect(NDPlanner.plan(input, now: s.now).isEmpty)
        input.quietStart = 23 * 60
        #expect(NDPlanner.plan(input, now: s.now).map(\.kind) == [.missedDinner])
        input.nudges.remove(.missedMeal)
        #expect(NDPlanner.plan(input, now: s.now).isEmpty)
        input.saveProblem = true; input.recovery = 20; input.routine = "Upper"
        input.bedtimePattern = "Bedtime"; input.usualBedtime = date(23)
        for kind in NudgeKind.allCases {
            input.nudges = Set(NudgeKind.allCases).subtracting([kind])
            #expect(!NDPlanner.candidates(input, now: s.now).contains { $0.kind.setting == kind })
        }
        s.settings.edenEnabled = false
        let disabled = NDSnapshot(store: s)
        #expect(NDPlanner.plan(disabled, now: s.now).isEmpty)
        #expect(!CheckInReminderSnapshot(store: s).enabled)
        #expect(CareReminderSnapshot(store: s).enabled)
        let before = s.settings.nudges
        let change = try ActionRegistry(store: s).perform(.nudgeSettings([.save]))
        #expect(s.settings.nudges == [.save])
        change.undo()
        #expect(s.settings.nudges == before)
    }

    @Test func missedMealHasOneFourDayHabitAndNinetyMinuteDeadline() throws {
        let s = store(19, 30), items = [food("Dinner")]
        for offset in 1...3 { log(s, items, offset: offset) }
        #expect(!s.isMealMissed(.dinner, at: s.now, skipped: ""))
        log(s, items, offset: 4)
        #expect(!s.isMealMissed(.dinner, at: date(19, 29), skipped: ""))
        #expect(s.isMealMissed(.dinner, at: s.now, skipped: ""))
        #expect(LBMissedLogCard.missed(s, skipped: "") == .dinner)
        let key = "lb.skippedMeals", old = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        UserDefaults.standard.set("", forKey: key)
        #expect(OpenItems.compute(store: s, now: s.now).contains { $0.kind == .meal(.dinner) })
        #expect(NDSnapshot(store: s).missedMeals.first { $0.0 == .dinner }?.1 == s.now)
        #expect(!s.isMealMissed(.dinner, at: s.now, skipped: "\(s.todayKey):dinner"))
        log(s, items, offset: 0)
        #expect(!s.isMealMissed(.dinner, at: s.now, skipped: ""))
    }

    @Test func missedMealWithoutIdenticalFoodUsesWindowEndPlusNinetyMinutes() {
        let s = store()
        for offset in 1...4 { log(s, [food("Lunch \(offset)")], offset: offset, hour: 12, meal: .lunch) }
        #expect(s.usualMeal(.lunch) == nil)
        #expect(!s.isMealMissed(.lunch, at: date(16, 29), skipped: ""))
        #expect(s.isMealMissed(.lunch, at: date(16, 30), skipped: ""))
    }

    @Test func eveningUsesLayoutSetting() {
        let s = store(19)
        #expect(!s.brief.evening)
        s.todayLayout.setEveningStart(19 * 60)
        #expect(!s.isEvening(at: date(18, 59)) && s.isEvening(at: date(19)))
        #expect(s.brief.evening && s.care.eveningCheckInDue)
        #expect(OpenItems.compute(store: s, now: s.now).contains { $0.kind == .eveningCheckIn })
    }

    @Test func normalAgreesAcrossBriefLayoutAndWidgetExcludesTodayAndOldDays() throws {
        let s = store(9)
        var days = (1...7).map { night(s, offset: $0, hrv: $0 == 7 ? 80 : 40) }
        days += [night(s, offset: 0, hrv: 55), night(s, offset: 31, hrv: 1000)]
        s.body.setDays(days.sorted { $0.day < $1.day })
        let range = try #require(s.normalRange { $0.hrv })
        #expect(range.note(55) == "usual") // Outside ±10%, still inside one SD.
        #expect(WidgetBridge.snapshot(s).hrvNote == "usual")
        #expect(s.brief.paragraph.contains("inside your normal"))
        #expect(LTBrief(s, day: s.todayKey).line.contains("HRV in your normal"))
        #expect(s.isUnusual(.hrv) == false && s.isUnusual(.rhr) == false)
        s.body.setDays(Array(days.prefix(6)) + [night(s, offset: 0)])
        #expect(s.normalRange { $0.hrv } == nil)
        #expect(WidgetBridge.snapshot(s).hrvNote == nil)
        #expect(!LTBrief(s, day: s.todayKey).line.contains("HRV"))
    }

    @Test func tomorrowRemindersSurviveTodayActivityAndTicks() {
        var checkIn = CheckInReminderSnapshot(enabled: true, titles: ["Lunch?"], lastActive: date(12))
        checkIn.timing.eveningEnabled = false
        let plan = CheckInReminders.plan(checkIn, now: date(12))
        #expect(plan.count == 1 && plan.first?.id == "ci.2026-10-19.midday")
        let supplement = Supplement(id: "test", name: "Test", dose: "1", timing: "Evening", aliases: [])
        let dose = SupplementDose(supplementID: "test", day: "2026-10-18", time: date(10), dose: "1")
        let care = CareReminderSnapshot(enabled: true, supplements: [supplement], supplementDoses: [dose], supplementNudges: ["test": 18 * 60])
        let reminders = CareReminders.plan(care, now: date(12))
        #expect(reminders.count == 1 && reminders.first?.fireDate == date(18, offset: 1))
        #expect(reminders.first?.id == "care.supps.2026-10-19.1080")
    }

    @Test func trustedCaptureAndChatStayPendingWhenAutoSaveIsOff() throws {
        let s = store(), items = [food("Dinner")]
        s.settings.autoSave = false; s.settings.countdown = 0
        s.food.trust[items.trustKey] = FoodModel.trustThreshold
        s.capture.present(CaptureDraft(heard: "Dinner", meal: .dinner, mealTime: s.now, foods: items))
        #expect(s.capture.draft?.foods == items && s.capture.countdownLeft == nil)
        #expect(s.food.entries.isEmpty)
        let parsed = Matcher.parse("2 eggs", supplements: s.care.supplements)
        let foods = parsed.foods.map { FoodItem($0.food, qty: $0.qty) }
        s.food.trust[foods.trustKey] = FoodModel.trustThreshold
        s.chat.send("2 eggs")
        let proposals = (s.chat.current?.messages ?? []).flatMap(\.blocks).compactMap(\.proposal)
        let proposal = try #require(proposals.last)
        #expect(!proposal.autoSave && s.food.entries.isEmpty)
        s.settings.autoSave = true
        s.capture.present(CaptureDraft(heard: "Dinner", meal: .dinner, mealTime: s.now, foods: items))
        #expect(s.food.entries.count == 1)
    }

    @Test func disablingAutoSaveDuringCountdownKeepsBothDraftsPending() async throws {
        let s = store()
        let parsed = Matcher.parse("2 eggs", supplements: s.care.supplements)
        let foods = parsed.foods.map { FoodItem($0.food, qty: $0.qty) }
        #expect(!foods.isEmpty)
        s.food.trust[foods.trustKey] = FoodModel.trustThreshold
        s.settings.countdown = 1
        s.chat.send("2 eggs")
        s.capture.present(CaptureDraft(heard: "2 eggs", meal: .dinner, mealTime: s.now, foods: foods))
        #expect(s.capture.countdownLeft != nil && !s.chat.autoSaveDeadline.isEmpty)
        s.settings.autoSave = false
        try await Task.sleep(for: .milliseconds(1200))
        #expect(s.food.entries.isEmpty && s.capture.draft != nil)
        #expect(s.capture.countdownLeft == nil && s.chat.autoSaveDeadline.isEmpty)
        let proposals = (s.chat.current?.messages ?? []).flatMap(\.blocks).compactMap(\.proposal)
        let proposal = try #require(proposals.last)
        #expect(proposal.status == .pending && !proposal.autoSave)
    }

    @Test func widgetUsualAndSupplementTapsDoNotIncreaseApprovals() async throws {
        let s = store(), items = [food("Dinner")]
        for offset in 1...3 { log(s, items, offset: offset) }
        let before = s.food.trust
        let bridge = WidgetBridge()
        bridge.attach(s)
        let result = await bridge.perform(.usualMeal)
        #expect(result.hasPrefix("Logged"))
        let entry = try #require(s.food.entries(on: s.todayKey, meal: .dinner).first)
        #expect(entry.key == items.trustKey && s.food.trust == before)
        let supplement = Supplement(id: "test", name: "Test", dose: "1", timing: "Morning", aliases: [])
        s.care.supplements = [supplement]
        _ = await bridge.tickSupplement("test")
        #expect(s.care.taken("test", on: s.todayKey) != nil && s.food.trust == before)
        s.care.doses = []
        _ = await bridge.perform(.supplements)
        #expect(s.care.taken("test", on: s.todayKey) != nil && s.food.trust == before)
    }

    @Test func switchesPersistAndEmptyNudgesStayEmpty() throws {
        let defaults = try #require(UserDefaults(suiteName: "ProactiveRules.\(UUID())"))
        let settings = SettingsModel(defaults: defaults)
        #expect(settings.autoSave && settings.nudges == Set(NudgeKind.allCases))
        settings.autoSave = false; settings.nudges = []
        let restored = SettingsModel(defaults: defaults)
        #expect(!restored.autoSave && restored.nudges.isEmpty)
    }

    @Test func memoryKeepsWholeItemsInPriorityAndNewestOrder() {
        let memory = EdenMemory(url: nil)
        let oldHealth = MemoryItem(text: "Older health", kind: .health, added: date(9))
        let health = MemoryItem(text: "Newer health", kind: .health, added: date(10))
        let goal = MemoryItem(text: "Goal", kind: .goal, added: date(11))
        let schedule = MemoryItem(text: "Schedule", kind: .schedule, added: date(12))
        let preference = MemoryItem(text: "Preference", kind: .preference, added: date(13))
        let other = MemoryItem(text: "Other", kind: .other, added: date(14))
        memory.restore([other, goal, preference, oldHealth, schedule, health])
        #expect(memory.included(budget: 2000) == [health, oldHealth, goal, schedule, preference, other])
        let full = memory.prompt(budget: 2000)
        let budget = full.count - "\n- Other: Other".count
        #expect(memory.readCount(budget: budget) == 5)
        #expect(memory.prompt(budget: budget).count == budget)
        #expect(memory.included(budget: 0).isEmpty && memory.prompt(budget: 50).isEmpty)
        #expect(!memory.prompt(budget: budget - 1).contains("Preference"))
    }
}
