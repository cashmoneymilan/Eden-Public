import Foundation

enum NotificationKind: Codable, Hashable {
    case nudge(NDKind), checkIn(CheckInSlot), supplements, peptide, retiredProtein

    init?(id: String) {
        let parts = id.split(separator: ".", maxSplits: 3)
        guard parts.count >= 3 else { return nil }
        switch parts[0] {
        case "nd":
            if let kind = NDKind(rawValue: String(parts[2])) { self = .nudge(kind) }
            else if parts[2] == "protein" { self = .retiredProtein } // Count a pre-update delivery.
            else { return nil }
        case "ci":
            guard let slot = CheckInSlot(rawValue: String(parts[2])) else { return nil }
            self = .checkIn(slot)
        case "care" where parts[1] == "supps": self = .supplements
        case "care" where parts[1] == "peptide": self = .peptide
        default: return nil
        }
    }

    var isNudge: Bool {
        switch self { case .nudge, .retiredProtein: true; default: false }
    }

    var priority: Int {
        switch self {
        case .nudge(.save): 6
        case .peptide: 5
        case .nudge(.recovery): 4
        case .supplements: 3
        case .checkIn: 2
        case .nudge(.bedtime): 0
        default: 1
        }
    }

    var title: String {
        switch self {
        case .nudge(.save): "Save alerts"
        case .nudge(.recovery): "Recovery reminders"
        case .nudge(.bedtime): "Bedtime reminders"
        case .nudge(let kind): (kind.meal?.title ?? "Meal") + " reminders"
        case .checkIn(.midday): "Midday check-in"
        case .checkIn(.evening): "Evening check-in"
        case .supplements: "Supplement reminder"
        case .peptide: "Peptide reminder"
        case .retiredProtein: "Protein reminder"
        }
    }
}

enum NotificationBudget {
    static let dailyLimit = 3
    static let nudgeSpacing: TimeInterval = 2 * 3600

    static func select(_ candidates: [CareReminder], learning: NotifyLearning, calendar: Calendar) -> [CareReminder] {
        let scores = learning.scores
        let ranked = candidates.compactMap { reminder -> (CareReminder, NotificationKind)? in
            guard let kind = NotificationKind(id: reminder.id), learning.sent[reminder.id] == nil,
                  !learning.pauses.paused.contains(kind), !learning.stayQuiet(kind, at: reminder.fireDate, calendar: calendar)
            else { return nil }
            return (reminder, kind)
        }.sorted { lhs, rhs in
            let left = (scores[lhs.1, default: 0], lhs.1.priority)
            let right = (scores[rhs.1, default: 0], rhs.1.priority)
            if left != right { return left > right }
            return (lhs.0.fireDate, lhs.0.id) < (rhs.0.fireDate, rhs.0.id)
        }

        var days = Dictionary(grouping: learning.sent.values) { calendar.startOfDay(for: $0.date) }
        var selected: [CareReminder] = []
        var selectedIDs: Set<String> = []
        for (reminder, kind) in ranked {
            let day = calendar.startOfDay(for: reminder.fireDate)
            let used = days[day, default: []]
            guard used.count < dailyLimit, !selectedIDs.contains(reminder.id) else { continue }
            if kind == .supplements && used.contains(where: { $0.kind == .supplements }) { continue }
            if kind.isNudge && used.contains(where: {
                $0.kind.isNudge && abs($0.date.timeIntervalSince(reminder.fireDate)) < nudgeSpacing
            }) { continue }
            days[day, default: []].append(.init(date: reminder.fireDate, kind: kind))
            selectedIDs.insert(reminder.id)
            selected.append(reminder)
        }
        return selected.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
    }
}
