import Foundation
import Testing
@testable import RelayMockups

/// the user, 12 Oct: Today and the chat apart; Edit Today can hold anything; pins stay; he sets when evening starts;
/// Coach suggests changes only as cards he approves.
@MainActor @Suite(.serialized)
struct TodayLayoutTests {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date { date("2026-10-12", hour, minute) }
    private func date(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Clock.date(fromKey: day)!)!
    }
    private func ids(_ l: TodayLayout, _ m: TodayMoment, _ day: DayKey = "2026-10-12") -> [String] { l.visible(m, day: day).map(\.id) }

    @Test func lifeLayoutAndEveningStart() {
        let l = TodayLayout(defaults: nil)
        #expect(ids(l, .day) == ["brief", "checkins", "plan", "body"])
        #expect(ids(l, .evening) == ["checkins", "evening-checkin", "plan", "tonight", "tomorrow"])
        #expect(l.moment(at: at(19, 59), calendar: .current) == .day && l.moment(at: at(20), calendar: .current) == .evening)
        l.setEveningStart(18 * 60 + 30)
        #expect(l.moment(at: at(18, 30), calendar: .current) == .evening)
        l.setEveningStart(3 * 60)
        #expect(l.state.eveningStart == 12 * 60)
    }

    @Test func addAnythingMoveRemoveAndHideToday() {
        let l = TodayLayout(defaults: nil)
        let hrv = TodayCard(id: "metric:hrv", kind: .metric(.hrv, style: .chart, days: 30), title: "HRV", source: .you)
        l.add(hrv, to: [.day])
        #expect(ids(l, .day).last == "metric:hrv" && !ids(l, .evening).contains("metric:hrv"))
        l.move(.day, from: IndexSet(integer: 4), to: 0)
        #expect(ids(l, .day).first == "metric:hrv")
        // Saving the same card again updates it in place (setup's Save).
        var number = hrv; number.kind = .metric(.hrv, style: .number, days: 30)
        l.add(number, to: [.day, .evening])
        #expect(l.state.cards.filter { $0.id == "metric:hrv" }.count == 1 && ids(l, .evening).contains("metric:hrv"))
        // Hide is today only; − is for good; Life's own cards stay known for Reset.
        l.hide("plan", day: "2026-10-12")
        #expect(!ids(l, .day).contains("plan") && ids(l, .day, "2026-10-13").contains("plan"))
        #expect(l.hiddenCards(day: "2026-10-12").map(\.id) == ["plan"])
        l.showHidden(day: "2026-10-12")
        #expect(ids(l, .day).contains("plan"))
        l.remove("metric:hrv", from: .day); l.remove("metric:hrv", from: .evening)
        #expect(l.state.card("metric:hrv") == nil)
        l.remove("brief", from: .day)
        #expect(!ids(l, .day).contains("brief") && l.state.card("brief") != nil)
        l.reset()
        #expect(ids(l, .day) == ["brief", "checkins", "plan", "body"])
    }

    @Test func layoutPersists() throws {
        let defaults = try #require(UserDefaults(suiteName: "today-layout-\(UUID())"))
        let l = TodayLayout(defaults: defaults)
        l.add(.init(id: "supplements", kind: .supplements, title: "Supplements", source: .you), to: [.day])
        l.setEveningStart(21 * 60)
        let again = TodayLayout(defaults: defaults)
        #expect(again.state.day.last == "supplements" && again.state.eveningStart == 21 * 60)
    }

    @Test func pinsBecomeCardsAndStayAcrossDays() throws {
        let defaults = try #require(UserDefaults(suiteName: "today-pins-\(UUID())"))
        let pins = LNRecipeStore(defaults: defaults)
        pins.roll(to: "2026-10-12")
        let block = LNRecipeBlock(name: "chart-protein-7", spec: .answer(.chart(ChartSpec(metric: .protein, days: 7))),
                                  label: "Protein, last 7 days", source: .pinned, pinnedAt: at(17))
        pins.apply(.add(block), time: at(17), why: "how's my protein")
        let l = TodayLayout(defaults: nil)
        l.syncPins(pins.pinnedBlocks.map { ($0.name, $0.label) })
        #expect(ids(l, .day).last == "pin:chart-protein-7" && ids(l, .evening).last == "pin:chart-protein-7")
        // Tomorrow starts with today's pins.
        pins.roll(to: "2026-10-13", time: date("2026-10-13", 6))
        #expect(pins.pinnedBlocks.map(\.name) == ["chart-protein-7"])
        pins.apply(.remove("chart-protein-7"), time: date("2026-10-13", 7), why: "Unpinned")
        l.syncPins(pins.pinnedBlocks.map { ($0.name, $0.label) })
        #expect(l.state.card("pin:chart-protein-7") == nil)
        pins.roll(to: "2026-10-14")
        #expect(pins.pinnedBlocks.isEmpty)
    }

    @Test func coachSuggestsOnlyFromRealPatterns() {
        let l = TodayLayout(defaults: nil)
        let days = (0..<7).map { Clock.key(Calendar.current.date(byAdding: .day, value: -$0, to: at(12))!) }
        let now = at(12)
        #expect(TodaySuggestions.next(l.state, moment: .evening, recentDays: days, askedMetrics: [:], now: now) == nil)
        for d in days.prefix(4) { l.hide("tonight", day: d) }
        let s = TodaySuggestions.next(l.state, moment: .evening, recentDays: days, askedMetrics: [:], now: now)
        #expect(s?.change == .remove("tonight", .evening) && s?.text.contains("4 of the last 7 days") == true)
        l.dismissSuggestion(s!.id, now: now)
        #expect(TodaySuggestions.next(l.state, moment: .evening, recentDays: days, askedMetrics: [:], now: now) == nil)
        // Asked about HRV on three days this week and it's not on Today.
        let asked: [Metric: Set<DayKey>] = [.hrv: Set(days.prefix(3))]
        let add = TodaySuggestions.next(l.state, moment: .day, recentDays: days, askedMetrics: asked, now: now)
        guard case .add(let card) = add?.change else { Issue.record("expected an add"); return }
        #expect(card.metric == .hrv)
        l.add(card, to: [.day])
        #expect(TodaySuggestions.next(l.state, moment: .day, recentDays: days, askedMetrics: asked, now: now) == nil)
        l.setCoachSuggests(false)
        #expect(TodaySuggestions.next(l.state, moment: .day, recentDays: days, askedMetrics: [.rhr: Set(days)], now: now) == nil)
    }

    @Test func catalogHasEverythingAndSearches() {
        let s = AppStore(usesLiveData: false, persists: false)
        let items = TodayCatalog.items(s)
        for m in [Metric.hrv, .rhr, .sleep, .weight, .steps, .burned, .spo2, .skinTemp, .respRate, .protein, .calories] {
            #expect(items.contains { $0.card.metric == m }, "missing \(m)")
        }
        for id in ["supplements", "peptide", "groceries", "goals", "nutrition", "brief", "plan"] { #expect(items.contains { $0.id == id }) }
        #expect(items.filter { TodayCatalog.matches($0, "hrv") }.map(\.id).contains("metric:hrv"))
        #expect(items.filter { TodayCatalog.matches($0, "supplement") }.map(\.id) == ["supplements"])
    }

    @Test func savingResumesWhenTheSetAsideQueueHeldNothingUnsent() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "queue-recover-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let receipt = #"{"requestID":"r1","resource":"foods","state":{"saved":{"recordID":"x"}},"payload":{},"settledAt":813201550}"#
        try Data(#"{"version":1,"items":[],"receipts":[\#(receipt)]}"#.utf8).write(to: dir.appending(path: CacheFiles.unreadableQueue))
        let loaded = CacheFiles.load(directory: dir, legacyFile: nil)
        #expect(!loaded.queueUnreadable)
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: CacheFiles.unreadableQueue).path))
        // Something unsent stays paused (and visible on Today) until he chooses.
        try Data(#"{"version":1,"items":[{"id":"q1"}],"receipts":[]}"#.utf8).write(to: dir.appending(path: CacheFiles.unreadableQueue))
        #expect(CacheFiles.load(directory: dir, legacyFile: nil).queueUnreadable)
    }
}
