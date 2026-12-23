import SwiftUI

/// Shared row model keeps Fresh start and Groceries on the same per-delivery, per-item decisions.
struct GroceriesToCheckSnapshot {
    struct Delivery: Identifiable {
        var id: String
        var date: String
        var store: String?
        var items: [GroceryModel.Pantry]
    }
    var deliveries: [Delivery]
    var olderIDs: [String]
    init(_ groceries: GroceryModel, today: DayKey) {
        let items = groceries.pantry.filter(\.toCheck)
        deliveries = Dictionary(grouping: items) { $0.orderID ?? (groceries.pantryDate($0) + ":" + ($0.store ?? "")) }
            .map { key, rows in Delivery(id: key, date: groceries.pantryDate(rows[0]), store: rows[0].store, items: rows) }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        let cutoff = GoalProgress.adding(-7, to: today)
        olderIDs = items.filter { let day = groceries.pantryDate($0); return !day.isEmpty && day < cutoff && ($0.remaining ?? 0) > 0 && $0.unit?.isEmpty == false }.map(\.id)
    }
}

struct GroceriesToCheckList: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var applied: (ActionRegistry.Applied) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        let snapshot = GroceriesToCheckSnapshot(store.groceries, today: store.todayKey)
        if !snapshot.deliveries.isEmpty {
            SectionHeader(title: "Just delivered · \(snapshot.deliveries.reduce(0) { $0 + $1.items.count })")
            Text("From your Instacart orders. Keep what you still have; the rest leaves your pantry.")
                .font(typeScale.label).foregroundStyle(look.faint)
            ForEach(snapshot.deliveries) { delivery in
                HStack {
                    Text([GroceryModel.dateLabel(delivery.date), delivery.store].compactMap { $0 }.joined(separator: " · "))
                        .font(typeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    Button("Still have all") { perform(delivery.items.map(\.id), stillHave: true) }
                        .buttonStyle(RelayButton(kind: .ghost))
                }.padding(.top, 8)
                ForEach(delivery.items) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            FoodIconView(name: item.name)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name).font(typeScale.body).foregroundStyle(look.ink).lineLimit(2)
                                if let detail = item.deliveredText {
                                    Text(detail).font(typeScale.label).foregroundStyle(look.mute)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 8) {
                            Button("Used up") { perform([item.id], stillHave: false) }
                                .buttonStyle(RelayButton(kind: .secondary, full: true))
                                .accessibilityLabel("\(item.name) is used up")
                            Button("Still have") { perform([item.id], stillHave: true) }
                                .buttonStyle(RelayButton(kind: .primary, full: true))
                                .accessibilityLabel("Still have \(item.name)")
                        }
                        Rule().padding(.top, 2)
                    }.padding(.top, 10)
                }
            }
            if !snapshot.olderIDs.isEmpty {
                Button("Clear older than a week") { perform(snapshot.olderIDs, stillHave: false) }
                    .buttonStyle(RelayButton(kind: .ghost))
            }
        }
    }
    private func perform(_ ids: [String], stillHave: Bool) {
        do {
            let result = try store.chat.registry.perform(.checkPantry(ids, stillHave: stillHave), source: .you)
            applied(result); store.capture.showToast(Toast(title: result.summary, undo: result.undo))
        } catch { store.capture.showToast(Toast(title: error.localizedDescription)) }
    }
}
