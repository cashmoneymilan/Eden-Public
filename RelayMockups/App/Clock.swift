import Foundation
import os
import Observation

/// "yyyy-MM-dd" in the local calendar. Used to key everything that belongs to a day.
typealias DayKey = String

enum Pretend: String, CaseIterable, Codable {
    case now, morning, evening, monday
    var title: String {
        switch self {
        case .now: return "Now"
        case .morning: return "Morning"
        case .evening: return "Evening"
        case .monday: return "Monday morning"
        }
    }
}

/// The one source of "now" for the prototype. Use `store.clock.now` instead of `Date()` everywhere,
/// so "Pretend it's…" in Settings can move the app to the morning, the evening or a Monday.
///
/// Pretend starts on today's real date. It moves the time of day (7:40 AM or 8:35 PM),
/// and Monday morning also makes `isMonday` true so weekly cards show up.
@Observable
final class Clock {
    private var pretendValue: Pretend = .now
    var pretend: Pretend {
        get { Variant.current.showsPrototypeUI ? pretendValue : .now }
        set {
            guard Variant.current.showsPrototypeUI else { return }
            pretendValue = newValue
            rebase(at: realNow())
        }
    }
    /// When the pretend time was chosen; pretend time moves on from there at normal speed.
    @ObservationIgnored private var anchor = Date()
    @ObservationIgnored private var simulatedAnchor = Date()

    private func rebase(at date: Date) {
        anchor = date
        let hour = pretend == .evening ? 20 : 7
        let minute = pretend == .evening ? 35 : 40
        simulatedAnchor = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date)!
        real = date
    }

    func refresh() { real = realNow() }
    /// Real wall-clock time, refreshed each minute so now-markers move.
    private(set) var real = Date()
    private var ticker: Task<Void, Never>?

    let calendar = Calendar.autoupdatingCurrent

    @ObservationIgnored private let realNow: () -> Date

    init(realNow: @escaping () -> Date = { Date() }) {
        self.realNow = realNow
        rebase(at: realNow())
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }

    /// The prototype's "now". Views that read it refresh each minute; use `map(_:)` inside a TimelineView for timers.
    var now: Date {
        _ = real
        return map(realNow())
    }

    /// Converts a real instant into prototype time (identity unless pretending).
    func map(_ realDate: Date) -> Date {
        switch pretend {
        case .now: return realDate
        case .morning, .monday, .evening: return simulatedAnchor.addingTimeInterval(realDate.timeIntervalSince(anchor))
        }
    }

    /// Midnight at the start of the simulated today.
    var today: Date { calendar.startOfDay(for: now) }
    @ObservationIgnored private var dayCache: (interval: DateInterval, zone: TimeZone, key: DayKey)?
    var todayKey: DayKey {
        let instant = now, zone = TimeZone.current
        if let dayCache, dayCache.zone == zone, instant >= dayCache.interval.start, instant < dayCache.interval.end {
            return dayCache.key
        }
        let key = Clock.key(instant)
        if let interval = calendar.dateInterval(of: .day, for: instant) { dayCache = (interval, zone, key) }
        return key
    }

    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
    func key(_ offset: Int) -> DayKey { Clock.key(day(offset)) }

    /// Today's date at a time of day.
    func at(hour: Int, minute: Int, dayOffset: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(dayOffset))!
    }

    var hour: Int { calendar.component(.hour, from: now) }
    var isMorning: Bool { hour < 11 }
    /// The evening check-in is offered from 8 PM.
    var isEvening: Bool { hour >= 20 }
    var isMonday: Bool { pretend == .monday || calendar.component(.weekday, from: now) == 2 }
    var isPretending: Bool { pretend != .now }

    /// Days from today (negative = past) for a date.
    func offset(of date: Date) -> Int {
        calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
    }

    // MARK: Formatting (plain, human)

    /// "Wednesday, October 7"
    var dayTitle: String { Clock.format(today, "EEEE, MMMM d") }
    /// "8:35 PM"
    var timeText: String { Clock.time(now) }

    static func key(_ date: Date) -> DayKey { format(date, "yyyy-MM-dd") }
    static func date(fromKey key: DayKey) -> Date? {
        keyFormatter.date(from: key)
    }
    static func time(_ date: Date) -> String { format(date, "h:mm a") }
    static func format(_ date: Date, _ pattern: String) -> String {
        formatter(pattern).string(from: date)
    }
    /// One formatter per pattern, made once. Creating a DateFormatter is expensive, and `key(_:)` runs for every
    /// workout on every redraw of the top strip (today's targets ask "did he train today?"): profiling the user's data
    /// on 12 Oct showed new formatters taking ~20% of the main thread while typing.
    private static let formatters = OSAllocatedUnfairLock<[String: DateFormatter]>(initialState: [:])
    private static func formatter(_ pattern: String) -> DateFormatter {
        formatters.withLockUnchecked { cache in
            if let f = cache[pattern] { return f }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = .autoupdatingCurrent // a reused formatter must still follow travel
            f.dateFormat = pattern
            cache[pattern] = f
            return f
        }
    }
    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// "Today", "Yesterday", "Mon", or "Sep 29" for older days.
    func relativeDay(_ date: Date) -> String {
        let o = offset(of: date)
        switch o {
        case 0: return "Today"
        case -1: return "Yesterday"
        case -6 ... -2: return Clock.format(date, "EEEE")
        default: return Clock.format(date, "MMM d")
        }
    }
}

/// Deterministic noise so generated history looks the same every launch.
enum Noise {
    /// Pseudo-random in -1...1 for an integer and a seed.
    static func rand(_ i: Int, _ seed: Double) -> Double {
        var x = UInt64(bitPattern: Int64(i &* 7919 &+ Int(seed * 1000)))
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        x = x ^ (x >> 31)
        return Double(x % 10_000) / 5_000 - 1
    }
    /// Smooth day-to-day jitter with carry-over, like real overnight metrics.
    static func smooth(_ i: Int, _ seed: Double) -> Double {
        0.6 * rand(i, seed) + 0.28 * rand(i - 1, seed) + 0.12 * rand(i - 2, seed) + 0.25 * sin(Double(i) * 0.31 + seed)
    }
    /// Stable day index for a date (days since 2026-01-01), so a given calendar day always gets the same values.
    static func dayIndex(_ date: Date) -> Int {
        var c = DateComponents(); c.year = 2026; c.month = 1; c.day = 1
        let anchor = Calendar.current.date(from: c)!
        return Calendar.current.dateComponents([.day], from: anchor, to: Calendar.current.startOfDay(for: date)).day ?? 0
    }
}
