import Foundation
import Testing
@testable import RelayMockups

/// the user's strap died on 8 Oct; nothing said so for four days.
struct WhoopFreshnessTests {
    private func record(_ date: String, data: Bool) -> JSONValue {
        .object(["date": .string(date), "sleep": data ? .object(["score_state": .string("SCORED")]) : .null,
                 "recovery": data ? .object([:]) : .null, "cycle": .null])
    }

    @Test func lastDataDaySkipsEmptyDays() {
        // His real records: Oct 7 and 8 scored, Oct 9 and 10 "missing" with nothing in them.
        let records = [record("2026-10-07", data: true), record("2026-10-08", data: true),
                       record("2026-10-09", data: false), record("2026-10-10", data: false)]
        #expect(AppStore.whoopLastDataDay(records) == "2026-10-08")
        #expect(AppStore.whoopLastDataDay([]) == nil)
    }

    @Test func silentAfterAMissedDayOrByNoonToday() {
        // Monday the 12th, last data Thursday the 8th: quiet, morning or afternoon.
        #expect(AppStore.whoopSilent(last: "2026-10-08", today: "2026-10-12", yesterday: "2026-10-11", afterNoon: false) == "2026-10-08")
        // Friday morning with Thursday's data: not yet (last night's sleep may still be syncing)…
        #expect(AppStore.whoopSilent(last: "2026-10-08", today: "2026-10-09", yesterday: "2026-10-08", afterNoon: false) == nil)
        // …but by Friday noon it is.
        #expect(AppStore.whoopSilent(last: "2026-10-08", today: "2026-10-09", yesterday: "2026-10-08", afterNoon: true) == "2026-10-08")
        // Today's data: never quiet.
        #expect(AppStore.whoopSilent(last: "2026-10-12", today: "2026-10-12", yesterday: "2026-10-11", afterNoon: true) == nil)
    }
}
