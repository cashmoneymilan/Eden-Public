import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct PersonalDiaryTests {
    @Test func savedPreferencesStayLocal() throws {
        let memory = EdenMemory(url: nil)
        memory.apply(.add(MemoryItem(text: "I prefer morning workouts", kind: .preference, added: .now)))
        memory.apply(.add(MemoryItem(text: "I prefer quick meals", kind: .preference, added: .now)))
        #expect(memory.relevant(to: "Plan my workouts") == "- I prefer morning workouts")
        let id = try #require(memory.items.first?.id)
        memory.apply(.remove(id))
        #expect(memory.relevant(to: "Plan my workouts").isEmpty)
    }
    @Test func recoveryMustMatchNight() {
        let night: JSONValue = .object(["id":.string("night"),"end":.string("2026-10-08T18:00:00Z"),"nap":.bool(false)])
        let row: JSONValue = .object(["sleep_id":.string("night"),"score_state":.string("SCORED"),"score":.object(["recovery_score":.number(66)])])
        #expect(PersonalWhoop.matched([], [row]).isEmpty)
        #expect(PersonalWhoop.matched([night], [row]).values.first == 66)
    }
    @Test func filmQuestions() throws {
        let diary = AppStore(usesLiveData: false, persists: false, personalDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let sleep = Goal(title: "Sleep", kind: .number, target: GoalTarget(value: 7.5, unit: "h", metric: .sleep_h), startsOn: diary.todayKey)
        diary.care.goals = [sleep, Goal(title: "Reading", kind: .doIt, startsOn: diary.todayKey)]
        #expect(diary.diaryAnswer("Did I hit my sleep goal?")?.contains("need") == true)
        diary.healthNights[diary.todayKey] = 451.0 / 60
        #expect(diary.diaryAnswer("Did I hit my sleep goal?") == "You were 1 minute over your sleep goal last night.")
        #expect(diary.diaryAnswer("What am I putting off?")?.contains("Reading") == true)
        #expect(diary.diaryAnswer("What am I putting off?")?.contains("Sleep") == false)
        diary.healthNights[diary.todayKey] = 441.0 / 60
        #expect(diary.diaryAnswer("Did I hit my sleep goal?") == "You were 9 minutes under your sleep goal last night.")
    }
    @Test func overlappingSleep() {
        let day = Calendar.current.startOfDay(for: Date.now)
        let nights = AppStore.sleepHours([DateInterval(start: day, duration: 27060), DateInterval(start: day, duration: 7200)])
        #expect(Int(((nights.values.first ?? 0) * 60).rounded()) == 451)
    }
    @Test func separateWorkouts() {
        let t = Date.now
        let warmup = WhoopWorkout(id: "a", start: t, end: t.addingTimeInterval(600), sport: "Walking")
        let lift = WhoopWorkout(id: "b", start: t.addingTimeInterval(600), end: t.addingTimeInterval(3600), sport: "Strength")
        #expect(!AppStore.sameSession(warmup, lift))
        #expect(AppStore.sameSession(lift, lift))
    }
    @Test func providerConsent() throws {
        var c = ProviderConfig(service: .claude, model: "test", allowed: true)
        let input = ResponsesRequest.userMessage("Read this label", jpeg: Data([1,2,3]))
        let body = ResponsesRequest.body(model: c.model, input: [input])
        #expect(throws: URLError.self) { try PersonalProvider(c).payload(body) }
        c.images = true
        let payload = try PersonalProvider(c).payload(body)
        let result = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect((result["messages"] as? [[String:Any]])?.count == 1)
        #expect(c.endpoint?.host == "api.anthropic.com")
        c.service = .gemini
        #expect(c.endpoint?.host == "generativelanguage.googleapis.com")
        c.service = .custom
        c.base = "http://example.org"
        #expect(c.endpoint == nil)
    }
    @Test func offlineDiary() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let diary = AppStore(usesLiveData: false, personalDirectory: url)
        #expect(diary.live == nil && diary.body.days.isEmpty && diary.food.entries.isEmpty)
        let item = FoodItem(name: "Eggs", amount: "2", kcal: 144, protein: 14, carbs: 1, fat: 10, source: .library)
        let entry = diary.food.add(FoodEntry(day: diary.todayKey, meal: .breakfast, time: diary.now, items: [item]))
        diary.training.start(Routine(name: "Upper A", exercises: [.init(name: "Push-up", sets: 1, reps: 10)]), at: diary.now.addingTimeInterval(-600))
        diary.training.active?.exercises[0].sets[0].done = true
        diary.training.finish(at: diary.now)
        await diary.flushPersistence()
        let demo = AppStore(usesLiveData: false, persists: false)
        #expect(HealthExport.nutrition.samples(demo, version: 1).isEmpty)
        #expect(HealthExport.nutrition.samples(diary, version: 1).count == 4)
        #expect(HealthExport.weight.samples(diary, version: 1).isEmpty)
        #expect(!demo.food.entries.contains { $0.id == entry.id })
        let reopened = AppStore(usesLiveData: false, personalDirectory: url)
        #expect(reopened.food.entries.count == 1)
        #expect(reopened.food.entries.first?.items.first?.protein == 14)
        #expect(reopened.training.history.count == 1)
        #expect(reopened.body.days.isEmpty)
        reopened.food.remove(entry.id)
        await reopened.flushPersistence()
        let last = AppStore(usesLiveData: false, personalDirectory: url)
        #expect(last.food.entries.isEmpty && last.training.history.count == 1)
    }
}
