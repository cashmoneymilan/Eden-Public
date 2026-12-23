import Foundation

struct CheckInReminderSnapshot {
    var timing = CheckInTiming()
    var delay: [CheckInSlot: Int] = [:]
    var enabled: Bool
    var titles: [String]
    var lastActive: Date?
    init(enabled: Bool, titles: [String], lastActive: Date? = nil) {
        self.enabled = enabled; self.titles = titles; self.lastActive = lastActive
    }
    init(store: AppStore) {
        self.init(enabled: store.settings.coachCheckIns && store.settings.edenEnabled,
                  titles: OpenItems.compute(store: store, now: store.now).filter { !$0.backlog }.map(\.title),
                  lastActive: UserDefaults.standard.object(forKey: "app.lastActive") as? Date)
        timing = store.settings.checkInTiming
    }
}

enum CheckInReminders {
    static func plan(_ snapshot: CheckInReminderSnapshot, now: Date) -> [CareReminder] {
        guard snapshot.enabled, !snapshot.titles.isEmpty else { return [] }
        var body = snapshot.titles.prefix(2).joined(separator: " · ")
        if snapshot.titles.count > 2 { body += " and \(snapshot.titles.count - 2) more" }
        let calendar = PeptideSchedule.calendar
        return (0...1).flatMap { offset -> [CareReminder] in
            let day = calendar.date(byAdding: .day, value: offset, to: now)!
            return CheckInSlot.allCases.compactMap { slot in
                guard snapshot.timing.enabled(slot) else { return nil }
                let time = snapshot.timing.time(slot, on: day, calendar: calendar, delay: snapshot.delay[slot, default: 0])
                let cutoff = time.addingTimeInterval(-2 * 3600)
                guard time > now else { return nil }
                if offset == 0, now >= cutoff, let last = snapshot.lastActive, last >= cutoff { return nil }
                return CareReminder(id: "ci.\(PeptideSchedule.day(day)).\(slot.rawValue)", title: "Quick check-in", body: body, fireDate: time)
            }
        }.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
    }
}
