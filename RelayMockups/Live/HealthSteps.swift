import Foundation
import Observation
import HealthKit

@MainActor @Observable
final class LiveHealthSteps {
    private(set) var days: [DayKey: Int] = [:]
    /// Latest body-mass reading per day from Apple Health (lb), e.g. synced by the RENPHO app. Independent of the Mac bridge.
    private(set) var weights: [DayKey: (at: Date, lb: Double)] = [:]
    /// Latest reading for each scale metric per day over the last 60 days.
    private(set) var bodyComposition: [DayKey: BodyCompositionDay] = [:]
    /// Workouts recorded on the Apple Watch itself (not copies other apps, like WHOOP, write into Health).
    /// WHOOP stays the main source; these only fill in where WHOOP saw nothing.
    private(set) var watchWorkouts: [WhoopWorkout] = []
    /// Latest cardio fitness (VO2 max) estimate from the Watch, ml/kg/min.
    private(set) var vo2Max: (at: Date, value: Double)?
    /// When Life last read Apple Health (Settings shows it, so a quiet Health is visible).
    private(set) var lastRead: Date?
    @ObservationIgnored let health = HKHealthStore()
    @ObservationIgnored private var weightObserver: HKObserverQuery?
    @ObservationIgnored private var weightReadGeneration = 0
    @ObservationIgnored private let refreshPass = RefreshCoalescer()
    // v4 adds body fat, lean mass and BMI to the existing reads.
    private static let requestedKey = "eden-health-read-requested-v5"
    @ObservationIgnored private var requested = UserDefaults.standard.bool(forKey: LiveHealthSteps.requestedKey)

    #if DEBUG
    func setForTesting(watchWorkouts: [WhoopWorkout], vo2Max: (at: Date, value: Double)? = nil) {
        self.watchWorkouts = watchWorkouts; self.vo2Max = vo2Max
    }
    #endif

    func refresh(now: Date, observationDate: (@MainActor () -> Date?)? = nil,
                 weightsChanged: (@MainActor () -> Void)? = nil) async {
        await refreshPass.run { await self.read(now: now, observationDate: observationDate, weightsChanged: weightsChanged) }
    }

    private func read(now: Date, observationDate: (@MainActor () -> Date?)?, weightsChanged: (@MainActor () -> Void)?) async {
        guard (Variant.current.usesLiveData || (AppIdentity.isPublic && UserDefaults.standard.bool(forKey: "eden.health.read"))), HKHealthStore.isHealthDataAvailable() else { return }
        let type = HKQuantityType(.stepCount)
        if !requested, !LaunchArgs.has("--no-permission-prompts") {
            requested = true
            UserDefaults.standard.set(true, forKey: Self.requestedKey)
            let read: Set<HKObjectType> = [type, HKQuantityType(.bodyMass), HKObjectType.workoutType(),
                HKQuantityType(.bodyFatPercentage), HKQuantityType(.leanBodyMass), HKQuantityType(.bodyMassIndex),
                HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKQuantityType(.vo2Max),
                HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling), HKCategoryType(.sleepAnalysis), HKQuantityType(.heartRateVariabilitySDNN)]
            do { try await health.requestAuthorization(toShare: [], read: read) } catch { return }
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -59, to: today) else { return }
        if let observationDate, let weightsChanged {
            observeWeights(now: observationDate, changed: weightsChanged)
        }
        await refreshWeights(now: now, changed: weightsChanged)
        await refreshBodyComposition(now: now)
        if let totals = await Self.dailyTotals(health, type: type, start: start, today: today, now: now) { days = totals }
        if let w = await Self.watchWorkouts(health, start: start, now: now) { watchWorkouts = w }
        vo2Max = await Self.latestVO2Max(health, now: now)
        lastRead = now
    }

    private func observeWeights(now: @escaping @MainActor () -> Date?, changed: @escaping @MainActor () -> Void) {
        guard weightObserver == nil else { return }
        let observer = HKObserverQuery(sampleType: HKQuantityType(.bodyMass), predicate: nil) { [weak self] _, done, error in
            guard error == nil else { done(); return }
            let completion = ObserverCompletion(call: done)
            Task { @MainActor in
                defer { completion.call() }
                guard let self, let date = now() else { return }
                await self.refreshWeights(now: date, changed: changed)
            }
        }
        weightObserver = observer
        health.execute(observer)
    }

    /// HealthKit's escaping callback can be acknowledged asynchronously once the read finishes.
    private nonisolated struct ObserverCompletion: @unchecked Sendable {
        let call: HKObserverQueryCompletionHandler
    }

    private func refreshWeights(now: Date, changed: (@MainActor () -> Void)?) async {
        weightReadGeneration += 1
        let generation = weightReadGeneration
        guard let readings = await Self.bodyMass(health, now: now), generation == weightReadGeneration else { return }
        weights = readings
        changed?()
    }

    nonisolated private static func watchWorkouts(_ health: HKHealthStore, start: Date, now: Date) async -> [WhoopWorkout]? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: predicate, limit: 300,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, error in
                guard error == nil, let workouts = samples as? [HKWorkout] else { continuation.resume(returning: nil); return }
                let out = workouts.filter { $0.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier && (AppIdentity.isPublic || isFromWatch($0)) }.map { w -> WhoopWorkout in
                    let hr = w.statistics(for: HKQuantityType(.heartRate))
                    let bpm = HKUnit.count().unitDivided(by: .minute())
                    let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
                    let meters = [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling)]
                        .compactMap { w.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }.first
                    return WhoopWorkout(id: "watch-" + w.uuid.uuidString, start: w.startDate, end: w.endDate,
                        sport: sportName(w.workoutActivityType), strain: nil, kcal: kcal.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
                        avgHR: hr?.averageQuantity().map { Int($0.doubleValue(for: bpm).rounded()) },
                        maxHR: hr?.maximumQuantity().map { Int($0.doubleValue(for: bpm).rounded()) },
                        zoneMinutes: nil, distanceMeters: meters.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }, source: isFromWatch(w) ? "Apple Watch" : w.sourceRevision.source.name)
                }
                continuation.resume(returning: out)
            }
            health.execute(query)
        }
    }

    /// Recorded on an Apple Watch: WHOOP, Strava and others also write workouts into Health; those are skipped.
    nonisolated private static func isFromWatch(_ sample: HKSample) -> Bool {
        (sample.sourceRevision.productType ?? "").hasPrefix("Watch")
            || sample.device?.model == "Watch"
    }

    nonisolated private static func latestVO2Max(_ health: HKHealthStore, now: Date) async -> (at: Date, value: Double)? {
        await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKQuantityType(.vo2Max), predicate: nil, limit: 1,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, samples, _ in
                guard let s = (samples as? [HKQuantitySample])?.first else { continuation.resume(returning: nil); return }
                let unit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
                let v = s.quantity.doubleValue(for: unit)
                continuation.resume(returning: v.isFinite && v > 10 && v < 100 ? (s.startDate, v) : nil)
            }
            health.execute(query)
        }
    }

    nonisolated static func sportName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength"
        case .walking: return "Walking"
        case .running: return "Running"
        case .cycling: return "Cycling"
        case .swimming: return "Swimming"
        case .hiking: return "Hiking"
        case .highIntensityIntervalTraining: return "HIIT"
        case .yoga: return "Yoga"
        case .soccer: return "Soccer"
        case .basketball: return "Basketball"
        case .tennis: return "Tennis"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        case .stairClimbing, .stairs: return "Stairs"
        case .coreTraining: return "Core"
        case .crossTraining, .mixedCardio: return "Cardio"
        case .boxing, .kickboxing: return "Boxing"
        case .dance, .cardioDance, .socialDance: return "Dance"
        case .cooldown, .flexibility: return "Stretching"
        default: return "Workout"
        }
    }

    private func refreshBodyComposition(now: Date) async {
        let calendar = PersonZone.calendar
        guard let start = calendar.date(byAdding: .day, value: -59, to: calendar.startOfDay(for: now)) else { return }
        async let fat = Self.dailyQuantities(health, type: .bodyFatPercentage, unit: .percent(), start: start, now: now)
        async let lean = Self.dailyQuantities(health, type: .leanBodyMass, unit: .pound(), start: start, now: now)
        async let bmi = Self.dailyQuantities(health, type: .bodyMassIndex, unit: .count(), start: start, now: now)
        let (fatReadings, leanReadings, bmiReadings) = await (fat, lean, bmi)
        var readings: [DayKey: BodyCompositionDay] = [:]
        for (day, reading) in fatReadings ?? [:] {
            readings[day, default: BodyCompositionDay()].bodyFatPercent = reading.value * 100
        }
        for (day, reading) in leanReadings ?? [:] {
            readings[day, default: BodyCompositionDay()].leanMassLB = reading.value
        }
        for (day, reading) in bmiReadings ?? [:] {
            readings[day, default: BodyCompositionDay()].bmi = reading.value
        }
        bodyComposition = readings
    }

    nonisolated private static func bodyMass(_ health: HKHealthStore, now: Date) async -> [DayKey: (at: Date, lb: Double)]? {
        await dailyQuantities(health, type: .bodyMass, unit: .pound(), start: nil, now: now)?
            .mapValues { (at: $0.at, lb: $0.value) }
    }

    nonisolated static func dailyQuantities(
        _ health: HKHealthStore, type: HKQuantityTypeIdentifier, unit: HKUnit, start: Date?, now: Date
    ) async -> [DayKey: (at: Date, value: Double)]? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKQuantityType(type), predicate: predicate, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, samples, error in
                guard error == nil, let samples = samples as? [HKQuantitySample] else { continuation.resume(returning: nil); return }
                continuation.resume(returning: quantitiesByDay(newestFirst: samples, unit: unit))
            }
            health.execute(query)
        }
    }

    nonisolated static func weightsByDay(newestFirst samples: [HKQuantitySample]) -> [DayKey: (at: Date, lb: Double)] {
        quantitiesByDay(newestFirst: samples, unit: .pound()).mapValues { (at: $0.at, lb: $0.value) }
    }

    nonisolated static func quantitiesByDay(newestFirst samples: [HKQuantitySample], unit: HKUnit) -> [DayKey: (at: Date, value: Double)] {
        var readings: [DayKey: (at: Date, value: Double)] = [:]
        for sample in samples {
            let day = JSONValue.personDay(sample.startDate)
            guard readings[day] == nil else { continue }
            let value = sample.quantity.doubleValue(for: unit)
            guard value.isFinite, value > 0 else { continue }
            readings[day] = (sample.startDate, value)
        }
        return readings
    }

    /// HealthKit calls back on its own queue, so this must not be main-actor isolated.
    nonisolated private static func dailyTotals(_ health: HKHealthStore, type: HKQuantityType,
                                                start: Date, today: Date, now: Date) async -> [DayKey: Int]? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                options: .cumulativeSum, anchorDate: today, intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, results, error in
                guard error == nil, let results else { continuation.resume(returning: nil); return }
                var totals: [DayKey: Int] = [:]
                results.enumerateStatistics(from: start, to: now) { statistic, _ in
                    if let count = statistic.sumQuantity()?.doubleValue(for: .count()), count.isFinite,
                       count >= 0, count < Double(Int.max) {
                        totals[JSONValue.personDay(statistic.startDate)] = Int(count)
                    }
                }
                continuation.resume(returning: totals)
            }
            health.execute(query)
        }
    }
}
