import Foundation

/// Exploratory associations, not recommendations. Inputs are snapshots; no store, clock or I/O is read here.
enum RecoveryDrivers {
    static let footer = "Patterns in your own data, not proof of cause."
    static let emptyMessage = "Not enough nights yet. Eden needs about three weeks of WHOOP data with and without a habit."
    static let alcoholWords: Set<String> = [
        "beer", "wine", "vodka", "whisky", "whiskey", "gin", "rum", "tequila",
        "cocktail", "cider", "sake", "prosecco", "champagne"
    ]

    struct Reading {
        var date: Date
        var recovery: Double
    }

    struct Behaviour {
        var id: String
        var title: String
        /// Calendar-day starts. An absent day is unknown, not a negative observation.
        var days: [Date: Bool]
    }

    struct Driver: Equatable {
        var behaviour: String
        var label: String
        var withMean: Double
        var withoutMean: Double
        var diff: Double
        var nWith: Int
        var nWithout: Int
    }

    static func containsAlcohol(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter }.map(String.init)
        return words.contains { alcoholWords.contains($0) }
    }

    /// The trailing 90 calendar days, including `through`, with at most one valid recovery per morning.
    /// Calendar arithmetic preserves D-1 pairing across DST; missing mornings are never bridged.
    static func compute(readings: [Reading], behaviours: [Behaviour], through: Date, calendar: Calendar) -> [Driver] {
        let end = calendar.startOfDay(for: through)
        guard let start = calendar.date(byAdding: .day, value: -89, to: end) else { return [] }
        var mornings: [Date: Double] = [:]
        for reading in readings where reading.recovery.isFinite && (0...100).contains(reading.recovery) {
            let day = calendar.startOfDay(for: reading.date)
            if day >= start && day <= end { mornings[day] = reading.recovery }
        }
        let pairs = mornings.keys.sorted().compactMap { morning -> (Date, Double)? in
            guard let previous = calendar.date(byAdding: .day, value: -1, to: morning),
                  let recovery = mornings[morning] else { return nil }
            return (previous, recovery)
        }
        let drivers = behaviours.compactMap { behaviour -> Driver? in
            var with: [Double] = [], without: [Double] = []
            for (day, recovery) in pairs {
                guard let present = behaviour.days[day] else { continue }
                if present { with.append(recovery) } else { without.append(recovery) }
            }
            guard with.count >= 6, without.count >= 6 else { return nil }
            let a = moments(with), b = moments(without)
            let diff = a.mean - b.mean
            guard abs(diff) >= 4 else { return nil }
            let va = a.variance / Double(with.count), vb = b.variance / Double(without.count)
            let variance = va + vb
            let p: Double
            if variance == 0 {
                // Two different constant groups: the limiting Welch probability is zero.
                p = 0
            } else {
                let df = variance * variance / (va * va / Double(with.count - 1) + vb * vb / Double(without.count - 1))
                p = twoSidedProbability(t: abs(diff) / sqrt(variance), degreesOfFreedom: df)
            }
            guard p.isFinite, p < 0.1 else { return nil }
            let signed = (diff > 0 ? "+" : "−") + String(Int(abs(diff).rounded()))
            return Driver(behaviour: behaviour.id,
                          label: "\(behaviour.title): \(signed) recovery the next morning (\(with.count) nights vs \(without.count))",
                          withMean: a.mean, withoutMean: b.mean, diff: diff, nWith: with.count, nWithout: without.count)
        }
        return Array(drivers.sorted {
            abs($0.diff) == abs($1.diff) ? $0.behaviour < $1.behaviour : abs($0.diff) > abs($1.diff)
        }.prefix(5))
    }

    private static func moments(_ values: [Double]) -> (mean: Double, variance: Double) {
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        return (mean, variance)
    }

    /// Student's two-sided tail: I_(df / (df + t²))(df/2, 1/2).
    /// Uses the regularized incomplete beta, not a normal approximation at small sample sizes.
    static func twoSidedProbability(t: Double, degreesOfFreedom df: Double) -> Double {
        guard df.isFinite, df > 0, !t.isNaN else { return .nan }
        let x = df / (df + t * t)
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let a = df / 2, b = 0.5
        let factor = exp(lgamma(a + b) - lgamma(a) - lgamma(b) + a * log(x) + b * log1p(-x))
        let probability: Double
        if x < (a + 1) / (a + b + 2) {
            probability = factor * betaFraction(a, b, x) / a
        } else {
            probability = 1 - factor * betaFraction(b, a, 1 - x) / b
        }
        return probability.isFinite ? min(1, max(0, probability)) : .nan
    }

    /// Modified Lentz continued fraction for the incomplete beta. Fail closed if it doesn't converge.
    private static func betaFraction(_ a: Double, _ b: Double, _ x: Double) -> Double {
        func nonzero(_ value: Double) -> Double {
            abs(value) < 1e-300 ? (value < 0 ? -1e-300 : 1e-300) : value
        }
        let sum = a + b
        var c = 1.0
        var d = 1 / nonzero(1 - sum * x / (a + 1))
        var result = d
        for m in 1...200 {
            let n = Double(m), twice = 2 * n
            let even = n * (b - n) * x / ((a + twice - 1) * (a + twice))
            d = 1 / nonzero(1 + even * d)
            c = nonzero(1 + even / c)
            result *= d * c
            let odd = -(a + n) * (sum + n) * x / ((a + twice) * (a + twice + 1))
            d = 1 / nonzero(1 + odd * d)
            c = nonzero(1 + odd / c)
            let delta = d * c
            result *= delta
            if abs(delta - 1) < 3e-14 { return result }
        }
        return .nan
    }
}
