import Foundation

struct BodyNormal {
    var mean: Double
    var sd: Double
    var lo: Double { mean - sd }
    var hi: Double { mean + sd }
    func note(_ value: Double) -> String { value < lo ? "low" : value > hi ? "high" : "usual" }

    init?(values: [Double]) {
        let values = values.filter(\.isFinite)
        guard values.count >= 7 else { return nil }
        mean = values.reduce(0, +) / Double(values.count)
        let average = mean
        sd = sqrt(values.map { pow($0 - average, 2) }.reduce(0, +) / Double(values.count))
    }
}

extension AppStore {
    func normalRange(_ metric: (BodyDay) -> Double) -> BodyNormal? {
        BodyNormal(values: body.days.filter { $0.day >= clock.key(-30) && $0.day < todayKey }.map(metric).filter { $0 > 0 })
    }
}
