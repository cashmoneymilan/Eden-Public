import Foundation

struct BodyCompositionSummary {
    let bodyFat: String
    let leanMass: String
    let bmi: String
    let trend: String?

    init?(days: [DayKey: BodyCompositionDay], recentStart: DayKey, through today: DayKey, unit: WeightUnit) {
        let readings = days.filter { $0.key <= today }.sorted { $0.key < $1.key }
        let fatReadings = readings.compactMap { day, reading in reading.bodyFatPercent.map { (day: day, value: $0) } }
        guard let latest = fatReadings.last else { return nil }

        bodyFat = Fmt.one(latest.value)
        leanMass = readings.reversed().lazy.compactMap { $0.value.leanMassLB }.first.map { unit.number($0) } ?? "–"
        bmi = readings.reversed().lazy.compactMap { $0.value.bmi }.first.map(Fmt.one) ?? "–"
        if let first = fatReadings.first(where: { $0.day >= recentStart }), first.day < latest.day,
           let date = Clock.date(fromKey: first.day) {
            trend = "Body fat \(Fmt.one(first.value))% → \(bodyFat)% since \(Fmt.short(date))."
        } else {
            trend = nil
        }
    }
}

struct BodyWeighInRow: Identifiable {
    let id: DayKey
    let date: String
    let bodyFat: String?
    let weight: String

    init?(point: MetricPoint, bodyFatPercent: Double?, unit: WeightUnit) {
        guard let value = point.value else { return nil }
        id = point.day
        date = Fmt.short(point.date)
        bodyFat = bodyFatPercent.map { "\(Fmt.one($0))% fat" }
        weight = unit.show(value)
    }
}

enum WeightTrendText {
    static func rangeChange(latest: Double, first: Double, since date: Date, unit: WeightUnit) -> String {
        "\(unit.show(latest)) · \(unit.delta(latest - first)) since \(Fmt.short(date))"
    }
}
