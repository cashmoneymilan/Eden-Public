#if DEBUG
import Foundation

/// Opt-in review data on the sample variant only; no server, new simulator or account is involved.
enum FreshStartSample {
    static func seed(_ store: AppStore) {
        guard !store.usesLiveData else { return }
        store.clock.pretend = .evening
        let day = store.todayKey
        store.food.entries.removeAll { $0.day == day && $0.meal == .lunch }
        for offset in 1...4 where store.food.entries(on: store.clock.key(-offset), meal: .lunch).isEmpty {
            store.food.entries.append(.init(day: store.clock.key(-offset), meal: .lunch,
                                            time: store.clock.at(hour: 12, minute: 30, dayOffset: -offset),
                                            items: [FoodItem(name: "Lunch", amount: "1 meal", kcal: 500, protein: 40, carbs: 50, fat: 15, source: .library)]))
        }
        let skipped = UserDefaults.standard.string(forKey: "lb.skippedMeals") ?? ""
        UserDefaults.standard.set(skipped.split(separator: "|").filter { $0 != Substring(day + ":lunch") }.joined(separator: "|"), forKey: "lb.skippedMeals")
        store.care.supplements = [
            .init(id: "ci-creatine", name: "Creatine", dose: "5 g", timing: "Morning", aliases: []),
            .init(id: "ci-d3", name: "D3", dose: "1 tablet", timing: "Midday", aliases: [])]
        store.care.doses.removeAll { $0.day == day }
        let weekday = (PeptideSchedule.calendar.component(.weekday, from: store.now) + 5) % 7 + 1
        store.care.peptides = [.init(id: "ci-peptide", product: "Retatrutide", doseMg: 2, weekdays: [weekday], timing: "evening")]
        store.care.peptideDoses.removeAll { $0.day == day }
        store.groceries = .sample(day: store.clock.key(-2))
        store.openItemSampleRecords = ["foods": ["Oreo Minis", "Greek yogurt"].enumerated().map { index, name in
            .object(["id": .string("ci-food-\(index)"), "name": .string(name), "date": .string(day), "revision": .number(1),
                     "state": .string("pending"), "questions": .array([.string("What does the nutrition label say?")])])
        }]
        store.openItemPrefs.left.subtract(["ci-food-0", "ci-food-1"])
    }
}
#endif
