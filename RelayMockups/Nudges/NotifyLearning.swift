import Foundation

/// Persisted with the scheduler's reservations so a cleared banner still counts after a relaunch.
struct NotifyLearning: Codable {
    enum Outcome: String, Codable { case waiting, acted, ignored, silent }
    struct Sent: Codable {
        var date: Date
        var kind: NotificationKind
        var outcome: Outcome = .waiting
    }

    var scheduled: [String: Date] = [:]
    private(set) var sent: [String: Sent] = [:]
    var pauses = NudgeLearning()
    private var opens: [Date] = []
    private var offsets: [CheckInSlot: Int] = [:]
    private var lastAnswer: [CheckInSlot: Date] = [:]
    private var lastAdjustment: [CheckInSlot: Date] = [:]

    mutating func delivered(_ id: String, at date: Date) {
        guard let kind = NotificationKind(id: id) else { return }
        scheduled.removeValue(forKey: id)
        sent[id, default: Sent(date: date, kind: kind)].date = date
    }

    /// iOS doesn't retain a delivered notification after the person clears it.
    mutating func reconcile(pending: Set<String>, now: Date) {
        for (id, date) in scheduled where date <= now {
            delivered(id, at: date)
        }
        scheduled = scheduled.filter { pending.contains($0.key) }
    }

    mutating func foregroundDelivery(_ id: String, at date: Date, presented: Bool) {
        delivered(id, at: date)
        if !presented, sent[id]?.outcome == .waiting { sent[id]?.outcome = .silent }
    }

    mutating func openedApp(at date: Date, calendar: Calendar) {
        opens = opens.filter { calendar.isDate($0, inSameDayAs: date) }
        if opens.count < 3 { opens.append(date) }
    }

    var scores: [NotificationKind: Int] {
        sent.values.reduce(into: [:]) { score, record in
            guard pauses.counts(record) else { return }
            switch record.outcome {
            case .acted: score[record.kind, default: 0] += 1
            case .ignored: score[record.kind, default: 0] -= 1
            default: break
            }
        }
    }

    func stayQuiet(_ kind: NotificationKind, at date: Date, calendar: Calendar) -> Bool {
        guard opens.count >= 3, opens.allSatisfy({ $0 < date && calendar.isDate($0, inSameDayAs: date) }) else { return false }
        let score = scores[kind, default: 0]
        return score < 0 || (score == 0 && kind.priority <= NotificationKind.checkIn(.midday).priority)
    }

    // Nudges share the planner's two-hour window. A care reminder or check-in can be answered until midnight.
    private func deadline(_ record: Sent, _ calendar: Calendar) -> Date {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: record.date))!
        return record.kind.isNudge ? min(midnight, record.date.addingTimeInterval(NotificationBudget.nudgeSpacing)) : midnight
    }

    mutating func acted(on id: String, at date: Date, answer: Bool = false, calendar: Calendar) {
        guard let record = sent[id], record.date <= date, date < deadline(record, calendar) else { return }
        if record.outcome != .silent { sent[id]?.outcome = .acted }
        if answer, case .checkIn(let slot) = record.kind {
            answered(slot, at: date, expected: record.date, calendar: calendar)
        }
    }

    /// The first answer gives the timing signal, including when recent app activity suppressed the banner.
    mutating func answered(_ slot: CheckInSlot, at date: Date, expected: Date, calendar: Calendar) {
        let day = calendar.startOfDay(for: date)
        guard day > lastAnswer[slot, default: .distantPast] else { return }
        lastAnswer[slot] = day
        guard date.timeIntervalSince(expected) >= 15 * 60 else { return }
        if let previous = lastAdjustment[slot],
           let next = calendar.date(byAdding: .day, value: 7, to: previous), day < next { return }
        offsets[slot] = min(120, delay(for: slot) + 15)
        lastAdjustment[slot] = day
    }

    func delay(for slot: CheckInSlot) -> Int { offsets[slot, default: 0] }

    mutating func finishWindows(now: Date, calendar: Calendar) {
        for (id, record) in sent where record.outcome == .waiting && now >= deadline(record, calendar) {
            sent[id]?.outcome = .ignored
        }
        pauses.review(sent, calendar: calendar)
        // Keep a bounded history without forgetting a kind that fires only occasionally.
        let cutoff = calendar.date(byAdding: .day, value: -28, to: now)!
        let outcomes = sent.filter { $0.value.outcome == .ignored || $0.value.outcome == .acted }
        let recentIDs = Dictionary(grouping: outcomes, by: { $0.value.kind }).values.flatMap { history in
            history.sorted { $0.value.date > $1.value.date }.prefix(3).map(\.key)
        }
        let retained = Set(recentIDs)
        sent = sent.filter { $0.value.date >= cutoff || retained.contains($0.key) }
    }
}
