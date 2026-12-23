import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor
struct BlockCatalogTests {
    private func store() -> AppStore { let s = AppStore(); s.seed(); return s }
    private func object(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }
    private func chart(_ metric: String = "sleep") -> [String: Any] {
        ["metric": metric, "range_days": 30, "compare": "target", "highlight": "latest"]
    }
    @Test func generatedSpecsAndPromptMatchCatalog() throws {
        let names = EngineTools.showNames
        #expect(names == BlockCatalog.names)
        let generated = EngineTools.specs.filter { names.contains($0.name) }
        #expect(generated.count == BlockCatalog.entries.count)
        for entry in BlockCatalog.entries {
            let spec = try #require(generated.first { $0.name == entry.name })
            #expect(spec.parametersJSON == entry.toolSpec.parametersJSON)
            #expect(spec.description == entry.purpose)
            #expect(BlockCatalog.prompt.contains(entry.name + ": " + entry.purpose))
        }
    }
    @Test func everyExampleValidatesAndRoundTrips() throws {
        let runner = ToolRunner(store: store())
        for entry in BlockCatalog.entries {
            let spec = try BlockCatalog.validate(name: entry.name, args: entry.example, runner: runner).get()
            #expect(try JSONDecoder().decode(BlockSpec.self, from: JSONEncoder().encode(spec)) == spec)
            let outcome = runner.run(name: entry.name, arguments: ToolRunner.json(entry.example))
            #expect(outcome.ok && outcome.blocks == [spec])
        }
    }
    @Test func invalidArgumentsHaveStructuredErrorsAndNoBlock() {
        let runner = ToolRunner(store: store())
        var unknown = chart("moon")
        unknown["range_days"] = 91
        unknown["compare"] = true
        unknown.removeValue(forKey: "highlight")
        let result = BlockCatalog.validate(name: "show_chart", args: unknown, runner: runner)
        guard case .failure(let failure) = result else { Issue.record("Invalid spec escaped"); return }
        #expect(Set(failure.errors.map(\.code)) == ["unknown_metric", "out_of_range", "wrong_type", "missing_field"])
        #expect(failure.errors.first { $0.field == "metric" }?.allowed == Metric.allCases.map(\.rawValue))
        for value: Any in [0, 91, 2.5, "30", true] {
            var a = chart(); a["range_days"] = value
            let output = runner.run(name: "show_chart", arguments: ToolRunner.json(a))
            #expect(!output.ok && output.blocks.isEmpty)
        }
        for days in [1, 90] {
            var a = chart(); a["range_days"] = days
            let result = runner.run(name: "show_chart", arguments: ToolRunner.json(a))
            #expect(result.blocks == [.chart(ChartSpec(metric: .sleep, days: days, compare: .target))])
        }
        let bad = runner.run(name: "show_calendar", arguments: #"{"metric":"sleep","threshold":true,"comparison":">","days":27}"#)
        #expect(!bad.ok && bad.blocks.isEmpty)
    }
    @Test func unsupportedPicturesOfferClosestBlock() {
        let runner = ToolRunner(store: store())
        for (kind, name) in [("heatmap", "show_calendar"), ("pie", "show_metric_row"), ("scatter", "show_table")] {
            let out = runner.run(name: "show_" + kind, arguments: "{}")
            #expect(!out.ok && out.blocks.isEmpty)
            #expect(object(out.output)["closest_supported"] as? String == name)
            var args = BlockCatalog.entries.first { $0.name == name }!.example
            args["requested_kind"] = kind
            let supported = runner.run(name: name, arguments: ToolRunner.json(args))
            #expect(supported.ok && supported.blocks.count == 1)
            #expect((object(supported.output)["limitation"] as? String)?.contains("Life can't draw a " + kind) == true)
        }
    }
    private func run(_ rounds: [[(String, [String: Any])]]) async -> (AppStore, ChatEngine, DemoTransport) {
        let s = store()
        let engine = ChatEngine(store: s, fileURL: nil)
        let demo = DemoTransport(script: .init(rounds: rounds, reply: "Here is what Life can show."))
        engine.demoTransport = demo
        engine.send("Show my sleep")
        while engine.busy { try? await Task.sleep(for: .milliseconds(10)) }
        return (s, engine, demo)
    }
    @Test func oneCorrectionCanRender() async throws {
        let (s, engine, demo) = await run([[ ("show_chart", chart("moon")) ], [ ("show_chart", chart()) ]])
        defer { withExtendedLifetime(s) {} }
        let reply = try #require(engine.current?.messages.last)
        #expect(reply.blocks == [.chart(ChartSpec(metric: .sleep, days: 30, compare: .target))])
        let input = demo.requests[1]["input"] as? [[String: Any]] ?? []
        let output = try #require(input.last { $0["type"] as? String == "function_call_output" }?["output"] as? String)
        #expect(object(output)["ok"] as? Bool == false)
        #expect((object(output)["error"] as? String)?.contains("Allowed:") == true)
        let render = ImageRenderer(content: BlockView(block: reply.blocks[0]).environment(s).frame(width: 350))
        #expect(render.uiImage != nil)
    }
    @Test func twoFailuresStayTextEvenIfModelTriesAgain() async throws {
        let (s, engine, demo) = await run([[ ("show_chart", chart("moon")) ], [ ("show_chart", chart("stars")) ], [ ("show_chart", chart()) ]])
        defer { withExtendedLifetime(s) {} }
        #expect(engine.current?.messages.last?.blocks.isEmpty == true)
        #expect(engine.current?.messages.last?.text.isEmpty == false)
        let input = demo.requests[2]["input"] as? [[String: Any]] ?? []
        let output = try #require(input.last { $0["type"] as? String == "function_call_output" }?["output"] as? String)
        #expect(object(output)["errors"] == nil)
        #expect((object(output)["error"] as? String)?.contains("text only") == true)
    }
    @Test func calendarCountsKnownStoreAndMissingDays() throws {
        let s = store()
        s.food.entries = []
        let spec = CalendarSpec(metric: .protein, threshold: 180, comparison: .atLeast, days: 30)
        let empty = CalendarData(store: s, spec: spec)
        #expect(empty.hits == 0 && empty.observed == 0 && empty.days.count == 30)
        let template = try #require(s.body.today)
        s.body.setDays((0..<30).map { offset in
            var day = template
            day.day = s.clock.key(-offset)
            day.date = s.clock.day(-offset)
            day.sleepHours = offset < 18 ? 7.5 : 6
            return day
        })
        let sleep = CalendarSpec(metric: .sleep, threshold: 7.5, comparison: .atLeast, days: 30)
        let data = CalendarData(store: s, spec: sleep)
        #expect(data.hits == 18 && data.observed == 30)
        #expect(data.summary == "18 of 30 nights")
        let under = CalendarData(store: s, spec: CalendarSpec(metric: .sleep, threshold: 6, comparison: .atMost, days: 30))
        #expect(under.hits == 12)
        let longer = CalendarData(store: s, spec: CalendarSpec(metric: .sleep, threshold: 7.5, comparison: .atLeast, days: 90))
        #expect(longer.hits == 18 && longer.observed == 30 && longer.days.filter { $0.hit == nil }.count == 60)
        #expect(CalendarSpec.Comparison.atLeast.matches(7.5, threshold: 7.5))
        #expect(CalendarSpec.Comparison.atMost.matches(7.5, threshold: 7.5))
        let renderer = ImageRenderer(content: CalendarBlock(spec: sleep).environment(s).frame(width: 350))
        #expect(renderer.uiImage != nil)
    }
}
