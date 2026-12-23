import Foundation

/// Calendar weeks start Monday, independent of the device's first-weekday preference.
enum Streaks {
    enum Status: Equatable { case met, onTrack, behind }
    struct Result: Equatable {
        var weeks: Int
        var thisWeek: Status
        var canRestoreWeek: DayKey?
    }
    static func weekStart(_ date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: day) + 5) % 7), to: day)!
    }
    /// Counts completed targets only. An attainable current week preserves the preceding run.
    /// At most one additional session/day is assumed when estimating the remaining opportunity.
    static func evaluate(days: [DayKey], target: Int, now: Date, excused: Set<DayKey> = [],
                         restoredAt: Set<DayKey> = [], calendar: Calendar = .current) -> Result {
        let start = weekStart(now, calendar: calendar), key = Clock.key(start)
        let today = Clock.key(now)
        let valid = days.filter { $0 <= today }
        let counts = Dictionary(grouping: valid.compactMap { Clock.date(fromKey: $0) }) { Clock.key(weekStart($0, calendar: calendar)) }.mapValues(\.count)
        let count = counts[key, default: 0]
        let remaining = 7 - (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day ?? 0)
        let available = remaining - (valid.contains(today) ? 1 : 0)
        let status: Status = count >= target ? .met : count + available >= target ? .onTrack : .behind
        let previous = calendar.date(byAdding: .day, value: -7, to: start)!
        let previousKey = Clock.key(previous)
        let cooldown = calendar.date(byAdding: .day, value: -56, to: start)!
        let eligible = !restoredAt.contains { $0 > Clock.key(cooldown) && $0 <= key }
        let restore: DayKey? = eligible && !excused.contains(previousKey) && counts[previousKey, default: 0] < target ? previousKey : nil
        var weeks = excused.contains(key) ? 0 : (status == .met ? 1 : 0)
        if status == .behind && !excused.contains(key) { return Result(weeks: 0, thisWeek: status, canRestoreWeek: restore) }
        var cursor = previous
        let earliest = (Array(counts.keys) + Array(excused)).min() ?? key
        while Clock.key(cursor) >= earliest {
            let week = Clock.key(cursor)
            if !excused.contains(week) {
                guard counts[week, default: 0] >= target else { break }
                weeks += 1
            }
            cursor = calendar.date(byAdding: .day, value: -7, to: cursor)!
        }
        return Result(weeks: weeks, thisWeek: status, canRestoreWeek: restore)
    }
    static func training(_ store: AppStore) -> Result {
        evaluate(days: store.training.history.filter { $0.end != nil && $0.name != TrainingModel.looseName && $0.start <= store.now }.map { Clock.key($0.start) },
                 target: PlanTargets.sessionsPerWeek, now: store.now, excused: store.settings.excusedWeeks, restoredAt: store.settings.restoredAtWeeks)
    }
    static func logging(_ store: AppStore) -> Result {
        evaluate(days: Array(Set(store.food.entries.filter { !$0.items.isEmpty && $0.time <= store.now }.map(\.day))), target: 5,
                 now: store.now, excused: store.settings.excusedWeeks, restoredAt: store.settings.restoredAtWeeks)
    }
    static func sessionsThisWeek(_ store: AppStore) -> Int {
        let start = weekStart(store.now)
        return store.training.history.filter { $0.end != nil && $0.name != TrainingModel.looseName && $0.start >= start && $0.start <= store.now }.count
    }
}
