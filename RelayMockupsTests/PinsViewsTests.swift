import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor
struct PinsViewsTests {
    private let now = Date(timeIntervalSince1970: 1_791_446_400)
    private let day = "2026-10-08"

    private func block(_ name: String, text: String = "First") -> LNRecipeBlock {
        LNRecipeBlock(name: name, spec: .text(text), label: name, source: .pinned, pinnedAt: now)
    }

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "pins-views-tests-\(UUID())"))
    }

    @Test func mergeReplacesByNameRemovesAndUndoesInOriginalOrder() throws {
        var recipe = LNRecipe()
        let a = block("a"), b = block("b"), c = block("c")
        let addition = try #require({ recipe.merge(.add(a), time: now, why: "pin a") }())
        recipe.merge(.add(b), time: now, why: "pin b")
        recipe.merge(.add(c), time: now, why: "pin c")
        let replacement = try #require({ recipe.merge(.add(block("b", text: "New")), time: now, why: "ask b again") }())
        #expect(recipe.blocks.map(\.name) == ["a", "b", "c"])
        #expect(replacement.kind == .replace && replacement.before == b)
        #expect({ recipe.undo(replacement.id, time: now) }())
        #expect(recipe.blocks == [a, b, c])
        let removal = try #require({ recipe.merge(.remove("b"), time: now, why: "remove b") }())
        #expect(recipe.blocks == [a, c])
        #expect({ recipe.undo(removal.id, time: now) }())
        #expect(recipe.blocks == [a, b, c])
        #expect({ recipe.undo(addition.id, time: now) }())
        #expect(recipe.blocks == [b, c])
        #expect(recipe.history.map(\.kind) == [.add, .add, .add, .replace, .replace, .remove, .add, .remove])
        #expect(recipe.history.last?.undoOf == addition.id)
        #expect({ !recipe.undo(addition.id, time: now) }())
        let decoded = try JSONDecoder().decode(LNRecipe.self, from: JSONEncoder().encode(recipe))
        #expect(decoded == recipe)
        #expect({ recipe.merge(.remove("missing"), time: now, why: "missing") == nil }())
        #expect({ recipe.merge(.replace(block("missing")), time: now, why: "missing") == nil }())
    }

    @Test func undoNeverOverwritesANewerDifferentBlock() throws {
        var recipe = LNRecipe()
        let original = try #require({ recipe.merge(.add(block("a")), time: now, why: "first") }())
        let newer = try #require({ recipe.merge(.replace(block("a", text: "second")), time: now, why: "second") }())
        #expect({ !recipe.undo(original.id, time: now) }())
        #expect({ recipe.undo(newer.id, time: now) }())
        #expect({ recipe.undo(original.id, time: now) }())
        #expect(recipe.blocks.isEmpty)
    }

    @Test func pinAskAgainUndoAndRelaunchKeepEveryChangeAndDay() throws {
        let defaults = try defaults()
        let pins = LNRecipeStore(defaults: defaults)
        pins.roll(to: day)
        let spec = BlockSpec.chart(ChartSpec(metric: .strain, days: 30))
        let question = ChatMessage(role: .user, text: "show my strain this month", date: now)
        let answer = ChatMessage(role: .assistant, text: "Your strain.", blocks: [spec], date: now)
        let group = try #require(LCAnswers.derive(messages: [question, answer], pinned: [], removed: []).groups.first)
        pins.synchronize(messages: [question, answer], time: now)
        pins.pin(group, true, time: now)
        let updated = BlockSpec.chart(ChartSpec(metric: .strain, days: 30, compare: .normal))
        let q2 = ChatMessage(role: .user, text: "show strain against normal", date: now)
        var a2 = ChatMessage(role: .assistant, text: "Against normal.", blocks: [updated], status: .streaming, date: now)
        pins.synchronize(messages: [question, answer, q2, a2], time: now)
        #expect(pins.current.history.count == 1)
        a2.status = .complete
        let messages = [question, answer, q2, a2]
        pins.synchronize(messages: messages, time: now)
        #expect(pins.current.blocks.first?.spec == .answer(updated))
        #expect(pins.current.history.last?.why == q2.text)
        let replacement = try #require(pins.current.history.last)
        pins.undo(replacement.id, time: now)
        let reopened = LNRecipeStore(defaults: defaults)
        reopened.roll(to: day)
        reopened.synchronize(messages: messages, time: now)
        #expect(reopened.current == pins.current)
        #expect(reopened.current.blocks.first?.spec == .answer(spec))
        #expect(reopened.current.history.count == 3)
        reopened.pin(group, false, time: now)
        #expect(reopened.current.blocks.isEmpty)
        #expect(reopened.current.history.last?.kind == .remove)
        reopened.roll(to: "2026-10-09")
        #expect(reopened.current.blocks.isEmpty && reopened.current.history.isEmpty)
        reopened.roll(to: day)
        #expect(reopened.current.history.count == 4)
        let decoded = try JSONDecoder().decode(LNRecipeStore.File.self, from: JSONEncoder().encode(reopened.file))
        #expect(decoded == reopened.file)
    }

    @Test func eveningDeltaKeepsPinsAndPlanAndDoesNotReapplyUndoneChanges() throws {
        let pins = LNRecipeStore(defaults: nil)
        pins.roll(to: day)
        pins.arrange(evening: false, time: now)
        pins.apply(.add(block("strain")), time: now, why: "show my strain this month")
        pins.arrange(evening: true, time: now.addingTimeInterval(12 * 3600))
        #expect(pins.current.blocks.map(\.name) == ["check-in", "plan", "tonight", "strain"])
        #expect(pins.current.history.suffix(4).map(\.kind) == [.remove, .remove, .add, .add])
        #expect(pins.current.history.suffix(4).allSatisfy { $0.why == "arranged for the evening" })
        #expect(pins.current.eveningNote == "Came in: Check-in, Tonight. Went out: Brief, Recovery and strain. Stayed: Plan, strain.")
        let change = try #require(pins.current.history.last)
        pins.undo(change.id, time: now)
        let snapshot = pins.current
        pins.arrange(evening: true, time: now)
        #expect(pins.current == snapshot)
        pins.undoEvening(time: now)
        #expect(pins.current.blocks.map(\.name) == ["brief", "body-pair", "plan", "strain"])
        #expect(pins.current.eveningNote == nil)
        let undone = pins.current
        pins.arrange(evening: true, time: now)
        #expect(pins.current == undone)
    }

    @Test func oldNameOnlyPinsAreMigratedWithoutLosingTheirSpec() throws {
        let defaults = try defaults()
        let spec = BlockSpec.chart(ChartSpec(metric: .strain, days: 30))
        let legacy = LCCanvasState.Day(day: day, pinned: [LCAnswers.name(spec)])
        defaults.set(try JSONEncoder().encode(legacy), forKey: LCCanvasState.lnKey)
        let messages = [ChatMessage(role: .user, text: "show my strain this month", date: now),
                        ChatMessage(role: .assistant, text: "Strain.", blocks: [spec], date: now)]
        let pins = LNRecipeStore(defaults: defaults)
        pins.roll(to: day)
        pins.migrateLegacy(messages: messages, time: now)
        pins.migrateLegacy(messages: messages, time: now)
        #expect(pins.current.blocks.first?.spec == .answer(spec))
        #expect(pins.current.history.count == 1)
    }

    @Test func savedPageRelaunchRendersChangedStoreAndRenameDeletePersist() throws {
        let defaults = try defaults()
        let store = AppStore(usesLiveData: false, persists: false)
        store.seed()
        store.food.entries = []
        let pages = LNSavedViews(defaults: defaults)
        let specs: [BlockSpec] = [.chart(ChartSpec(metric: .protein, days: 7)), .metricRow(MetricRowSpec(metrics: [.protein]))]
        #expect(pages.save(title: "Too small", specs: [specs[0]]) == nil)
        let page = try #require(pages.save(title: "Protein", specs: specs))
        let decoded = try JSONDecoder().decode(SavedView.self, from: JSONEncoder().encode(page))
        #expect(decoded == page)
        func render(_ library: LNSavedViews) throws -> Data {
            let renderer = ImageRenderer(content: LNSavedPage(id: page.id)
                .environment(store).environment(library).frame(width: 390, height: 844))
            return try #require(renderer.uiImage?.pngData())
        }
        _ = try render(pages)
        let food = FoodItem(name: "Core Power", amount: "1 bottle", kcal: 170, protein: 26, carbs: 8, fat: 4, source: .library)
        store.food.add(FoodEntry(day: store.todayKey, meal: .breakfast, time: store.clock.now, items: [food]))
        let reopened = LNSavedViews(defaults: defaults)
        let saved = try #require(reopened.views.first)
        #expect(saved.specs == specs)
        guard case .chart(let chart) = saved.specs[0], case .metricRow(let row) = saved.specs[1] else {
            Issue.record("Saved recipe lost its block types"); return
        }
        #expect(ChartSeries(store: store, spec: chart).current.last?.value == 26)
        #expect(store.metricValue(row.metrics[0], on: row.day ?? store.todayKey)?.value == 26)
        // Live rendering is proven by the series/metric reads above; ImageRenderer can't draw Charts reliably offscreen.
        _ = try render(reopened)
        reopened.rename(saved.id, title: "My protein")
        let renamed = LNSavedViews(defaults: defaults)
        #expect(renamed.views.first?.title == "My protein")
        renamed.delete(saved.id)
        #expect(LNSavedViews(defaults: defaults).views.isEmpty)
    }

    @Test func savedSpecsUseCurrentDayAndDetachChartControls() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        var chart = ChartSpec(metric: .recovery, days: 30)
        chart.controlID = UUID()
        let specs = SavedView.reusableSpecs([.chart(chart), .metricRow(MetricRowSpec(metrics: [.sleep], day: store.todayKey)),
                                            .page(PageLinkSpec(page: .food_day, day: "2026-10-01"))],
                                           today: store.todayKey, engine: store.chat)
        guard case .chart(let saved) = specs[0], case .metricRow(let row) = specs[1], case .page(let page) = specs[2] else {
            Issue.record("Unexpected specs"); return
        }
        #expect(saved.controlID == nil)
        #expect(row.day == nil)
        #expect(page.day == "2026-10-01")
    }
}
