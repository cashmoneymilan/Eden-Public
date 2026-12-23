import Foundation

/// WHOOP's developer API has no battery or sync status, so Life watches for the symptom: no new sleep, recovery or
/// cycle from WHOOP. the user's strap died on 8 Oct and nothing said so until he noticed on the 12th.
extension AppStore {
    /// The last day WHOOP sent anything (sleep, recovery or a cycle). nil without a WHOOP source.
    var whoopLastDataDay: DayKey? {
        guard let records = live?.cache.health["sources"]["whoop"]["records"].array else { return nil }
        return Self.whoopLastDataDay(records)
    }
    nonisolated static func whoopLastDataDay(_ records: [JSONValue]) -> DayKey? {
        records.filter { $0["sleep"] != .null || $0["recovery"] != .null || $0["cycle"] != .null }
            .map { $0["date"].string }.filter { !$0.isEmpty }.max()
    }

    /// Set when WHOOP has gone quiet: nothing for yesterday, or nothing for today by noon (a night's sleep is
    /// normally there by mid-morning). The value is the last day it did send something.
    var whoopSilentSince: DayKey? {
        guard let last = whoopLastDataDay else { return nil }
        return Self.whoopSilent(last: last, today: todayKey, yesterday: clock.key(-1),
                                afterNoon: clock.calendar.component(.hour, from: clock.now) >= 12)
    }
    nonisolated static func whoopSilent(last: DayKey, today: DayKey, yesterday: DayKey, afterNoon: Bool) -> DayKey? {
        last < yesterday || (afterNoon && last < today) ? last : nil
    }

    /// "Thursday" within the last week, otherwise "Oct 8".
    func whoopSilenceLabel(_ day: DayKey) -> String {
        guard let date = Clock.date(fromKey: day) else { return day }
        return clock.offset(of: date) >= -6 ? Clock.format(date, "EEEE") : Clock.format(date, "MMM d")
    }
}
