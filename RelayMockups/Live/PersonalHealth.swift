import SwiftUI
import HealthKit

extension AppStore {
    static func sleepHours(_ intervals: [DateInterval]) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        var last: Date?
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            let from = max(last ?? interval.start, interval.start)
            guard interval.end > from else { continue }
            // Anchor the night to the morning, including sleep stages before midnight.
            let day = PersonZone.day(PersonZone.calendar.date(byAdding: .hour, value: 6, to: interval.end) ?? interval.end)
            result[day, default: 0] += interval.end.timeIntervalSince(from) / 3600
            last = interval.end
        }
        return result
    }

    func readPersonalHealth() async {
        guard personal, HKHealthStore.isHealthDataAvailable() else { return }
        let end = now
        let start = Calendar.current.date(byAdding: .day, value: -30, to: end)
        await healthSteps.refresh(now: end)
        body.importedWeights = LiveMapper.importedWeights(.null, healthWeights: healthSteps.weights)
        let health = healthSteps.health
        let values = await LiveHealthSteps.dailyQuantities(health, type: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), start: start, now: end)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)], sortDescriptors: [])
        let samples = (try? await descriptor.result(for: health)) ?? []
        guard UserDefaults.standard.bool(forKey: "eden.health.read") else { return }
        healthHRV = values?.mapValues { $0.value } ?? [:]
        healthNights = Self.sleepHours(samples.compactMap { sample in
            guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  [.asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM].contains(stage) else { return nil }
            return DateInterval(start: sample.startDate, end: sample.endDate)
        })
    }
}

enum HealthExport: String, CaseIterable {
    case nutrition = "Nutrition", water = "Hydration", weight = "Weight", workouts = "Workouts"
    var fields: [HKQuantityTypeIdentifier] {
        switch self {
        case .nutrition: [.dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal]
        case .water: [.dietaryWater]
        case .weight: [.bodyMass]
        case .workouts: []
        }
    }
    var types: Set<HKSampleType> {
        if self == .workouts { return [HKObjectType.workoutType()] }
        return Set(fields.map { HKQuantityType($0) as HKSampleType })
    }
    func samples(_ store: AppStore, version: Int) -> [HKSample] {
        guard store.personal else { return [] }
        func metadata(_ key: String) -> [String:Any] {
            [HKMetadataKeySyncIdentifier: "eden." + key, HKMetadataKeySyncVersion: version]
        }
        func quantity(_ key: String, _ time: Date, _ field: HKQuantityTypeIdentifier, _ value: Double, _ unit: HKUnit) -> HKSample {
            HKQuantitySample(type: HKQuantityType(field), quantity: HKQuantity(unit: unit, doubleValue: value), start: time, end: time, metadata: metadata(key + field.rawValue))
        }
        switch self {
        case .nutrition:
            return store.food.entries.filter { $0.serverID == nil }.flatMap { entry -> [HKSample] in
                let m = entry.macros
                return zip(fields, [m.kcal,m.protein,m.carbs,m.fat]).map { field, amount in
                    quantity(entry.id.uuidString, entry.time, field, amount, field == .dietaryEnergyConsumed ? .kilocalorie() : .gram())
                }
            }
        case .weight:
            return store.body.weighIns.filter { $0.serverID == nil }.map { quantity($0.id.uuidString, $0.time, .bodyMass, $0.weight, .pound()) }
        case .water:
            let goals = Set(store.care.goals.filter { $0.target?.metric == .water_ml }.map(\.id))
            return store.care.goalValues.filter { goals.contains($0.goalID) && $0.serverID == nil && $0.value > 0 }.map {
                quantity($0.id, $0.time, .dietaryWater, $0.value, .literUnit(with: .milli))
            }
        case .workouts:
            return store.training.history.compactMap { w -> HKSample? in
                guard w.serverID == nil, let end = w.end, end > w.start, store.trackedMatch(for: w) == nil else { return nil }
                return HKWorkout(activityType: .traditionalStrengthTraining, start: w.start, end: end, duration: end.timeIntervalSince(w.start), totalEnergyBurned: nil, totalDistance: nil, metadata: metadata(w.id.uuidString))
            }
        }
    }
}

struct PersonalHealthPage: View {
    @Environment(AppStore.self) private var store
    @AppStorage("eden.health.read") private var read = false
    @State private var selected = Set<HealthExport>()
    @State private var busy = false
    @State private var status = ""
    var body: some View {
        Form {
            Section {
                PersonalWhoop()
                if let value = store.whoopScores[store.todayKey] { LabeledContent("WHOOP recovery", value: String(Int(value)) + "%") }
            }
            Section("Apple Health") {
                if read {
                    Button("Stop reading Apple Health") {
                        read = false
                        store.healthNights = [:]; store.healthHRV = [:]; store.body.importedWeights = nil
                        status = "Refresh stopped. Manage system access in Health."
                    }
                }
                Button(read ? "Refresh readings" : "Connect Apple Health") {
                    busy = true
                    Task {
                        defer { busy = false }
                        read = true
                        await store.readPersonalHealth()
                        status = store.healthSteps.lastRead == nil ? "Check Health access on this iPhone." : "Readings refreshed"
                    }
                }
                if let sleep = store.healthNights[store.todayKey] { LabeledContent("Sleep", value: Metric.sleep.formatWithUnit(sleep)) }
                if let hrv = store.healthHRV[store.todayKey] { LabeledContent("Latest HRV", value: Metric.hrv.formatWithUnit(hrv)) }
            }
            Section("Save existing Eden entries to Health") {
                ForEach(HealthExport.allCases, id: \.self) { category in
                    Toggle(category.rawValue, isOn: Binding(get: { selected.contains(category) }, set: { on in
                        if on { selected.insert(category) } else { selected.remove(category) }
                    }))
                }
                Button("Save selected entries") {
                    busy = true
                    Task { await export(); busy = false }
                }.disabled(selected.isEmpty)
            }
            if !status.isEmpty { Text(status) }
        }.disabled(busy).navigationTitle("Apple Health")
    }
    func export() async {
        let health = store.healthSteps.health
        let types = Set(selected.flatMap { $0.types })
        do {
            try await health.requestAuthorization(toShare: types, read: [])
            guard types.allSatisfy({ health.authorizationStatus(for: $0) == .sharingAuthorized }) else {
                status = "Allow the selected categories in Health or deselect them."; return
            }
            let version = Int(Date.now.timeIntervalSince1970 * 1000)
            let entries = selected.flatMap { $0.samples(store, version: version) }
            guard !entries.isEmpty else { status = "No entries to save."; return }
            try await health.save(entries)
            status = "Saved to Apple Health"
        } catch { status = "Couldn’t save to Health. Your diary is still on this phone." }
    }
}
