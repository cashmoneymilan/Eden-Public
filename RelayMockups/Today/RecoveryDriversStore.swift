import Foundation

extension AppStore {
    /// One snapshot shared by Today and Coach. Missing food logs are unknown; supplement and training
    /// negatives mean no logged dose/workout. There is no historical supplement-plan start date in the store.
    func recoveryDrivers() -> [RecoveryDrivers.Driver] {
        let calendar = usesLiveData ? LiveMapper.calendar : clock.calendar
        func date(_ key: DayKey) -> Date? {
            usesLiveData ? LiveMapper.date(key) : Clock.date(fromKey: key)
        }
        let readings = body.days.compactMap { day -> RecoveryDrivers.Reading? in
            guard let date = date(day.day) else { return nil }
            return .init(date: date, recovery: day.recovery)
        }
        let previousDays = Set(readings.compactMap {
            calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: $0.date))
        })
        let workouts = Dictionary(grouping: training.history) { calendar.startOfDay(for: $0.start) }
        var behaviours = care.supplements.map {
            RecoveryDrivers.Behaviour(id: "supplement:\($0.id)", title: $0.name, days: [:])
        }
        let supplementCount = behaviours.count
        behaviours += [
            .init(id: "trained", title: "Training", days: [:]),
            .init(id: "late-training", title: "Training after 7 PM vs earlier", days: [:]),
            .init(id: "late-eating", title: "Eating after 9 PM", days: [:]),
            .init(id: "protein-target", title: "Meeting your protein target", days: [:]),
            .init(id: "calories-over-target", title: "Eating over 15% above your calorie target", days: [:]),
            .init(id: "alcohol", title: "Alcohol logged", days: [:])
        ]
        func after(_ hour: Int, _ time: Date) -> Bool {
            guard let threshold = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: time) else { return false }
            return time > threshold
        }
        for day in previousDays {
            let key = usesLiveData ? JSONValue.personDay(day) : Clock.key(day)
            for (index, supplement) in care.supplements.enumerated() {
                behaviours[index].days[day] = care.taken(supplement.id, on: key) != nil
            }
            let sessions = workouts[day] ?? []
            let trained = !sessions.isEmpty
            behaviours[supplementCount].days[day] = trained
            // Only training days have an earlier/later workout comparison.
            if trained { behaviours[supplementCount + 1].days[day] = sessions.contains { after(19, $0.start) } }
            let entries = food.entries(on: key).filter { !$0.items.isEmpty }
            guard !entries.isEmpty else { continue }
            behaviours[supplementCount + 2].days[day] = entries.contains { after(21, $0.time) }
            let total = food.totals(on: key)
            let target = food.targets(for: key, trained: trained)
            if total.protein.isFinite, target.protein.isFinite, target.protein > 0 {
                behaviours[supplementCount + 3].days[day] = total.protein >= target.protein
            }
            if total.kcal.isFinite, target.kcal.isFinite, target.kcal > 0 {
                behaviours[supplementCount + 4].days[day] = total.kcal > target.kcal * 1.15
            }
            behaviours[supplementCount + 5].days[day] = entries.contains { entry in
                entry.items.contains { RecoveryDrivers.containsAlcohol($0.name) }
            }
        }
        return RecoveryDrivers.compute(readings: readings, behaviours: behaviours, through: now, calendar: calendar)
    }
}
