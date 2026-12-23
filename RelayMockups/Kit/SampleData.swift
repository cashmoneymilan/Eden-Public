import Foundation

/// Synthetic, deterministic sample data. Realistic shapes, not the user's data.
enum Sample {
    static let today: Date = {
        var c = DateComponents(); c.year = 2026; c.month = 10; c.day = 6; c.hour = 9; c.minute = 41
        return Calendar.current.date(from: c)!
    }()

    static func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }

    /// Smooth deterministic noise.
    static func noise(_ i: Int, _ seed: Double) -> Double {
        // Day-to-day jitter with a little carry-over, like real overnight metrics.
        0.6 * rand(i, seed) + 0.28 * rand(i - 1, seed) + 0.12 * rand(i - 2, seed) + 0.25 * sin(Double(i) * 0.31 + seed)
    }
    /// Deterministic pseudo-random in -1...1.
    static func rand(_ i: Int, _ seed: Double) -> Double {
        var x = UInt64(bitPattern: Int64(i &* 7919 &+ Int(seed * 1000)))
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        x = x ^ (x >> 31)
        return Double(x % 10_000) / 5_000 - 1
    }

    struct Point: Identifiable { let id = UUID(); let date: Date; let value: Double }

    static func series(days: Int, base: Double, amp: Double, drift: Double = 0, seed: Double) -> [Point] {
        (0..<days).map { i in
            Point(date: day(i - days + 1), value: base + drift * Double(i) / Double(days) + amp * noise(i, seed))
        }
    }

    static let hrv = series(days: 30, base: 38.5, amp: 5.5, drift: 2.5, seed: 0.4)
    static let rhr = series(days: 30, base: 56.5, amp: 2.2, drift: -1.6, seed: 1.9)
    static let recovery = series(days: 30, base: 58, amp: 22, seed: 2.7)
    static let strain = series(days: 30, base: 11.2, amp: 3.6, seed: 0.9)
    static let sleepHours = series(days: 14, base: 7.1, amp: 0.7, seed: 3.3)

    static let weight: [Point] = (0..<60).map { i in
        Point(date: day(i - 59), value: 182.6 - 4.1 * Double(i) / 59 + 1.1 * noise(i, 5.2) * (i % 3 == 0 ? 1 : 0.6))
    }
    static let weightAvg: [Point] = weight.indices.map { i in
        let lo = max(0, i - 6)
        let slice = weight[lo...i].map(\.value)
        return Point(date: weight[i].date, value: slice.reduce(0, +) / Double(slice.count))
    }

    static func marks(_ pattern: String) -> [DayMark] {
        pattern.map { $0 == "x" ? .hit : ($0 == "~" ? .partial : ($0 == "." ? .miss : .none)) }
    }

    // 30 days, oldest → newest
    static let training = marks("x.x.x..x.xx..x.x.x..xx.x..x.x.")
    static let sleepTarget = marks("xx.xxx~xx.xxxx.~xxxx.xxx~xxx.x")
    static let proteinFloor = marks("x~xxx.xxxxx~x.xxxxx~xxxx.xxxx~")
    static let steps = marks("xx~x.xxx~xxx.xx~xxxxx.x~xxxx~x")

    struct Set: Identifiable { let id = UUID(); let n: Int; let prev: String; let weight: String; let reps: String; let done: Bool; let warm: Bool }
    struct Exercise: Identifiable { let id = UUID(); let name: String; let note: String?; let sets: [Set] }

    static let upperA: [Exercise] = [
        Exercise(name: "Bench Press", note: "Barbell", sets: [
            Set(n: 0, prev: "135 × 10", weight: "135", reps: "10", done: true, warm: true),
            Set(n: 1, prev: "185 × 6", weight: "190", reps: "6", done: true, warm: false),
            Set(n: 2, prev: "185 × 6", weight: "190", reps: "6", done: true, warm: false),
            Set(n: 3, prev: "185 × 5", weight: "190", reps: "5", done: true, warm: false),
        ]),
        Exercise(name: "Chest-Supported Row", note: "Machine", sets: [
            Set(n: 1, prev: "140 × 10", weight: "145", reps: "10", done: true, warm: false),
            Set(n: 2, prev: "140 × 10", weight: "145", reps: "9", done: true, warm: false),
            Set(n: 3, prev: "140 × 9", weight: "145", reps: "", done: false, warm: false),
        ]),
        Exercise(name: "Incline Dumbbell Press", note: "Dumbbell · per hand", sets: [
            Set(n: 1, prev: "65 × 10", weight: "65", reps: "", done: false, warm: false),
            Set(n: 2, prev: "65 × 9", weight: "65", reps: "", done: false, warm: false),
            Set(n: 3, prev: "65 × 8", weight: "65", reps: "", done: false, warm: false),
        ]),
    ]

    struct Routine: Identifiable { let id = UUID(); let name: String; let sets: Int; let exercises: Int; let last: String; let minutes: Int }
    static let routines = [
        Routine(name: "Upper A", sets: 18, exercises: 6, last: "Thu", minutes: 62),
        Routine(name: "Lower A", sets: 16, exercises: 5, last: "Fri", minutes: 58),
        Routine(name: "Upper B", sets: 17, exercises: 6, last: "Sat", minutes: 60),
        Routine(name: "Lower B", sets: 15, exercises: 5, last: "Mon", minutes: 55),
    ]

    // the user's behaviours from PRODUCT-DECISIONS (the ones Life modulates).
    static let commandments = [
        "Protein floor: 180 g, every day.",
        "Sleep 7.5 hours or more.",
        "Walk 8–10k steps.",
        "Lift four times a week.",
        "Weigh daily; judge the 7-day average.",
        "No liquid calories.",
        "Pre-decide two meals.",
        "Never punish an overeating day.",
    ]
}
