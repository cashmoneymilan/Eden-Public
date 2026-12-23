import SwiftUI

/// Registered food actions used by Search, Scan, Photo and the diary. Each shows the shared toast with Undo.
extension AppStore {
    /// Logs items as one entry now. `trusted` counts it as an approval on the trust ladder
    /// (search, scan and saved meals do; photo estimates don't).
    @discardableResult
    func logFoods(_ items: [FoodItem], meal: Meal, title: String? = nil, heard: String? = nil, trusted: Bool = true, toast: Bool = true) -> FoodEntry? {
        let payload = LogPayload(heard: heard ?? "", meal: meal, foods: items, usualName: title, recordApproval: trusted)
        guard let applied = chat.perform(.log(payload)), let entry = applied.foodEntry else { return nil }
        foodLogUndos[entry.id] = applied.undo
        let m = entry.macros
        if toast {
            capture.showToast(Toast(title: "Saved to \(meal.title)",
                                    detail: "\(Int(m.kcal.rounded())) kcal · \(Int(m.protein.rounded())) g P",
                                    undo: applied.undo))
        }
        return entry
    }

    /// Uses the original action's undo, including its server writes and trust approval.
    func unlog(_ entry: FoodEntry, trusted: Bool = true) {
        foodLogUndos.removeValue(forKey: entry.id)?()
    }

    /// After a sheet closes: one toast for everything it logged, with Undo for all of it.
    func toastLogged(_ entries: [FoodEntry], trusted: Bool = true) {
        guard !entries.isEmpty else { return }
        let m = entries.reduce(Macros()) { $0 + $1.macros }
        let meals = Set(entries.map(\.meal))
        let title = entries.count == 1 ? "Saved to \(entries[0].meal.title)" : "\(entries.count) saved" + (meals.count == 1 ? " to \(entries[0].meal.title)" : "")
        capture.showToast(Toast(title: title, detail: "\(Int(m.kcal.rounded())) kcal · \(Int(m.protein.rounded())) g P",
                                undo: { [weak self] in entries.reversed().forEach { self?.unlog($0, trusted: trusted) } }))
    }

    /// Removes one item from an entry (the whole entry when it's the last item), with Undo.
    func deleteFoodItem(_ itemID: UUID, from entryID: UUID) {
        guard let entry = food.entries.first(where: { $0.id == entryID }),
              let item = entry.items.first(where: { $0.id == itemID }) else { return }
        let action: AppAction = entry.items.count == 1 ? .removeFoodEntry(entry.id)
            : .editFoodEntry(id: entry.id, items: entry.items.filter { $0.id != itemID }, meal: entry.meal, title: nil)
        guard let applied = chat.perform(action) else { return }
        capture.showToast(Toast(title: "Deleted \(item.name.split(separator: ",").first.map(String.init) ?? item.name)",
                                detail: "\(Int(item.kcal.rounded())) kcal · \(Int(item.protein.rounded())) g P", undo: applied.undo))
    }

    /// Replaces an entry (portion or meal change), with Undo.
    func updateFoodEntry(_ new: FoodEntry, toast: String) {
        guard let applied = chat.perform(.editFoodEntry(id: new.id, items: new.items, meal: new.meal, title: new.title)) else { return }
        capture.showToast(Toast(title: toast, detail: nil, undo: applied.undo))
    }

    /// True on Monday (or "Pretend it's Monday morning") until this week's food check-in is done or dismissed.
    /// Life B's Do tab can show `WeeklyCheckInCard()` when this is true.
    var weeklyCheckInDue: Bool { food.weeklyCheckInDue(clock: clock) }
}

extension FoodModel {
    /// See `AppStore.weeklyCheckInDue`.
    func weeklyCheckInDue(clock: Clock) -> Bool {
        clock.isMonday && weeklyCheckIns[clock.todayKey] == nil
    }
}

/// Short food name: "White rice, cooked" → "White rice".
extension FoodItem {
    var shortName: String { String(name.split(separator: ",").first ?? Substring(name)) }
}
extension FoodDef {
    var shortName: String { String(name.split(separator: ",").first ?? Substring(name)) }
}

/// "2,140"
func grouped(_ v: Double) -> String {
    let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
    return f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v.rounded()))"
}
