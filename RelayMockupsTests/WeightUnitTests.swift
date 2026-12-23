import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor
struct WeightUnitTests {
    private func settings(locale: Locale = Locale(identifier: "en_US")) -> SettingsModel {
        SettingsModel(defaults: UserDefaults(suiteName: "units-tests-" + UUID().uuidString)!, locale: locale)
    }

    @Test func conversionsFormattingAndPlateRounding() {
        #expect(WeightUnit.lb.show(182.4) == "182.4 lb")
        #expect(WeightUnit.kg.show(182.4) == "82.7 kg")
        #expect(abs(WeightUnit.kg.toPounds(82.5) - 181.88136) < 0.0001)
        #expect(abs(WeightUnit.kg.value(WeightUnit.kg.toPounds(82.5)) - 82.5) < 0.000001)
        #expect(WeightUnit.lb.round(forBarbell: 183) == 185)
        #expect(abs(WeightUnit.kg.value(WeightUnit.kg.round(forBarbell: 182.4)) - 82.5) < 0.000001)
        #expect(WeightUnit.kg.plateStep(isLower: false) == 2.5)
        #expect(WeightUnit.kg.plateStep(isLower: true) == 5)
    }

    @Test func inputStoresPoundsAndExplicitUnitWins() throws {
        let prefs = settings(); prefs.weightUnit = .kg
        let store = AppStore(usesLiveData: true, persists: false, settings: prefs)
        for text in ["82.5", "weighed 82.5", "82.5 kg"] {
            let pounds = try #require(Matcher.parse(text, weightUnit: store.weightUnit).weight)
            _ = try store.chat.registry.perform(.weighIn(pounds), source: .you)
            #expect(abs(try #require(store.body.weighIns.last?.weight) - 181.88136) < 0.0001)
        }
        #expect(Matcher.parse("182 lb", weightUnit: .kg).weight == 182)
        #expect(Matcher.parse("weighed 182 pounds", weightUnit: .kg).weight == 182)
        #expect(abs(try #require(Matcher.parse("weighed 82 kg", weightUnit: .lb).weight) - WeightUnit.kg.toPounds(82)) < 0.000001)
        #expect(WeightUnit.kg.parse("nan") == nil)
        #expect(WeightUnit.kg.parse("-82") == nil)
        #expect(WeightUnit.kg.parse("82 stones") == nil)
    }

    @Test func spokenAndTypedSetsConvertOnce() throws {
        for text in ["80 kg x 5", "5 reps at 80 kg", "80 x 5"] {
            let set = try #require(Matcher.parse(text, weightUnit: .kg).sets.first)
            #expect(abs(try #require(set.weight) - WeightUnit.kg.toPounds(80)) < 0.000001)
            #expect(set.reps == 5)
        }
        let set = WorkoutSet(weight: 185, reps: 5)
        let typed = try #require(SetInput(weight: "80", unit: .kg).values(for: set, suggestion: nil))
        #expect(abs(try #require(typed.weight) - WeightUnit.kg.toPounds(80)) < 0.000001)
        #expect(SetInput(weight: "182 lb", unit: .kg).values(for: set, suggestion: nil)?.weight == 182)
        #expect(SetInput(unit: .kg).values(for: set, suggestion: nil)?.weight == 185)
        let food = Matcher.parse("200 grams of chicken", weightUnit: .kg)
        #expect(food.foods.first?.qty == Matcher.parse("200 grams of chicken", weightUnit: .lb).foods.first?.qty)
    }

    @Test func kilogramNextSetsAndPRCaptions() throws {
        let weight = WeightUnit.kg.toPounds(80)
        let set = WorkoutSet(weight: weight, reps: 8, done: true)
        let training = TrainingModel()
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let history = Workout(name: "Upper A", start: start, end: start.addingTimeInterval(60),
            exercises: [WorkoutExercise(name: "Bench Press", sets: [set, set, set])])
        for lower in [false, true] {
            let next = try #require(Progression.suggest(exercise: "Bench Press", setIndex: 0,
                template: .init(name: "Bench Press", sets: 3, reps: 8, weight: weight), history: [history],
                recovery: 80, isLower: lower, weightUnit: .kg))
            #expect(abs(WeightUnit.kg.value(try #require(next.weight)) - (lower ? 85 : 82.5)) < 0.000001)
            #expect(next.reason.contains(lower ? "5 kg" : "2.5 kg"))
        }
        #expect(SetRecord.reps(weight: weight, count: 9).label(unit: .kg) == "reps at 80 kg")
        #expect(SetRecord.estimatedOneRM(weight).label(unit: .kg) == "est. 1RM 80 kg")
        training.history = [history]
        var newer = history; newer.id = UUID(); newer.start = start.addingTimeInterval(3600)
        newer.exercises[0].sets = [WorkoutSet(weight: WeightUnit.kg.toPounds(82.5), reps: 8, done: true)]
        let summary = WorkoutSummary.make(newer, training: training, weightUnit: .kg)
        #expect(summary.bests.contains { $0.value.contains("82.5 kg") })
    }

    @Test func localeFallbackPersistenceAndAccountParsing() throws {
        #expect(settings(locale: Locale(identifier: "fr_FR")).weightUnit == .kg)
        #expect(settings(locale: Locale(identifier: "en_US")).weightUnit == .lb)
        let defaults = UserDefaults(suiteName: "units-persistence-" + UUID().uuidString)!
        let first = SettingsModel(defaults: defaults, locale: Locale(identifier: "en_US"))
        first.weightUnit = .kg
        #expect(SettingsModel(defaults: defaults, locale: Locale(identifier: "en_US")).weightUnit == .kg)
        let kg = PersonAccount(.object(["id": .string("p"), "units": .string("kg")]))
        #expect(kg.units == .kg)
        #expect(PersonAccount(.object(["id": .string("p")])).units == .lb)
        #expect(PersonAccount(.object(["units": .string("unknown")])).units == .lb)
    }

    @Test func widgetsCarryUnitsKeepPoundsAndDecodeOldSnapshots() throws {
        let prefs = settings(); prefs.weightUnit = .kg
        let store = AppStore(usesLiveData: false, persists: false, settings: prefs)
        let snapshot = WidgetBridge.snapshot(store)
        #expect(snapshot.weightUnit == "kg")
        #expect(snapshot.lastWeight == store.body.weights.last?.value)
        #expect(snapshot.weightText(182.4) == "82.7 kg")
        #expect(snapshot.weightTrendText(-2.2046226218) == "−1.0 kg a week")
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(EdenSnapshot.self, from: data).weightUnit == "kg")
        var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "weightUnit")
        let decoded = try JSONDecoder().decode(EdenSnapshot.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(decoded.weightText(182.4) == "182.4 lb")
        let numbers = MetricWidgetView(snapshot: snapshot, metric: .weight).numbers(snapshot)
        #expect(numbers.1 == "kg")
        // Exercise the weight view's render path in addition to checking its display strings.
        let workout = Workout(name: "Upper A", start: store.now, exercises: [
            WorkoutExercise(name: "Bench Press", sets: [WorkoutSet(weight: 185, reps: 8)])
        ])
        #expect(WidgetBridge.activityState(store, workout: workout).nextLine?.contains("kg") == true)
        let rendered = ImageRenderer(content: WeightWidgetView(snapshot: snapshot).frame(width: 340, height: 160))
        #expect(rendered.uiImage != nil)
    }

    @Test func toolsPreservePoundFieldsAndProvideDisplayEvidence() throws {
        let prefs = settings(); prefs.weightUnit = .kg
        let store = AppStore(usesLiveData: false, persists: false, settings: prefs)
        let runner = ToolRunner(store: store)
        let fields = runner.weightDisplays(["weight_lb": 182.4, "volume_lb": 1000.0])
        #expect(fields["weight_lb"] as? Double == 182.4)
        #expect(fields["weight_display"] as? String == "82.7 kg")
        #expect(fields["volume_display"] as? String == "453.6 kg")
        #expect(ChatEngine.compactInstructions(store: store).contains("The person uses kilograms; give weights in kg"))
        #expect(ChatEngine.instructions(store: store, context: nil).contains("The person uses kilograms; give weights in kg"))
    }
    @Test func goalInputAndPresentationKeepPoundStorage() throws {
        let prefs = settings(); prefs.weightUnit = .kg
        let store = AppStore(usesLiveData: true, persists: false, settings: prefs)
        let result = try ToolRunner(store: store).proposeGoal([
            "action": "add", "kind": "by_date", "title": "Target weight", "value": 80.0,
            "start_value": 85.0, "unit": "kg", "metric": "weight_lb", "deadline": "2099-01-01"
        ])
        let proposal = try #require(result.blocks.first?.proposal)
        guard case .goal(let change) = proposal.payload else { Issue.record("Expected a goal"); return }
        let target = try #require(change.goal.target)
        #expect(target.unit == "lb")
        #expect(abs(target.value - WeightUnit.kg.toPounds(80)) < 0.000001)
        #expect(abs(try #require(target.startValue) - WeightUnit.kg.toPounds(85)) < 0.000001)
        #expect(proposal.rows.first?.new.contains("80.0 kg") == true)
        let food = try ToolRunner(store: store).proposeGoal([
            "action": "add", "kind": "number", "title": "Vegetables", "value": 0.5,
            "unit": "kg", "metric": "manual"
        ])
        guard case .goal(let foodChange) = food.blocks.first?.proposal?.payload else { Issue.record("Expected a food goal"); return }
        #expect(foodChange.goal.target?.unit == "kg")
        #expect(foodChange.goal.target?.value == 0.5)
    }

    @Test func accountPreferenceWinsAndPatchesOnlyUnits() async throws {
        let transport = UnitsTransport()
        let directory = FileManager.default.temporaryDirectory.appending(path: "units-account-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let live = LiveStore(transport: transport, vault: UnitsVault(), connectivity: nil,
            cacheDirectory: directory, legacyCacheFile: nil, observeLifecycle: false)
        let prefs = settings(); prefs.weightUnit = .kg
        let store = AppStore(usesLiveData: true, persists: false, liveStore: live, settings: prefs)
        await live.syncAccount()
        #expect(store.weightUnit == .lb)
        try await live.updateUnits(.kg)
        #expect(live.me?.units == .kg)
        #expect(store.weightUnit == .kg)
        let patch = try #require(await transport.requests.first { $0.httpMethod == "PATCH" })
        #expect(patch.url?.path == "/api/me")
        let body = try JSONDecoder().decode(JSONValue.self, from: #require(patch.httpBody))
        #expect(body == .object(["units": .string("kg")]))
    }

}

private actor UnitsTransport: HTTPTransport {
    var requests: [URLRequest] = []
    var unit = "lb"
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if request.httpMethod == "PATCH", let body = request.httpBody {
            unit = try JSONDecoder().decode(JSONValue.self, from: body)["units"].string
        }
        let account = JSONValue.object(["id": .string("units-test"), "units": .string(unit),
                                       "time_zone": .string(TimeZone.current.identifier)])
        return (try JSONEncoder().encode(account), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct UnitsVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "units-test", csrf: "csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
