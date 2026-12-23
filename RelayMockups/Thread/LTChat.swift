import SwiftUI

// Life Thread's day model: one conversation per calendar day, read from the chat engine's threads and the store.
// A thread belongs to the day it was created on (`ChatThread.created`, clock-aware). If a day ends up with more
// than one thread (the Coach sheet on a pushed page can start one), the day shows all of them merged by time;
// new messages go to the day's most recently updated thread.

extension ChatEngine {
    /// Threads created on `day`, oldest first.
    func ltThreads(on day: DayKey) -> [ChatThread] {
        threads.filter { $0.historyDay == day }.sorted { $0.created < $1.created }
    }

    /// Every message of the day, in time order.
    func ltMessages(on day: DayKey) -> [ChatMessage] {
        ltThreads(on: day).flatMap(\.messages).filter { !$0.hidden }.sorted { $0.date < $1.date }
    }

    /// Makes today's thread current, so sends, approvals and Undo land in it. With no thread yet for the day, the
    /// first send creates it (`send` starts a thread when none is current).
    func ltOpenDay(_ day: DayKey) {
        guard !busy else { return }
        if let t = ltThreads(on: day).max(by: { $0.updated < $1.updated }) {
            if currentID != t.id { open(t.id) }
        } else if let cur = current, cur.historyDay != day {
            newThread()
        } else if current == nil, pendingContext != nil {
            pendingContext = nil
        }
    }

    /// Days with any conversation, newest first.
    var ltDays: [DayKey] {
        Array(Set(threads.filter { !$0.messages.isEmpty }.map(\.historyDay))).sorted(by: >)
    }
}

extension ChatMessage {
    /// "Worked for 2s" from start to finish, rounded up; nil while it streams or for older replies.
    var ltWorkedSeconds: Int? {
        guard let f = finished else { return nil }
        return max(1, Int(f.timeIntervalSince(date).rounded(.up)))
    }
}

// MARK: Days

/// What a day in History is made of. Everything is read from the store; missing data stays missing.
struct LTDay: Identifiable, Hashable {
    var id: DayKey { key }
    var key: DayKey
    var date: Date

    @MainActor static func past(_ store: AppStore, limit: Int = 60) -> [LTDay] {
        var keys = Set(store.chat.ltDays)
        keys.formUnion(store.food.entries.map(\.day))
        keys.formUnion(store.care.checkIns.map(\.day))
        keys.formUnion(store.training.history.map { Clock.key($0.start) })
        let today = store.todayKey
        return keys.filter { $0 < today }.sorted(by: >).prefix(limit).compactMap { k in
            guard let d = Clock.date(k) else { return nil }
            return LTDay(key: k, date: d)
        }
    }

    @MainActor func title(_ store: AppStore) -> String {
        if key == store.clock.key(-1) { return "Yesterday" }
        if key == store.todayKey { return "Today" }
        return Clock.format(date, "EEEE")
    }

    @MainActor func chip(_ store: AppStore) -> String {
        if key == store.clock.key(-1) { return "Yesterday" }
        let days = store.clock.calendar.dateComponents([.day], from: date, to: store.clock.today).day ?? 0
        return days < 7 ? Clock.format(date, "EEE") : Clock.format(date, "MMM d")
    }

    /// One line: food, the lift, sleep. Only parts the data holds.
    @MainActor func summary(_ store: AppStore) -> String {
        var parts: [String] = []
        let meals = store.food.entries(on: key)
        if !meals.isEmpty {
            let t = store.food.totals(on: key)
            parts.append("\(Fmt.n(t.kcal)) kcal · \(Fmt.n(t.protein)) g protein")
        }
        if let w = store.training.workouts(on: key).last { parts.append(w.name) }
        if let b = store.body.day(key) { parts.append("\(Fmt.hm(b.sleepHours)) asleep") }
        let asked = store.chat.ltMessages(on: key).filter { $0.role == .user }.count
        if asked > 0 { parts.append(asked == 1 ? "1 message" : "\(asked) messages") }
        return parts.isEmpty ? "Nothing logged" : parts.joined(separator: " · ")
    }

    /// Every searchable string of the day: messages, meals, the brief line, the check-in.
    @MainActor func text(_ store: AppStore) -> String {
        var out: [String] = store.chat.ltMessages(on: key).map(\.text)
        out += store.food.entries(on: key).map { "\($0.meal.title) \($0.displayTitle) \($0.heard ?? "")" }
        out.append(LTBrief(store, day: key).searchText)
        if let c = store.care.checkIn(on: key) {
            out += c.scores.compactMap(\.quote)
            if let n = c.note { out.append(n) }
        }
        if let w = store.training.workouts(on: key).last { out.append(w.name) }
        return out.joined(separator: "\n")
    }

    @MainActor func matches(_ q: String, _ store: AppStore) -> Bool {
        let q = q.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || text(store).range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

extension Clock {
    /// The start of a "yyyy-MM-dd" day.
    static func date(_ key: DayKey) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar.current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: key)
    }
}

// MARK: Brief

/// The morning brief as a Coach message: one serif line from last night, then what matters today.
/// Built only from real numbers; with no tracker data for the night it says so.
struct LTBrief {
    var line: String
    /// One-word-ish call for the day from WHOOP's own recovery bands (and sleep when there's no WHOOP score).
    var verdict: String? = nil
    var today: String?
    /// When the brief arrived: the wake time when the tracker has one.
    var time: Date?

    @MainActor init(_ store: AppStore, day: DayKey) {
        if let d = store.body.day(day) {
            var parts = ["\(Fmt.hm(d.sleepHours)) asleep"]
            if d.recovery > 0 { parts.append("recovery \(Fmt.n(d.recovery))%") }
            var hrvLow = false
            if d.hrv > 0, let h = store.normalRange({ $0.hrv }) {
                hrvLow = h.note(d.hrv) == "low"
                parts.append(hrvLow ? "HRV below your normal" : h.note(d.hrv) == "high" ? "HRV above your normal" : "HRV in your normal")
            }
            verdict = Self.verdict(recovery: d.recovery > 0 ? d.recovery : nil, sleep: d.sleepHours, hrvLow: hrvLow)
            line = (verdict.map { $0 + ". " } ?? "") + parts.joined(separator: ", ") + "."
            time = d.wake
        } else {
            if day == store.todayKey, let last = store.whoopSilentSince {
                line = "No sleep from your WHOOP since \(store.whoopSilenceLabel(last)). It may need charging."
            } else {
                line = "No sleep data for last night."
            }
            time = nil
        }
        if day == store.todayKey {
            let ps = store.brief.priorities.map { p -> String in p.title.prefix(1).lowercased() + p.title.dropFirst() }
            today = ps.isEmpty ? nil : "Today: " + ps.joined(separator: ", and ") + "."
        } else {
            today = nil
        }
    }

    var searchText: String { [line, today ?? ""].joined(separator: " ") }

    /// WHOOP's bands: green ≥ 67, yellow 34–66, red < 34. Eden doesn't make its own score; it reads WHOOP's.
    /// A short night or HRV under the person's normal tempers a green day; nothing here is medical advice.
    static func verdict(recovery: Double?, sleep: Double, hrvLow: Bool) -> String? {
        if let r = recovery {
            if r < 34 { return "Take it easy" }
            if r < 67 || sleep < 6 || hrvLow { return "Pace yourself" }
            return "Go for it"
        }
        guard sleep > 0 else { return nil }
        return sleep < 6 ? "Pace yourself" : nil
    }
}
