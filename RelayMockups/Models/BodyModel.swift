import Foundation
import Observation

/// One day of body data. Sleep belongs to the night that ended that morning.
struct BodyDay: Codable, Identifiable, Hashable {
    var id: DayKey { day }
    var day: DayKey
    var date: Date
    var weight: Double?          // lb, morning weigh-in
    var sleepHours: Double
    var bedtime: Date
    var wake: Date
    var deep: Double, rem: Double, light: Double, awake: Double   // hours
    var hrv: Double              // ms
    var rhr: Double              // bpm
    var recovery: Double         // 0–100
    var strain: Double           // 0–21 (today: so far)
    var steps: Int               // today: so far
    var burnedKcal: Double? = nil
    var dayComplete: Bool? = nil
    var spo2: Double? = nil
    var skinTempC: Double? = nil
    var respRate: Double? = nil
    var sleepNeedHours: Double? = nil
    var sleepDebtHours: Double? = nil
    var sleepPerformance: Double? = nil
    var disturbances: Int? = nil
    var whoopWorkouts: [WhoopWorkout]? = nil
}

struct WhoopWorkout: Codable, Hashable, Identifiable {
    var id: String
    var start: Date
    var end: Date
    var sport: String
    var strain: Double? = nil
    var kcal: Double? = nil
    var avgHR: Int? = nil
    var maxHR: Int? = nil
    var zoneMinutes: [Double]? = nil
    var distanceMeters: Double? = nil
    /// Where it came from: nil = WHOOP (the default source), "Apple Watch" when only the Watch saw it.
    var source: String? = nil
    var sourceName: String { source ?? "WHOOP" }
}

/// Plan changes approved from the brief (owned by Today/Do). Persisted with the body data.
struct PlanAdjustments: Codable, Equatable {
    /// Day → routine name moved from that day to the next.
    var movedWorkout: [DayKey: String] = [:]
    /// Day → minutes tonight's lights-out was moved earlier.
    var lightsOutEarlier: [DayKey: Int] = [:]
    /// Day → adjustment id answered "Not now".
    var declined: [DayKey: String] = [:]
}

/// A tape-measure reading (generated sample, every Sunday).
struct Measurement: Identifiable, Hashable {
    var id: DayKey { day }
    var day: DayKey
    var date: Date
    var waist: Double            // in
    var chest: Double            // in
}

nonisolated struct WeighIn: Codable, Identifiable, Hashable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var day: DayKey
    var time: Date
    var weight: Double
}

nonisolated struct BodyCompositionDay: Sendable {
    var bodyFatPercent: Double?
    var leanMassLB: Double?
    var bmi: Double?
}

/// Weight, sleep, HRV, RHR, recovery and strain. Generated relative to the real date (deterministic per calendar day),
/// plus any weigh-ins logged in the prototype. Live variants persist mapped days instead of generating them.
@Observable
final class BodyModel {
    /// Oldest → newest, ending today.
    private(set) var days: [BodyDay] = []
    var weighIns: [WeighIn] = []
    /// This device's chosen baseline references an ordinary weigh-in.
    var startingWeighInID: UUID?
    /// Imported scale / Health / Daily Log readings, independent of undoable app weigh-ins.
    var importedWeights: [DayKey: WeighIn]? = nil
    /// Brief adjustments the user approved (move a workout, earlier lights out).
    var plan = PlanAdjustments()
    /// Weekly tape measurements, oldest → newest (generated).
    private(set) var measurements: [Measurement] = []
    private(set) var sampleComposition: [DayKey: BodyCompositionDay] = [:]
    private var generatedFor: DayKey = ""

    let liveMode: Bool

    init(liveMode: Bool = Variant.current.usesLiveData) { self.liveMode = liveMode }
    func setDays(_ days: [BodyDay]) { setChronologicalDays(days.sorted { $0.day < $1.day }) }
    func setChronologicalDays(_ days: [BodyDay]) { self.days = days }

    static let history = 60

    // MARK: Reading

    var today: BodyDay? { days.last }
    @ObservationIgnored private let daysByKey = DerivedValue<[DayKey: BodyDay]>()
    @ObservationIgnored private let latestWeights = DerivedValue<[DayKey: WeighIn]>()
    @ObservationIgnored private let averages = DerivedValue<[(date: Date, value: Double)]>()

    func day(_ key: DayKey) -> BodyDay? {
        daysByKey.read { Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first }) }[key]
    }
    /// Previous 14 calendar days, excluding the reading being compared.
    func skinTempDelta(on key: DayKey) -> Double? {
        guard let current = day(key)?.skinTempC, current.isFinite,
              let date = LiveMapper.date(key),
              let from = LiveMapper.calendar.date(byAdding: .day, value: -14, to: date) else { return nil }
        let first = JSONValue.personDay(from)
        let values = days.filter { $0.day >= first && $0.day < key }
            .compactMap(\.skinTempC).filter(\.isFinite)
        guard values.count >= 5 else { return nil }
        return current - values.reduce(0, +) / Double(values.count)
    }

    func last(_ n: Int) -> [BodyDay] { Array(days.suffix(n)) }

    var startingWeighIn: WeighIn? { weighIns.first { $0.id == startingWeighInID } }

    private static func prefers(_ candidate: WeighIn, over current: WeighIn) -> Bool {
        if candidate.time != current.time { return candidate.time > current.time }
        return (candidate.revision ?? 0) >= (current.revision ?? 0)
    }

    /// Older caches and sample data have a weight on the body day without a measured timestamp.
    private func fallbackWeighIn(_ day: BodyDay) -> WeighIn? {
        day.weight.map { WeighIn(day: day.day, time: day.wake.addingTimeInterval(22 * 60), weight: $0) }
    }

    func weighIn(on key: DayKey, through end: Date = .distantFuture) -> WeighIn? {
        let app = weighIns.filter { $0.day == key && $0.time <= end }.reduce(nil as WeighIn?) { latest, entry in
            if let latest, !Self.prefers(entry, over: latest) { return latest }
            return entry
        }
        if liveMode, let importedWeights {
            guard let imported = importedWeights[key], imported.time <= end else { return app }
            if let app, app.time >= imported.time { return app }
            return imported
        }
        if let app { return app }
        guard let fallback = day(key).flatMap(fallbackWeighIn), fallback.time <= end else { return nil }
        return fallback
    }

    func weight(on key: DayKey) -> Double? { weighIn(on: key)?.weight }

    func latestWeighIn(through end: Date) -> WeighIn? {
        dailyWeighIns(through: end).values.max { $0.time < $1.time }
    }

    private func dailyWeighIns(through end: Date = .distantFuture) -> [DayKey: WeighIn] {
        let imports = liveMode ? importedWeights : nil
        var readings: [DayKey: WeighIn] = imports?.filter { $0.value.time <= end } ?? [:]
        if imports == nil {
            for day in days {
                if let entry = fallbackWeighIn(day), entry.time <= end { readings[day.day] = entry }
            }
        }
        var app: [DayKey: WeighIn] = [:]
        for entry in weighIns where entry.time <= end {
            if let current = app[entry.day], !Self.prefers(entry, over: current) { continue }
            app[entry.day] = entry
        }
        for (day, entry) in app {
            if let imported = imports?[day], imported.time <= end, imported.time > entry.time { continue }
            readings[day] = entry
        }
        return readings
    }
    /// (date, weight) for days with a weight, oldest → newest.
    var weights: [(date: Date, value: Double)] {
        dailyWeighIns().values.sorted { $0.day < $1.day }.compactMap { entry in
            guard let date = Clock.date(fromKey: entry.day) else { return nil }
            return (date, entry.weight)
        }
    }
    /// 7-day trailing average for each weighed day.
    var weightAverage: [(date: Date, value: Double)] {
        averages.read { computeWeightAverage() }
    }

    private func computeWeightAverage() -> [(date: Date, value: Double)] {
        let w = weights
        return w.indices.map { i in
            let slice = w[max(0, i - 6)...i].map(\.value)
            return (w[i].date, slice.reduce(0, +) / Double(slice.count))
        }
    }
    /// Mean and standard deviation over the last n days for a metric ("your normal").
    func normal(_ n: Int = 30, _ metric: (BodyDay) -> Double) -> (mean: Double, sd: Double) {
        let v = last(n).map(metric)
        guard !v.isEmpty else { return (0, 0) }
        let m = v.reduce(0, +) / Double(v.count)
        let sd = sqrt(v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count))
        return (m, sd)
    }

    // MARK: Writing

    func addWeighIn(_ weight: Double, at time: Date) -> WeighIn {
        let w = WeighIn(day: liveMode ? JSONValue.personDay(time) : Clock.key(time), time: time, weight: weight)
        weighIns.append(w)
        return w
    }
    func removeWeighIn(_ id: UUID) { weighIns.removeAll { $0.id == id } }

    // MARK: Generation

    /// Rebuilds the generated series if the day changed. `progress` (0…1) scales today's strain and steps.
    func generate(clock: Clock) {
        guard !liveMode else { return }
        let progress = min(1, max(0, (Double(clock.calendar.component(.hour, from: clock.now)) - 6) / 16))
        days = (0..<Self.history).map { k in
            let offset = k - Self.history + 1
            let date = clock.day(offset)
            let i = Noise.dayIndex(date)
            let weight = 183.5 - 0.068 * Double(i - 210) + 0.9 * Noise.smooth(i, 5.2) * (i % 3 == 0 ? 1 : 0.6)
            let sleep = max(5.6, min(8.6, 7.15 + 0.6 * Noise.smooth(i, 3.3)))
            let wake = clock.calendar.date(bySettingHour: 6, minute: 30 + Int(Noise.rand(i, 2.2) * 14), second: 0, of: date)!
            let deep = sleep * (0.18 + 0.03 * Noise.rand(i, 6.1))
            let rem = sleep * (0.23 + 0.03 * Noise.rand(i, 6.6))
            let awake = 0.35 + 0.15 * abs(Noise.rand(i, 7.2))
            let bed = wake.addingTimeInterval(-(sleep + awake) * 3600)
            let hrv = 40 + 5.5 * Noise.smooth(i, 0.4) + (sleep - 7.15) * 3
            let rhr = 55.5 + 2.2 * Noise.smooth(i, 1.9) - (sleep - 7.15) * 1.2
            let recovery = max(12, min(98, 60 + (hrv - 40) * 3.2 - (rhr - 55.5) * 2.5 + 6 * Noise.rand(i, 2.7)))
            var strain = max(4, min(19, 11.2 + 3.6 * Noise.smooth(i, 0.9)))
            var steps = Int(max(3500, 9000 + 2600 * Noise.smooth(i, 8.8)))
            if offset == 0 { strain *= progress; steps = Int(Double(steps) * progress) }
            let skipWeigh = Noise.rand(i, 4.9) > 0.8   // a missed weigh-in now and then
            return BodyDay(day: Clock.key(date), date: date, weight: skipWeigh ? nil : (weight * 10).rounded() / 10,
                           sleepHours: sleep, bedtime: bed, wake: wake,
                           deep: deep, rem: rem, light: sleep - deep - rem, awake: awake,
                           hrv: hrv.rounded(), rhr: rhr.rounded(), recovery: recovery.rounded(), strain: (strain * 10).rounded() / 10, steps: steps)
        }
        measurements = days.filter { clock.calendar.component(.weekday, from: $0.date) == 1 }.map { d in
            let i = Noise.dayIndex(d.date)
            return Measurement(day: d.day, date: d.date,
                               waist: ((35.9 - 0.012 * Double(i - 210) + 0.15 * Noise.rand(i, 3.9)) * 10).rounded() / 10,
                               chest: ((41.2 + 0.1 * Noise.rand(i, 5.3)) * 10).rounded() / 10)
        }
        sampleComposition = Dictionary(uniqueKeysWithValues: days.enumerated().compactMap { index, day in
            guard let weight = day.weight else { return nil }
            let fat = 30.5 - 0.045 * Double(index) + 0.4 * Noise.smooth(Noise.dayIndex(day.date), 4.9)
            return (day.day, BodyCompositionDay(bodyFatPercent: fat, leanMassLB: weight * (1 - fat / 100),
                                                bmi: WeightUnit.kg.value(weight) / (1.70 * 1.70)))
        })
        generatedFor = clock.todayKey
    }
    func generateIfNeeded(clock: Clock) { if generatedFor != clock.todayKey { generate(clock: clock) } }

    // MARK: Persistence

    struct Data: Codable {
        var weighIns: [WeighIn]
        var plan: PlanAdjustments?
        var days: [BodyDay]? = nil
        var importedWeights: [DayKey: WeighIn]? = nil
        var startingWeighInID: UUID? = nil
    }
    var data: Data {
        Data(weighIns: weighIns, plan: plan, days: liveMode ? days : nil, importedWeights: liveMode ? importedWeights : nil,
             startingWeighInID: startingWeighInID)
    }
    func load(_ d: Data) {
        importedWeights = d.importedWeights
        weighIns = d.weighIns
        startingWeighInID = d.startingWeighInID
        plan = d.plan ?? PlanAdjustments()
        if liveMode { setDays(d.days ?? []) }
    }

    func seed(clock: Clock) {
        weighIns = []
        startingWeighInID = nil
        plan = PlanAdjustments()
        generate(clock: clock)
    }
}
