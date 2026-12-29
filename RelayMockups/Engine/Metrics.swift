import SwiftUI

// Every number the chat engine shows or tells the model comes from here: one place that reads the sample store
// per metric and day. Missing data stays nil (never zero), and today's partial values are marked.

enum Metric: String, Codable, CaseIterable, Identifiable {
    case weight, sleep, hrv, rhr, recovery, strain, steps, calories, protein, carbs, fat, burned, spo2, respRate, skinTemp

    var id: String { rawValue }

    /// Accepts the model's loose spellings ("resting heart rate", "kcal", "sleep_hours").
    init?(loose raw: String) {
        let s = raw.lowercased().replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        switch s {
        case "weight", "body weight", "bodyweight", "scale": self = .weight
        case "sleep", "sleep hours", "sleep duration", "asleep": self = .sleep
        case "hrv", "heart rate variability": self = .hrv
        case "rhr", "resting heart rate", "resting hr", "heart rate": self = .rhr
        case "recovery", "readiness": self = .recovery
        case "strain", "day strain": self = .strain
        case "steps", "step count", "walking": self = .steps
        case "calories", "kcal", "energy", "calorie", "intake": self = .calories
        case "burned", "calories burned", "burn", "energy out", "tdee": self = .burned
        case "blood oxygen", "spo2", "oxygen": self = .spo2
        case "resprate", "resp rate", "respiratory rate", "breathing", "breathing rate": self = .respRate
        case "skintemp", "skin temp", "skin temperature", "temperature": self = .skinTemp
        case "protein": self = .protein
        case "carbs", "carbohydrates", "carb": self = .carbs
        case "fat", "fats": self = .fat
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .burned: return "Calories burned"
        case .spo2: return "Blood oxygen"
        case .respRate: return "Breathing rate"
        case .skinTemp: return "Skin temp vs normal"
        case .weight: return "Weight"
        case .sleep: return "Sleep"
        case .hrv: return "HRV"
        case .rhr: return "Resting heart rate"
        case .recovery: return "Recovery"
        case .strain: return "Strain"
        case .steps: return "Steps"
        case .calories: return "Calories"
        case .protein: return "Protein"
        case .carbs: return "Carbs"
        case .fat: return "Fat"
        }
    }

    /// Short label for tiles and table headers.
    var short: String {
        switch self {
        case .rhr: return "RHR"
        case .calories, .burned: return "kcal"
        default: return title
        }
    }

    var unit: String {
        switch self {
        case .respRate: return "/min"
        case .skinTemp: return "°C"
        case .weight: return "lb"
        case .sleep: return "h"
        case .hrv: return "ms"
        case .rhr: return "bpm"
        case .recovery, .spo2: return "%"
        case .strain: return ""
        case .steps: return "steps"
        case .calories, .burned: return "kcal"
        case .protein, .carbs, .fat: return "g"
        }
    }

    func displayUnit(_ weightUnit: WeightUnit) -> String { self == .weight ? weightUnit.symbol : unit }

    var symbol: String {
        switch self {
        case .weight: return "scalemass"
        case .sleep: return "moon"
        case .hrv, .rhr: return "waveform.path.ecg"
        case .recovery: return "bolt.heart"
        case .strain, .burned: return "flame"
        case .spo2, .respRate: return "lungs"
        case .skinTemp: return "thermometer.medium"
        case .steps: return "figure.walk"
        case .calories, .protein, .carbs, .fat: return "fork.knife"
        }
    }

    var isFood: Bool { [.calories, .protein, .carbs, .fat].contains(self) }

    enum Family: String { case body, food }
    var family: Family { isFood ? .food : .body }

    /// How the chart draws it: bars for daily totals, a line over "your normal" for overnight metrics.
    enum Style { case bars, line, weight }
    var style: Style {
        switch self {
        case .weight: return .weight
        case .hrv, .rhr, .recovery, .spo2, .respRate, .skinTemp: return .line
        default: return .bars
        }
    }

    /// Higher is better (for "good" deltas). nil = neutral.
    var higherIsBetter: Bool? {
        switch self {
        case .sleep, .hrv, .recovery, .steps, .protein: return true
        case .rhr: return false
        default: return nil
        }
    }

    func color(_ look: Look, value: Double? = nil) -> Color {
        switch self {
        case .calories: return Domain.calories(look)
        case .protein: return Domain.protein(look)
        case .carbs: return Domain.carbs(look)
        case .fat: return Domain.fat(look)
        case .sleep: return Domain.sleep(look)
        case .strain: return Domain.strain(look)
        case .recovery: return Domain.recovery(value ?? 70, look)
        case .weight, .hrv, .rhr, .steps, .burned, .spo2, .respRate, .skinTemp: return look.ink
        }
    }

    /// Formats a value for display ("7h 24m", "182.4", "9,120").
    func format(_ v: Double, weightUnit: WeightUnit = .lb) -> String {
        if self == .weight { return weightUnit.number(v) }
        switch self {
        case .sleep: return Fmt.hm(v)
        case .skinTemp: return String(format: "%+.1f°", v)
        case .weight, .strain, .spo2, .respRate: return Fmt.one(v)
        default: return Fmt.n(v)
        }
    }

    /// Value with its unit, for sentences and tiles.
    func formatWithUnit(_ v: Double, weightUnit: WeightUnit = .lb) -> String {
        if self == .weight { return weightUnit.show(v) }
        switch self {
        case .sleep: return Fmt.hm(v)
        case .strain: return Fmt.one(v)
        case .recovery, .spo2: return "\(format(v))%"
        case .skinTemp: return "\(format(v))C"
        default: return "\(format(v)) \(unit)"
        }
    }

    /// Days of history the sample store holds for this metric.
    var historyDays: Int { isFood ? 14 : BodyModel.history }
}

struct MetricPoint: Identifiable, Hashable {
    var id: DayKey { day }
    var day: DayKey
    var date: Date
    var value: Double?
    /// Today's value so far (strain, steps, food) or a day still being logged.
    var partial = false
}

struct MetricStats: Hashable {
    var count: Int
    var mean: Double
    var min: (day: DayKey, value: Double)?
    var max: (day: DayKey, value: Double)?
    var latest: (day: DayKey, value: Double, partial: Bool)?

    static func == (a: MetricStats, b: MetricStats) -> Bool { a.count == b.count && a.mean == b.mean }
    func hash(into h: inout Hasher) { h.combine(count); h.combine(mean) }
}

extension AppStore {
    /// One metric's value on a day. nil = no data for that day.
    func metricValue(_ m: Metric, on key: DayKey) -> (value: Double, partial: Bool)? {
        let isToday = key == todayKey
        if m.isFood {
            let es = foodSoFar(key)
            guard !es.isEmpty else { return nil }
            let t = totalsSoFar(key)
            let v: Double
            switch m {
            case .calories: v = t.kcal
            case .protein: v = t.protein
            case .carbs: v = t.carbs
            default: v = t.fat
            }
            return (v, isToday)
        }
        if m == .weight {
            return body.weighIn(on: key, through: isToday ? now : .distantFuture).map { ($0.weight, false) }
        }
        if personal {
            if m == .recovery, let score = whoopScores[key] { return (score, false) }
            if m == .sleep, let hours = healthNights[key] { return (hours, false) }
            if m == .hrv, let value = healthHRV[key] { return (value, false) }
            if m == .steps, let steps = healthSteps.days[key] { return (Double(steps), isToday) }
        }
        guard let d = body.day(key) else { return nil }
        switch m {
        case .burned: return d.burnedKcal.map { ($0, isToday) }
        case .spo2: return d.spo2.map { ($0, false) }
        case .respRate: return d.respRate.map { ($0, false) }
        case .skinTemp: return body.skinTempDelta(on: key).map { ($0, false) }
        case .sleep: return (d.sleepHours, false)
        case .hrv: return (d.hrv, false)
        case .rhr: return (d.rhr, false)
        case .recovery: return (d.recovery, false)
        case .strain: return (d.strain, isToday)
        case .steps: return (Double(d.steps), isToday)
        default: return nil
        }
    }

    /// `days` points ending today (offset 0) or earlier, oldest first.
    func metricSeries(_ m: Metric, days: Int, endingOffset: Int = 0) -> [MetricPoint] {
        let n = max(1, min(days, 90))
        return (0..<n).map { i in
            let offset = endingOffset - (n - 1 - i)
            let date = clock.day(offset)
            let key = Clock.key(date)
            let v = metricValue(m, on: key)
            return MetricPoint(day: key, date: date, value: v?.value, partial: v?.partial ?? false)
        }
    }

    /// Mean excludes partial (today-so-far) values so a half-done day doesn't drag the average.
    func metricStats(_ points: [MetricPoint]) -> MetricStats {
        let full = points.compactMap { p in p.value.flatMap { p.partial ? nil : (p.day, $0) } }
        let mean = full.isEmpty ? 0 : full.map(\.1).reduce(0, +) / Double(full.count)
        let mn = full.min { $0.1 < $1.1 }
        let mx = full.max { $0.1 < $1.1 }
        let latest = points.last { $0.value != nil }.map { ($0.day, $0.value!, $0.partial) }
        return MetricStats(count: full.count, mean: mean,
                           min: mn.map { ($0.0, $0.1) }, max: mx.map { ($0.0, $0.1) }, latest: latest)
    }

    /// The target that applies to a metric, if the user's plan has one.
    func metricTarget(_ m: Metric) -> Double? {
        let t = todayTargets
        switch m {
        case .calories: return t.kcal
        case .protein: return t.protein
        case .carbs: return t.carbs
        case .fat: return t.fat
        case .sleep: return PlanTargets.sleepHours
        case .steps: return PlanTargets.steps
        default: return nil
        }
    }

    /// "Your normal": mean ± sd over the 30 days before today, for overnight metrics.
    func metricNormal(_ m: Metric) -> (lo: Double, hi: Double, mean: Double)? {
        switch m {
        case .hrv: let n = normal { $0.hrv }; return (n.lo, n.hi, n.mean)
        case .rhr: let n = normal { $0.rhr }; return (n.lo, n.hi, n.mean)
        case .recovery: let n = normal { $0.recovery }; return (n.lo, n.hi, n.mean)
        case .sleep: let n = normal { $0.sleepHours }; return (n.lo, n.hi, n.mean)
        default: return nil
        }
    }
}
