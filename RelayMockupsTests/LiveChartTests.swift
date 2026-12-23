import Foundation
import Testing
@testable import RelayMockups

@MainActor
private final class LiveChartTransport: ChatTransport {
    let label = "Local chart test"
    let model: String? = "fake-model"
    private(set) var calls = 0

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        calls += 1
        var turn = ResponseTurn()
        if calls.isMultiple(of: 2) {
            onDelta("Your protein chart is below.")
        } else {
            // Identical queries still represent two independently controllable blocks.
            for index in 0..<2 {
                let item: [String: Any] = [
                    "type": "function_call", "call_id": "chart-\(calls)-\(index)",
                    "name": "show_chart", "namespace": "life",
                    "arguments": #"{"metric":"protein","range_days":7,"compare":"target","highlight":"max"}"#
                ]
                turn.consume(.outputItemDone(itemType: "function_call", item: try JSONSerialization.data(withJSONObject: item)))
            }
        }
        turn.consume(.completed(responseId: "chart-test"))
        return turn
    }
}

@MainActor
struct LiveChartTests {
    private func store() -> AppStore {
        let store = AppStore(usesLiveData: false, persists: false)
        store.seed()
        return store
    }

    private func charts(_ engine: ChatEngine) -> [ChartSpec] {
        (engine.current?.messages.last?.blocks ?? []).compactMap {
            if case .chart(let spec) = $0 { return spec }
            return nil
        }
    }

    private func answer(_ engine: ChatEngine) async throws {
        engine.send("How has my protein been?")
        for _ in 0..<100 where engine.busy { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!engine.busy)
        #expect(engine.current?.messages.last?.status == .complete)
    }

    @Test func effectiveSpecPreservesOriginalQueryAndHighlight() {
        var original = ChartSpec(metric: .protein, days: 7, compare: .target, highlight: .max)
        original.controlID = UUID()
        let controls = ChartControls(days: 90, compare: .previous_period, metric: .carbs)
        let effective = original.effectiveSpec(overrides: controls)
        #expect(effective.metric == .carbs && effective.days == 90 && effective.compare == .previous_period)
        #expect(effective.highlight == .max && effective.controlID == original.controlID)
        #expect(original.metric == .protein && original.days == 7 && original.compare == .target)
        #expect(original.effectiveSpec(overrides: nil) == original)
        #expect(original.effectiveSpec(overrides: ChartControls(spec: original)) == original)
    }

    @Test func controlsAreLocalIndependentAndReversible() async throws {
        let store = store()
        let engine = ChatEngine(store: store, fileURL: nil)
        let transport = LiveChartTransport()
        engine.demoTransport = transport
        try await answer(engine)
        let specs = charts(engine)
        #expect(specs.count == 2)
        let first = try #require(specs.first)
        let second = try #require(specs.last)
        let firstID = try #require(first.controlID)
        let secondID = try #require(second.controlID)
        #expect(firstID != secondID)
        #expect(transport.calls == 2)
        let text = engine.current?.messages.last?.text
        let messages = engine.current?.messages.count
        let originalHistory = ChatEngine.historyInput(engine.current!.messages)

        for days in [7, 30, 90] {
            let controls = ChartControls(days: days, compare: .previous_period, metric: .carbs)
            #expect(engine.updateChartControls(controls, for: first))
            #expect(engine.chartControls(for: firstID) == controls)
            #expect(engine.chartControls(for: secondID) == nil)
        }
        await Task.yield()
        #expect(transport.calls == 2)
        #expect(!engine.busy && engine.current?.messages.count == messages)
        #expect(engine.current?.messages.last?.text == text)
        #expect(charts(engine) == specs)
        #expect(NSDictionary(dictionary: ["input": ChatEngine.historyInput(engine.current!.messages)])
            == NSDictionary(dictionary: ["input": originalHistory]))
        #expect(engine.updateChartControls(ChartControls(spec: first), for: first))
        #expect(engine.current?.messages.last?.chartControls == nil)
        #expect(engine.chartControls(for: firstID) == nil)
        #expect(transport.calls == 2)
    }

    @Test func rangesAndComparisonReadExactStoreWindows() {
        let store = store()
        for metric in Metric.allCases {
            for days in [7, 30, 90] {
                let data = ChartSeries(store: store, spec: ChartSpec(metric: metric, days: days, compare: .previous_period))
                #expect(data.current.count == days && data.previous.count == days)
                #expect(data.current.first?.day == store.clock.key(1 - days))
                #expect(data.current.last?.day == store.todayKey)
                #expect(data.previous.first?.day == store.clock.key(1 - 2 * days))
                #expect(data.previous.last?.day == store.clock.key(-days))
                #expect(Set(data.current.map(\.day)).isDisjoint(with: data.previous.map(\.day)))
                for point in data.current + data.previous {
                    let stored = store.metricValue(metric, on: point.day)
                    #expect(point.value == stored?.value)
                    #expect(point.partial == (stored?.partial ?? false))
                }
            }
        }
        let longFoodRange = ChartSeries(store: store, spec: ChartSpec(metric: .protein, days: 90))
        #expect(longFoodRange.current.first?.value == nil) // Missing history is not filled with zero or mock data.
        #expect(longFoodRange.previous.isEmpty)
    }

    @Test func summaryAndLegendRefreshAfterStoreChanges() {
        let store = store()
        store.food.entries = []
        func log(_ protein: Double, offset: Int) {
            let item = FoodItem(name: "Protein diary fixture", amount: "daily total", kcal: 1000,
                                protein: protein, carbs: 50, fat: 20, source: .library)
            store.food.add(FoodEntry(day: store.clock.key(offset), meal: .breakfast,
                                     time: store.clock.day(offset), items: [item]))
        }
        log(200, offset: -2)
        log(100, offset: -1)
        log(300, offset: 0) // Today's partial diary must not affect means or the floor count.
        log(120, offset: -8)
        let spec = ChartSpec(metric: .protein, days: 7, compare: .previous_period)
        let before = ChartSeries(store: store, spec: spec)
        #expect(before.stats.count == 2 && before.stats.mean == 150)
        #expect(before.summary == "avg 150 · floor met 1 of 2")
        #expect(before.previousStats.mean == 120)
        log(100, offset: -1)
        let after = ChartSeries(store: store, spec: spec)
        #expect(after.stats.mean == 200 && after.floorMet == 2)
        #expect(after.summary == "avg 200 · floor met 2 of 2")
        store.food.targets.proteinFloor = 210
        #expect(ChartSeries(store: store, spec: spec).floorMet == 0)
        let calories = ChartSeries(store: store, spec: ChartSpec(metric: .calories, days: 7))
        #expect(calories.stats.mean == 1500 && calories.stats.max?.value == 2000)
        #expect(calories.summary == "avg \(Fmt.n(1500)) · high \(Fmt.n(2000))")
        for (days, period) in [(7, "week"), (30, "month"), (90, "quarter")] {
            #expect(ChartSeries(store: store, spec: ChartSpec(metric: .protein, days: days)).compareLabel == "Compare with last \(period)")
        }
    }

    @Test func overridesPersistInChatsFileAndPinsRemainIndependent() async throws {
        let store = store()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("live-charts-\(UUID()).json")
        let engine = ChatEngine(store: store, fileURL: url)
        let transport = LiveChartTransport()
        engine.demoTransport = transport
        try await answer(engine)
        let chart = try #require(charts(engine).first)
        let id = try #require(chart.controlID)
        let controls = ChartControls(days: 90, compare: .previous_period, metric: .fat)
        #expect(engine.updateChartControls(controls, for: chart))
        engine.setPinned(chart, true)
        let pin = try #require(engine.pinned.first)
        let pinID = try #require(pin.controlID)
        #expect(pinID != id && engine.chartControls(for: pinID) == nil)
        let pinControls = ChartControls(days: 30, compare: .none, metric: .calories)
        #expect(engine.updateChartControls(pinControls, for: pin))

        try await engine.flushPersistence()
        let data = try Data(contentsOf: url)
        let file = try JSONDecoder.proto.decode(ChatEngine.File.self, from: data)
        #expect(file.threads.first?.messages.last?.chartControls?[id] == controls)
        let roundTrip = try JSONEncoder.proto.encode(file)
        try roundTrip.write(to: url)
        let reopened = ChatEngine(store: store, fileURL: url)
        #expect(reopened.current?.messages.last?.text == engine.current?.messages.last?.text)
        #expect(charts(reopened).first?.controlID == id)
        #expect(reopened.chartControls(for: id) == controls)
        #expect(reopened.chartControls(for: pinID) == pinControls)
        #expect(reopened.pinned.first?.controlID == pinID)
        #expect(transport.calls == 2)
    }

    @Test func oldChatsWithoutOverridesDecodeAndCanSaveControls() async throws {
        let store = store()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("legacy-live-charts-\(UUID()).json")
        let original = ChartSpec(metric: .sleep, days: 14, compare: .target)
        let message = ChatMessage(role: .assistant, text: "Original Coach words", blocks: [.chart(original)])
        let thread = ChatThread(title: "Sleep", created: store.now, updated: store.now, messages: [message])
        let legacy = ChatEngine.File(threads: [thread], currentID: thread.id, planBacking: [:], pinned: [original])
        let data = try JSONEncoder.proto.encode(legacy)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let messages = (object["threads"] as? [[String: Any]])?.first?["messages"] as? [[String: Any]]
        #expect(messages?.first?["chartControls"] == nil)
        #expect(object["pinnedChartControls"] == nil)
        try data.write(to: url)
        let engine = ChatEngine(store: store, fileURL: url)
        let restored = try #require(charts(engine).first)
        let id = try #require(restored.controlID)
        #expect(restored == original)
        #expect(engine.current?.messages.last?.chartControls == nil)
        #expect(engine.pinned.first?.controlID != nil)
        let overrides = ChartControls(days: 30, compare: .previous_period, metric: .hrv)
        #expect(engine.updateChartControls(overrides, for: restored))
        try await engine.flushPersistence()
        let reopened = ChatEngine(store: store, fileURL: url)
        #expect(reopened.chartControls(for: id) == overrides)
        #expect(reopened.current?.messages.last?.text == "Original Coach words")
    }

    @Test func updatesAddressTheirOriginalThreadAndRejectWrongFamily() async throws {
        let store = store()
        let engine = ChatEngine(store: store, fileURL: nil)
        let transport = LiveChartTransport()
        engine.demoTransport = transport
        try await answer(engine)
        let first = try #require(charts(engine).first)
        let firstID = try #require(first.controlID)
        engine.newThread()
        try await answer(engine)
        let second = try #require(charts(engine).first)
        let secondID = try #require(second.controlID)
        let controls = ChartControls(days: 30, compare: .previous_period, metric: .protein)
        #expect(engine.updateChartControls(controls, for: first))
        #expect(engine.chartControls(for: firstID) == controls)
        #expect(engine.chartControls(for: secondID) == nil)
        #expect(!engine.updateChartControls(ChartControls(days: 7, compare: .none, metric: .hrv), for: second))
        #expect(!engine.updateChartControls(ChartControls(days: 0, compare: .none, metric: .protein), for: second))
        #expect(transport.calls == 4)
    }
}
