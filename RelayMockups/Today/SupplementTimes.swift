import Foundation

/// When the user actually takes each supplement, shared by the Today timeline, the brief, the check-in card and the
/// reminder so they can't disagree. His own ticks win (median time over the last three weeks, once there are three);
/// otherwise the time he picked: Morning → his usual breakfast, Midday → lunch, Evening/dinner → dinner,
/// Bedtime → wind-down. No time picked and no history → "anytime" (nil).
struct SupplementClock {
    enum Slot: Equatable { case morning, midday, evening, bedtime, anytime }

    var breakfast: Int? = nil
    var lunch: Int? = nil
    var dinner: Int? = nil
    var windDown: Int? = nil
    var calendar = PeptideSchedule.calendar

    static let learnDays = 21
    static let learnMin = 3
    static let anytimeNudge = 20 * 60

    static func slot(_ timing: String) -> Slot {
        let t = timing.lowercased()
        if t.contains("bed") || t.contains("night") || t.contains("sleep") { return .bedtime }
        if t.contains("morning") || t.contains("breakfast") || t.contains("wake") { return .morning }
        if t.contains("midday") || t.contains("lunch") || t.contains("noon") || t.contains("afternoon") { return .midday }
        if t.contains("evening") || t.contains("dinner") { return .evening }
        return .anytime
    }

    /// Minutes after midnight he usually takes it, or nil for anytime.
    func usual(_ s: Supplement, doses: [SupplementDose], now: Date) -> Int? {
        if let learned = learned(s.id, doses: doses, now: now) { return learned }
        switch Self.slot(s.timing) {
        case .morning: return breakfast ?? 8 * 60
        case .midday: return lunch ?? 12 * 60 + 45
        case .evening: return dinner ?? 19 * 60 + 30
        case .bedtime: return windDown ?? 22 * 60 + 30
        case .anytime: return nil
        }
    }

    /// When an untaken one becomes "not ticked": a couple of hours after a daytime habit, right at bedtime
    /// (that's when it's needed), 8 PM for anytime ones.
    func nudge(_ s: Supplement, doses: [SupplementDose], now: Date) -> Int {
        guard let usual = usual(s, doses: doses, now: now) else { return Self.anytimeNudge }
        let bedtime = Self.slot(s.timing) == .bedtime || usual >= 21 * 60
        return min(23 * 60 + 30, bedtime ? usual : usual + 120)
    }

    /// Median time of his ticks before today. Ticks after midnight but before 4 AM count as late the night before.
    func learned(_ id: String, doses: [SupplementDose], now: Date) -> Int? {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -Self.learnDays, to: today) else { return nil }
        let mins = doses.filter { $0.supplementID == id && $0.time < today && $0.time >= start }.map { d -> Int in
            let m = calendar.component(.hour, from: d.time) * 60 + calendar.component(.minute, from: d.time)
            return m < 4 * 60 ? m + 24 * 60 : m
        }.sorted()
        guard mins.count >= Self.learnMin else { return nil }
        return min(mins[mins.count / 2], 23 * 60 + 45)
    }
}

extension AppStore {
    var supplementClock: SupplementClock {
        func mins(_ d: Date?) -> Int? { d.map { clock.calendar.component(.hour, from: $0) * 60 + clock.calendar.component(.minute, from: $0) } }
        return SupplementClock(breakfast: usual(.breakfast)?.minutes, lunch: usual(.lunch)?.minutes, dinner: usual(.dinner)?.minutes,
                               windDown: mins(windDown).map { $0 < 4 * 60 ? 23 * 60 + 45 : $0 }, calendar: clock.calendar)
    }
}
