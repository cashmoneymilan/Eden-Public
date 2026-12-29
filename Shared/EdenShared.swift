import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

// Compiled into both the app and the EdenWidgets extension (docs/design/widgets/widgets.html).
// The app writes `EdenSnapshot` into the shared App Group; widgets only read it.

nonisolated enum WeightConversion {
    static let kilogramsPerPound = 0.45359237
}

nonisolated enum EdenShared {
    /// From Info.plist `LifeAppGroup`; nil in builds without the App Group entitlement (sample variants).
    static var groupID: String? {
        (Bundle.main.object(forInfoDictionaryKey: "LifeAppGroup") as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    static var container: URL? {
        groupID.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    static let widgetKinds = ["eden.recovery", "eden.today", "eden.quicklog", "eden.day", "eden.lock"]
    static let urlScheme = "eden-preview"

    static func read() -> EdenSnapshot? {
        guard let url = container?.appendingPathComponent("snapshot.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(EdenSnapshot.self, from: data)
    }

    static func write(_ snapshot: EdenSnapshot) {
        guard let url = container?.appendingPathComponent("snapshot.json"),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Everything a widget shows, already worded. Numbers are display-ready so the extension needs no app logic.
nonisolated struct EdenSnapshot: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var title: String
        var time: String?
        var overdue: Bool = false
    }
    var updatedAt: Date
    var signedIn: Bool
    var appName: String
    var coachName: String

    // Recovery (WHOOP's own number) or, without WHOOP, last night's sleep from Apple Health.
    var recovery: Double?
    var recoverySource: String?      // "WHOOP"
    var sleepHours: Double?
    var hrv: Double?
    var hrvNote: String?             // "usual", "low", "high"

    // Food today.
    var kcal: Double
    var kcalTarget: Double
    var protein: Double
    var proteinTarget: Double
    var carbs: Double
    var carbsTarget: Double
    var fat: Double
    var fatTarget: Double

    var daybreakAccessUntil: Date? = nil
    func daybreakLocked(at date: Date) -> Bool { daybreakAccessUntil.map { $0 <= date } ?? false }
    var briefLine: String?
    var next: [Item]

    // Quick log.
    var usualMealName: String?       // "eggs & toast"
    var usualMealLabel: String?      // "Usual breakfast"
    var supplementsDue: Int
    var supplementsLabel: String?    // "Evening supps"
    var lastWeight: Double?
    var weightUnit: String? = nil
    var weightSymbol: String { weightUnit == "kg" ? "kg" : "lb" }
    func weightValue(_ lb: Double) -> Double { weightSymbol == "kg" ? lb * WeightConversion.kilogramsPerPound : lb }
    func weightText(_ lb: Double) -> String { String(format: "%.1f", weightValue(lb)) + " " + weightSymbol }
    func weightTrendText(_ lb: Double) -> String {
        String(format: "%+.1f", weightValue(lb)).replacingOccurrences(of: "-", with: "−") + " " + weightSymbol + " a week"
    }

    // Added for the second widget set; optional so older snapshots still decode.
    struct Supplement: Codable, Equatable, Sendable, Identifiable { var id: String; var name: String; var time: String?; var taken: Bool; var at: Date? = nil }
    var supplements: [Supplement]? = nil
    var weekSessions: Int? = nil
    var weekTarget: Int? = nil
    var streakWeeks: Int? = nil
    var weekDays: [Bool]? = nil            // Mon…Sun, trained
    var nextRoutine: String? = nil
    var workoutActive: Bool? = nil
    var steps: Double? = nil
    var stepsTarget: Double? = nil
    var strain: Double? = nil
    var weights: [Double]? = nil          // last 30 days, oldest first (gaps dropped)
    var weightTrendPerWeek: Double? = nil
    var nextDoseName: String? = nil
    var nextDoseWhen: String? = nil       // "Thursday · in 2 days"
    var lastSite: String? = nil
    var verdict: String? = nil
    var priorities: [String]? = nil
    // Times for the Now widget and Smart Stack relevance (EdenMoments.swift).
    var trainingAt: Date? = nil            // usual start of today's due lift
    var windDownAt: Date? = nil
    var lightsOutAt: Date? = nil
    var doseAt: Date? = nil

    var kcalLeft: Double { max(0, kcalTarget - kcal) }
    var proteinLeft: Double { max(0, proteinTarget - protein) }
    var isStale: Bool { Date().timeIntervalSince(updatedAt) > 2 * 3600 }

    static let placeholder = EdenSnapshot(
        updatedAt: .now, signedIn: true, appName: "Eden", coachName: "Eden",
        recovery: 58, recoverySource: "WHOOP", sleepHours: 6.87, hrv: 61, hrvNote: "usual",
        kcal: 1270, kcalTarget: 2000, protein: 112, proteinTarget: 180, carbs: 131, carbsTarget: 220, fat: 38, fatTarget: 65,
        briefLine: "Recovery's middling, so keep Upper B honest and get protein in early.",
        next: [Item(id: "w", title: "Upper B", time: "5:15 PM"), Item(id: "s", title: "Magnesium, Zinc, D3", time: "8:00 PM")],
        usualMealName: "eggs & toast", usualMealLabel: "Usual breakfast", supplementsDue: 3, supplementsLabel: "Evening supps",
        lastWeight: 182.4,
        supplements: [.init(id: "b12", name: "B12", time: "8:00 AM", taken: true), .init(id: "creatine", name: "Creatine", time: "8:00 AM", taken: true),
                      .init(id: "mag", name: "Magnesium", time: "9:30 PM", taken: false), .init(id: "zinc", name: "Zinc", time: "9:30 PM", taken: false),
                      .init(id: "d3", name: "D3", time: "9:30 PM", taken: false)],
        weekSessions: 2, weekTarget: 4, streakWeeks: 9, weekDays: [true, false, true, false, false, false, false], nextRoutine: "Upper B",
        workoutActive: false, steps: 6240, stepsTarget: 8000, strain: 9.4,
        weights: [186.2, 186.0, 185.8, 186.1, 185.4, 185.0, 185.3, 184.9, 184.6, 184.8, 184.2, 184.0, 183.9, 184.1, 183.6, 183.4, 183.5, 183.0, 182.9, 183.1, 182.6, 182.4],
        weightTrendPerWeek: -0.9, nextDoseName: "Tirzepatide", nextDoseWhen: "Thursday · in 2 days", lastSite: "Left abdomen",
        verdict: "Pace yourself", priorities: ["Protein to 180 g, front-load it", "Upper B around 5:15", "Lights out by 10:45"])
}

nonisolated enum WorkoutRestAdjustment {
    case shorten, extend

    static let step = 15
    var seconds: TimeInterval { TimeInterval(self == .shorten ? -Self.step : Self.step) }
    var label: String { "\(self == .shorten ? "−" : "+")\(Self.step)" }
}

#if canImport(ActivityKit)
/// The live workout on the Lock Screen and in the Dynamic Island.
nonisolated struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var restEndsAt: Date?        // nil = not resting
        var restDuration: Double
        var exercise: String         // current exercise
        var setLabel: String         // "Set 3 of 4"
        var nextLine: String?        // "185 lb × 6 · last time 185 × 6"
        var startedAt: Date
    }
    var routine: String
}
#endif
