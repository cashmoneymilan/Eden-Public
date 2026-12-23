import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct CheckInTimingTests {
    private func date(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Clock.date(fromKey: day)!)!
    }
    private func date(_ hour: Int, _ minute: Int = 0) -> Date { date("2026-10-12", hour, minute) }
    @Test func customTimesAndDisabledSlot() {
        var snapshot = CheckInReminderSnapshot(enabled: true, titles: ["Lunch"])
        snapshot.timing.midday = 13 * 60 + 15
        snapshot.timing.eveningEnabled = false
        let reminders = CheckInReminders.plan(snapshot, now: date(9))
        #expect(reminders.count == 2)
        #expect(reminders.first?.fireDate == date(13, 15))
        snapshot.timing.middayEnabled = false
        #expect(CheckInReminders.plan(snapshot, now: date(9)).isEmpty)
    }
    @Test func quietHoursCrossMidnightAndBoundaries() {
        let timing = CheckInTiming()
        #expect(timing.shifted(date(22)) == date("2026-10-13", 7))
        #expect(timing.shifted(date(6)) == date(7))
        #expect(timing.shifted(date(7)) == date(7))
        var daytime = timing
        daytime.quietStart = 12 * 60; daytime.quietEnd = 14 * 60
        #expect(daytime.shifted(date(13)) == date(14))
        daytime.quietEnd = daytime.quietStart
        #expect(daytime.shifted(date(13)) == date(13))
    }
    @Test func checkInMovesToQuietEnd() {
        var snapshot = CheckInReminderSnapshot(enabled: true, titles: ["Lunch"])
        snapshot.timing.middayEnabled = false
        snapshot.timing.evening = 23 * 60
        #expect(CheckInReminders.plan(snapshot, now: date(12)).first?.fireDate == date("2026-10-13", 7))
    }
    @Test func usualSupplementTimeIsKeptButOtherNudgesShift() {
        let magnesium = Supplement(id: "MAG", name: "Magnesium", dose: "1 capsule", timing: "Bedtime", aliases: [])
        var snapshot = CareReminderSnapshot(enabled: true, supplements: [magnesium], supplementNudges: ["MAG": 22 * 60 + 15])
        snapshot.supplementUsualTimes = ["MAG": 22 * 60 + 15]
        #expect(CareReminders.plan(snapshot, now: date(9)).first?.fireDate == date(22, 15))
        snapshot.supplementUsualTimes = ["MAG": 20 * 60]
        #expect(CareReminders.plan(snapshot, now: date(9)).first?.fireDate == date("2026-10-13", 7))
    }
    @Test func peptideReminderMovesToQuietEnd() {
        let plan = PeptidePlan(id: "weekly", product: "Weekly dose", doseMg: 1, weekdays: [1], timing: "Morning")
        var snapshot = CareReminderSnapshot(enabled: true, plans: [plan])
        snapshot.timing.quietStart = 8 * 60; snapshot.timing.quietEnd = 10 * 60
        #expect(CareReminders.plan(snapshot, now: date(7)).first?.fireDate == date(10))
    }
    @Test func settingsPersist() throws {
        let defaults = try #require(UserDefaults(suiteName: "CheckInTimingTests.\(UUID())"))
        let settings = SettingsModel(defaults: defaults)
        #expect(settings.middayTime == 750 && settings.eveningTime == 1230)
        settings.middayTime = 840; settings.checkInEvening = false
        settings.quietStart = 1300; settings.excusedWeeks = ["2026-10-05"]
        let reloaded = SettingsModel(defaults: defaults)
        #expect(reloaded.middayTime == 840 && !reloaded.checkInEvening && reloaded.quietStart == 1300)
        #expect(reloaded.excusedWeeks == ["2026-10-05"])
    }
}
