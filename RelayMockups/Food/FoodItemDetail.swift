import SwiftUI

/// Tap a diary item: change the portion (live macros), move it to another meal, delete it (with Undo),
/// save the whole meal for one-tap logging, and see where it is on the trust ladder.
struct FoodItemDetail: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var ref: FoodItemRef
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var qty: Double?
    @State private var meal: Meal?

    var entry: FoodEntry? { store.food.entries.first { $0.id == ref.entryID } }
    var original: FoodItem? { entry?.items.first { $0.id == ref.itemID } }

    var body: some View {
        if let entry, let original {
            let item = qty.map { original.with(qty: $0) } ?? original
            let mealNow = meal ?? entry.meal
            let changed = item.qty != original.qty || mealNow != entry.meal
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            Badge(kind: item.source.badge.0, text: item.source.badge.1)
                            Text(item.name).font(typeScale.sheetTitle).foregroundStyle(look.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(mealNow.title) · \(store.clock.relativeDay(entry.time)), \(Clock.time(entry.time))")
                                .font(typeScale.subtitle).foregroundStyle(look.mute)
                        }
                        Spacer()
                        closeButton
                    }

                    portion(item, original: original)

                    NutrientGrid(kcal: grouped(item.kcal), p: grouped(item.protein), c: grouped(item.carbs), f: grouped(item.fat))

                    VStack(spacing: 0) {
                        Menu {
                            ForEach(Meal.diaryOrder) { m in Button(m.title) { meal = m } }
                        } label: {
                            Line(symbol: mealNow.symbol, title: "Meal", detail: nil) {
                                HStack(spacing: 4) {
                                    Text(mealNow.title)
                                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                                }
                                .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                            }
                        }
                        Rule(inset: 34)
                        if let heard = entry.heard, !heard.isEmpty {
                            Line(symbol: "quote.opening", title: "You said", detail: "“\(heard)”")
                            Rule(inset: 34)
                        }
                        Line(symbol: "checkmark.shield", title: trustTitle(entry), detail: trustDetail(entry))
                    }
                    .padding(.horizontal, 4)

                    if changed {
                        Button("Save changes") { save(entry, item: item, meal: mealNow) }
                            .buttonStyle(RelayButton(kind: .primary, full: true))
                    }

                    VStack(spacing: 0) {
                        if entry.items.count > 1 || entry.title == nil {
                            Button { saveMeal(entry) } label: {
                                Line(symbol: "bookmark", symbolColor: look.accentInk,
                                     title: alreadySaved(entry) ? "Saved as a meal" : "Save \(entry.items.count > 1 ? "this meal" : "this food") for one tap",
                                     detail: entry.items.count > 1 ? entry.items.summary : nil)
                            }
                            .buttonStyle(.plain).disabled(alreadySaved(entry))
                            Rule(inset: 34)
                        }
                        Button { again(entry) } label: {
                            Line(symbol: "arrow.counterclockwise", symbolColor: look.accentInk, title: "Log \(entry.items.count > 1 ? "this meal" : "it") again now",
                                 detail: "\(grouped(entry.macros.kcal)) kcal · \(grouped(entry.macros.protein)) g P")
                        }
                        .buttonStyle(.plain)
                        Rule(inset: 34)
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { store.deleteFoodItem(ref.itemID, from: ref.entryID) }
                        } label: {
                            Line(symbol: "trash", symbolColor: look.red, title: "Delete \(item.shortName.lowercased())")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        } else {
            VStack { closeButton; Spacer() }.padding(20)
        }
    }

    var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink).frame(width: 40, height: 40)
                .edenTapTarget(width: 40, height: 40)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Close")
    }

    @ViewBuilder
    func portion(_ item: FoodItem, original: FoodItem) -> some View {
        if let id = item.foodID, let def = FoodLibrary.food(id) {
            Panel(padding: 14, radius: 16) {
                EdenAdaptiveRow(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Portion").font(typeScale.label).foregroundStyle(look.mute)
                        Text(item.amount).font(.system(size: 20 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                        if item.qty != original.qty {
                            Text("Was \(original.amount)").font(typeScale.caption).foregroundStyle(look.faint)
                        }
                    }
                    Spacer()
                    PortionStepper(def: def, qty: Binding(get: { qty ?? original.qty }, set: { qty = $0 }))
                }
            }
        } else {
            Text("Photo estimates keep the amount they were approved with. Delete it and log again to change it.")
                .font(typeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
        }
    }

    func trustTitle(_ e: FoodEntry) -> String {
        if e.items.contains(where: { $0.source == .photo }) { return "Photo estimates always ask first" }
        let n = store.food.approvals(e.key)
        return n >= FoodModel.trustThreshold ? "Approved \(n)× · saves on its own" : "Approved \(n)×"
    }
    func trustDetail(_ e: FoodEntry) -> String? {
        if e.items.contains(where: { $0.source == .photo }) { return nil }
        let n = store.food.approvals(e.key)
        if n >= FoodModel.trustThreshold { return "Said again, it saves after a short countdown you can stop" }
        return "This exact \(e.items.count > 1 ? "meal" : "log") saves on its own after \(FoodModel.trustThreshold)"
    }

    func alreadySaved(_ e: FoodEntry) -> Bool { store.food.savedMeals.contains { $0.key == e.key } }

    func save(_ e: FoodEntry, item: FoodItem, meal: Meal) {
        var n = e
        if let i = n.items.firstIndex(where: { $0.id == item.id }) { n.items[i] = item }
        n.meal = meal
        if item.qty != original?.qty { n.title = nil }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            store.updateFoodEntry(n, toast: meal != e.meal ? "Moved to \(meal.title)" : "Updated to \(item.amount)")
        }
    }

    func saveMeal(_ e: FoodEntry) {
        let name = e.title ?? (e.items.count > 1 ? e.items.summary : e.items[0].shortName)
        guard let applied = store.chat.perform(.saveMeal(name: name, items: e.items)) else { return }
        store.capture.showToast(Toast(title: "Saved “\(name)”", detail: "It's at the top of Search", undo: applied.undo))
    }

    func again(_ e: FoodEntry) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            store.logFoods(e.items, meal: Meal.at(store.clock.now), title: e.title)
        }
    }
}

/// − amount + with sensible steps: 25 g for weighed foods, quarters up to 1, halves above.
struct PortionStepper: View {
    var def: FoodDef
    @Binding var qty: Double
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 8) {
            step("minus", label: "Decrease portion", direction: -1)
            step("plus", label: "Increase portion", direction: 1)
        }
        .sensoryFeedback(.selection, trigger: qty)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Portion")
        .accessibilityValue(PortionOptions.label(def, qty))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(1)
            case .decrement: adjust(-1)
            @unknown default: break
            }
        }
    }

    private func adjust(_ direction: Double) {
        qty = PortionOptions.step(def, from: qty, by: direction)
    }

    private func step(_ s: String, label: String, direction: Double) -> some View {
        Button { adjust(direction) } label: {
            Image(systemName: s).font(.system(size: 14, weight: .semibold)).foregroundStyle(look.ink)
                .frame(width: 40, height: 40)
                .background(Circle().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.16)))
                .edenTapTarget(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

enum PortionOptions {
    /// Portions for the wheel, including the given quantity.
    static func list(_ def: FoodDef, including q: Double) -> [Double] {
        var base: [Double]
        if (def.unit == "g" || def.unit == "mL") { base = stride(from: 25.0, through: 500, by: 25).map { $0 } }
        else { base = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4, 5, 6, 8] }
        if !base.contains(where: { abs($0 - q) < 0.001 }) { base.append(q) }
        return base.sorted()
    }
    static func step(_ def: FoodDef, from q: Double, by dir: Double) -> Double {
        let s = (def.unit == "g" || def.unit == "mL") ? 25.0 : (q < 1 || (q == 1 && dir < 0) ? 0.25 : (q < 4 || (q == 4 && dir < 0) ? 0.5 : 1))
        let next = ((q + dir * s) / s).rounded() * s
        return max((def.unit == "g" || def.unit == "mL") ? 25 : 0.25, next)
    }
    /// "1½ cups · 237 g"
    static func label(_ def: FoodDef, _ q: Double) -> String {
        if def.unit == "mL" { return "\(FoodDef.fmt(q)) mL" }
        if def.unit == "g" { return "\(Int(q.rounded())) g" }
        let g = def.grams * q
        return def.amountText(q) + (def.grams > 1 ? " · \(Int(g.rounded())) g" : "")
    }
}
