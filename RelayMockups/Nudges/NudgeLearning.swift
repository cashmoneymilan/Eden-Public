import Foundation

struct NudgeLearning: Codable {
    private(set) var paused: Set<NotificationKind> = []
    private(set) var questions: [NotificationKind] = []
    private var resumedAt: [NotificationKind: Date] = [:]

    func counts(_ record: NotifyLearning.Sent) -> Bool {
        record.date > resumedAt[record.kind, default: .distantPast]
    }

    mutating func review(_ sent: [String: NotifyLearning.Sent], calendar: Calendar) {
        let outcomes = sent.values.filter { $0.outcome == .ignored || $0.outcome == .acted }
        for (kind, history) in Dictionary(grouping: outcomes, by: \.kind) {
            guard kind != .peptide, kind != .retiredProtein, !paused.contains(kind) else { continue }
            let recent = history.filter { counts($0) }
            // Multiple old reminders on the same day count once. An action breaks the streak.
            let days = Dictionary(grouping: recent) { calendar.startOfDay(for: $0.date) }
            let last = days.sorted { $0.key < $1.key }.suffix(3)
            guard last.count == 3, let first = last.first, let latest = last.last,
                  last.allSatisfy({ $0.value.allSatisfy { $0.outcome == .ignored } }) else { continue }
            if kind.isNudge, calendar.dateComponents([.day], from: first.key, to: latest.key).day != 2 { continue }
            paused.insert(kind)
            questions.append(kind)
        }
    }

    mutating func decide(_ kind: NotificationKind, resume: Bool, now: Date) {
        guard questions.contains(kind) else { return }
        questions.removeAll { $0 == kind }
        if resume {
            paused.remove(kind)
            resumedAt[kind] = now
        }
    }
}
