import Foundation

struct SleepRhythm {
    var bedtimeMinute: Int
    var wakeMinute: Int

    init(nights: [BodyDay], calendar: Calendar) {
        let nights = Array(nights.filter { $0.sleepHours > 0 }.sorted { $0.day < $1.day }.suffix(14))
        guard nights.count >= 5 else {
            bedtimeMinute = 22 * 60 + 45; wakeMinute = 6 * 60 + 45
            return
        }
        func minute(_ date: Date) -> Int { calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
        bedtimeMinute = Self.circularMedian(nights.map { minute($0.bedtime) })
        wakeMinute = Self.circularMedian(nights.map { minute($0.wake) })
    }

    /// Minimize circular absolute distance. For an even cluster, use its middle pair's midpoint.
    static func circularMedian(_ minutes: [Int]) -> Int {
        guard !minutes.isEmpty else { return 0 }
        let sorted = minutes.sorted()
        var best = (loss: Int.max, span: Int.max, minute: 0)
        for cut in sorted.indices {
            let unwrapped = Array(sorted[cut...]) + sorted[..<cut].map { $0 + 1440 }
            let mid = unwrapped.count / 2
            let median = (unwrapped.count.isMultiple(of: 2) ? (unwrapped[mid - 1] + unwrapped[mid]) / 2 : unwrapped[mid]) % 1440
            let loss = sorted.reduce(0) { sum, value in
                let distance = abs(value - median)
                return sum + min(distance, 1440 - distance)
            }
            let candidate = (loss, unwrapped.last! - unwrapped.first!, median)
            if candidate < best { best = candidate }
        }
        return best.minute
    }
}

extension AppStore {
    var sleepRhythm: SleepRhythm {
        SleepRhythm(nights: body.days.filter { $0.day <= todayKey }, calendar: clock.calendar)
    }
}
