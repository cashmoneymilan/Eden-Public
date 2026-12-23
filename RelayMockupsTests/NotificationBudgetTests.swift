import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct NotificationBudgetTests {
    private let calendar = PeptideSchedule.calendar
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 12 + day, hour: hour, minute: minute))!
    }

    private func candidates(day: Int) -> [CareReminder] {
        let now = at(day, 8), key = PeptideSchedule.day(now)
        let supplement = Supplement(id: "B12", name: "B12", dose: "1 gummy", timing: "Morning", aliases: [])
        let peptide = PeptidePlan(id: "weekly", product: "Weekly dose", doseMg: 1, weekdays: Array(1...7), timing: "Evening")
        var snapshot = NDSnapshot(day: key, calendar: calendar, quietStart: 1320, quietEnd: 420)
        snapshot.saveProblem = true
        snapshot.missedMeals = [(.lunch, at(day, 14))]
        return NDPlanner.plan(snapshot, now: now).map(\.reminder)
            + CareReminders.plan(.init(enabled: true, plans: [peptide], supplements: [supplement],
                                       supplementNudges: ["B12": 600]), now: now)
            + CheckInReminders.plan(.init(enabled: true, titles: ["Lunch"]), now: now)
    }

    @Test func sharedSlotsSurviveClearedBannersAndReplanning() throws {
        let all = candidates(day: 0)
        var learning = NotifyLearning()
        let plan = NotificationBudget.select(all, learning: learning, calendar: calendar)
        let daily = Dictionary(grouping: plan) { calendar.startOfDay(for: $0.fireDate) }
        #expect(daily.values.allSatisfy { $0.count <= 3 })
        let today = try #require(daily[at(0, 0)])
        #expect(today.compactMap { NotificationKind(id: $0.id) } == [.nudge(.save), .supplements, .peptide])

        for item in today { learning.scheduled[item.id] = item.fireDate }
        learning = try JSONDecoder().decode(NotifyLearning.self, from: JSONEncoder().encode(learning))
        learning.reconcile(pending: [], now: at(0, 21))
        #expect(learning.sent.count == 3)
        let after = NotificationBudget.select(all, learning: learning, calendar: calendar)
        #expect(!after.contains { calendar.isDate($0.fireDate, inSameDayAs: at(0, 8)) })
        #expect(after.contains { calendar.isDate($0.fireDate, inSameDayAs: at(1, 8)) })
    }

    @Test func cancellationOnTheFireBoundaryDoesNotGiveTheSlotAwayTwice() {
        var learning = NotifyLearning()
        let due = "ci.2026-10-12.midday", cancelled = "ci.2026-10-12.evening"
        learning.scheduled = [due: at(0, 12, 30), cancelled: at(0, 20, 30)]
        learning.reconcile(pending: [], now: at(0, 12, 30))
        learning.reconcile(pending: [], now: at(0, 21))
        #expect(Set(learning.sent.keys) == [due] && learning.scheduled.isEmpty)
    }

    @Test func quietHoursMergeSupplementRemindersOnTheActualFireDay() {
        let morning = Supplement(id: "B12", name: "B12", dose: "1 gummy", timing: "Morning", aliases: [])
        let evening = Supplement(id: "MAG", name: "Magnesium", dose: "1 capsule", timing: "Evening", aliases: [])
        var care = CareReminderSnapshot(enabled: true, supplements: [morning, evening],
            supplementDoses: [.init(supplementID: "B12", day: PeptideSchedule.day(at(0, 8)), time: at(0, 8), dose: "")],
            supplementNudges: ["B12": 600, "MAG": 1350])
        care.supplementUsualTimes = ["MAG": 1200]
        let reminders = CareReminders.plan(care, now: at(0, 9))
        #expect(reminders.map(\.fireDate) == [at(1, 7)])
        #expect(reminders.first?.body == "Not ticked yet: B12, Magnesium")
    }

    @Test func aCheckInHeAnswersBeatsAnIgnoredSupplement() {
        var learning = NotifyLearning()
        let last = "ci.2026-10-12.midday"
        learning.delivered(last, at: at(0, 12))
        learning.acted(on: last, at: at(0, 12, 10), answer: true, calendar: calendar)
        learning.delivered("care.supps.2026-10-12.600", at: at(0, 10))
        learning.finishWindows(now: at(1, 8), calendar: calendar)
        let plan = NotificationBudget.select(candidates(day: 1), learning: learning, calendar: calendar)
        let today = plan.filter { calendar.isDate($0.fireDate, inSameDayAs: at(1, 8)) }
        #expect(today.count == 3)
        #expect(today.contains { NotificationKind(id: $0.id) == .checkIn(.midday) })
        #expect(!today.contains { NotificationKind(id: $0.id) == .supplements })
    }

    @Test func busyDayOnlySilencesLowValueNotificationsAfterThirdOpen() {
        var learning = NotifyLearning()
        let low = candidates(day: 0).filter { NotificationKind(id: $0.id) == .nudge(.missedLunch) }
        for hour in [8, 9] { learning.openedApp(at: at(0, hour), calendar: calendar) }
        #expect(NotificationBudget.select(low, learning: learning, calendar: calendar).count == 1)
        learning.openedApp(at: at(0, 10), calendar: calendar)
        #expect(NotificationBudget.select(low, learning: learning, calendar: calendar).isEmpty)
        #expect(!learning.stayQuiet(.checkIn(.evening), at: at(0, 9, 30), calendar: calendar))
        #expect(!learning.stayQuiet(.peptide, at: at(0, 19), calendar: calendar))
        #expect(!learning.stayQuiet(.nudge(.missedLunch), at: at(1, 14), calendar: calendar))
    }

    @Test func threeIgnoredDaysPauseOnceAndResumeStartsAFreshStreak() throws {
        var learning = NotifyLearning()
        let kind = NotificationKind.nudge(.missedLunch)
        for day in [0, 2, 3, 4] {
            let fire = at(day, 14)
            learning.delivered("nd.\(PeptideSchedule.day(fire)).missedLunch", at: fire)
            learning.finishWindows(now: at(day, 15, 59), calendar: calendar)
            #expect(learning.pauses.questions.isEmpty)
            learning.finishWindows(now: at(day, 16), calendar: calendar)
        }
        #expect(learning.pauses.questions == [kind])
        let low = candidates(day: 5).filter { NotificationKind(id: $0.id) == kind }
        #expect(NotificationBudget.select(low, learning: learning, calendar: calendar).isEmpty)

        var kept = try JSONDecoder().decode(NotifyLearning.self, from: JSONEncoder().encode(learning))
        kept.pauses.decide(kind, resume: false, now: at(5, 8))
        kept.finishWindows(now: at(6, 8), calendar: calendar)
        #expect(kept.pauses.paused.contains(kind) && kept.pauses.questions.isEmpty)

        learning.pauses.decide(kind, resume: true, now: at(5, 8))
        learning.finishWindows(now: at(5, 9), calendar: calendar)
        #expect(learning.pauses.questions.isEmpty && learning.scores[kind, default: 0] == 0)
        #expect(NotificationBudget.select(low, learning: learning, calendar: calendar).count == 1)
    }

    @Test func aTimelyOpenBreaksTheStreakAndSilentForegroundDeliveriesAreNeutral() {
        var learning = NotifyLearning()
        for day in 0...4 {
            let fire = at(day, 14), id = "nd.\(PeptideSchedule.day(fire)).missedLunch"
            learning.foregroundDelivery(id, at: fire, presented: day != 3)
            if day == 2 { learning.acted(on: id, at: at(day, 15, 59), calendar: calendar) }
            if day == 4 { learning.acted(on: id, at: at(day, 16), calendar: calendar) }
            learning.finishWindows(now: at(day, 17), calendar: calendar)
        }
        #expect(learning.pauses.questions.isEmpty)
        #expect(learning.scores[.nudge(.missedLunch)] == -2)
    }

    @Test func supplementAndCheckInPausesUseTheirOwnSuccessiveDeliveries() {
        var learning = NotifyLearning()
        for day in [0, 21, 42] {
            let key = PeptideSchedule.day(at(day, 10))
            learning.delivered("care.supps.\(key).600", at: at(day, 10))
            learning.delivered("ci.\(key).midday", at: at(day, 12, 30))
            learning.finishWindows(now: at(day + 1, 0), calendar: calendar)
        }
        #expect(Set(learning.pauses.questions) == [.supplements, .checkIn(.midday)])
        #expect(!learning.pauses.paused.contains(.checkIn(.evening)))
    }

    @Test func anInAppAnswerCanAdjustTimingWithoutUsingABudgetSlot() {
        var learning = NotifyLearning()
        learning.answered(.evening, at: at(0, 20, 35), expected: at(0, 20, 30), calendar: calendar)
        learning.answered(.evening, at: at(0, 21), expected: at(0, 20, 30), calendar: calendar)
        #expect(learning.delay(for: .evening) == 0) // Only the first answer counts.
        learning.answered(.evening, at: at(1, 21), expected: at(1, 20, 30), calendar: calendar)
        #expect(learning.delay(for: .evening) == 15 && learning.sent.isEmpty)
    }

    @Test func lateAnswersShiftOnlyThatSlotOncePerWeekUpToTwoHours() {
        var learning = NotifyLearning()
        for week in 0...9 {
            for day in [7 * week, 7 * week + 1] {
                let fire = at(day, 13), id = "ci.\(PeptideSchedule.day(fire)).midday"
                learning.delivered(id, at: fire)
                learning.acted(on: id, at: fire, calendar: calendar) // Tapping isn't answering.
                learning.acted(on: id, at: at(day, 14), answer: true, calendar: calendar)
                learning.acted(on: id, at: at(day, 16), answer: true, calendar: calendar)
                #expect(learning.delay(for: .midday) == min(120, (week + 1) * 15))
            }
        }
        #expect(learning.delay(for: .evening) == 0)
        var snapshot = CheckInReminderSnapshot(enabled: true, titles: ["Lunch"])
        snapshot.delay[.midday] = learning.delay(for: .midday)
        #expect(CheckInReminders.plan(snapshot, now: at(0, 8)).first?.fireDate == at(0, 14, 30))
        snapshot.timing.quietStart = 14 * 60
        snapshot.timing.quietEnd = 15 * 60
        #expect(CheckInReminders.plan(snapshot, now: at(0, 8)).first?.fireDate == at(0, 15))
    }
}
