import SwiftUI

struct PantryItemSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var item: GroceryModel.Pantry
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount = ""
    @State private var unit = ""
    @State private var confirmDelete = false
    @State private var error: String?
    var body: some View {
        LBSheet {
            Page(spacing: 18) {
                DetailHeader(title: "Pantry item", subtitle: item.store.map { "From \($0)" } ?? "In your kitchen")
                Panel(padding: 16) {
                    VStack(spacing: 0) {
                        GroceryFieldRow(label: "Name") {
                            TextField("Name", text: $name).multilineTextAlignment(.trailing).accessibilityLabel("Name")
                        }
                        Rule()
                        GroceryFieldRow(label: "Left") {
                            GroceryAmountControl(amount: $amount, unit: $unit)
                        }
                    }
                }
                if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
                Button("Save", action: save).buttonStyle(RelayButton(kind: .primary, full: true))
                Button("Used up") { perform(.editPantry(item.id, name: nil, remaining: 0)) }
                    .buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Delete · wrong item or never arrived") { confirmDelete = true }
                    .buttonStyle(RelayButton(kind: .ghost, full: true, destructive: true))
            }
        }
        .onAppear { name = item.name; amount = item.remaining.map(FoodDef.fmt) ?? ""; unit = item.unit ?? "each" }
        .confirmationDialog("Delete \(item.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete item", role: .destructive) { perform(.deletePantry(item.id)) }
        } message: { Text("Use this for a wrong item or a delivery that never arrived. Undo is available after deleting.") }
    }
    private func save() {
        let value = amount.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Double(amount.replacingOccurrences(of: ",", with: "."))
        if !amount.isEmpty && value == nil { error = "Enter a number for the amount left."; return }
        perform(.editPantry(item.id, name: name, remaining: value == item.remaining ? nil : value, unit: unit))
    }
    private func perform(_ action: AppAction) {
        do {
            let result = try store.chat.registry.perform(action, source: .you)
            store.capture.showToast(Toast(title: result.summary, undo: result.undo)); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct ShoppingItemSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var item: GroceryModel.Shopping
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount = ""
    @State private var unit = ""
    @State private var error: String?
    var body: some View {
        LBSheet {
            Page(spacing: 18) {
                DetailHeader(title: "Shopping item", subtitle: "On your list")
                Panel(padding: 16) {
                    VStack(spacing: 0) {
                        GroceryFieldRow(label: "Name") {
                            TextField("Name", text: $name).multilineTextAlignment(.trailing).accessibilityLabel("Name")
                        }
                        Rule()
                        GroceryFieldRow(label: "Amount") {
                            GroceryAmountControl(amount: $amount, unit: $unit)
                        }
                    }
                }
                if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
                Button("Save") {
                    do {
                        let quantity = amount.isEmpty ? nil : Double(amount.replacingOccurrences(of: ",", with: "."))
                        guard amount.isEmpty || quantity != nil else { error = "Enter a number for the amount."; return }
                        let input = GroceryInput(name: name, quantity: quantity, unit: unit, foodID: item.item.foodID)
                        let result = try store.chat.registry.perform(.editGrocery(item.id, input), source: .you)
                        store.capture.showToast(Toast(title: result.summary, undo: result.undo)); dismiss()
                    } catch { self.error = error.localizedDescription }
                }.buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }.onAppear { name = item.item.name; amount = item.item.quantity.map(FoodDef.fmt) ?? ""; unit = item.item.unit ?? "" }
    }
}


/// A labelled row inside a grocery sheet's card: label on the left, the control on the right.
struct GroceryFieldRow<Content: View>: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var label: String
    @ViewBuilder var content: Content
    @Environment(\.look) private var look
    var body: some View {
        EdenAdaptiveRow(spacing: 12) {
            Text(label).font(typeScale.body).foregroundStyle(look.mute)
            Spacer(minLength: 8)
            content.font(typeScale.body).foregroundStyle(look.ink)
        }.frame(minHeight: 52)
    }
}

/// − amount + and a short unit field. Steps by 1 (50 for grams and millilitres).
struct GroceryAmountControl: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Binding var amount: String
    @Binding var unit: String
    @Environment(\.look) private var look
    private var step: Double { ["g", "ml"].contains(unit.lowercased()) ? 50 : 1 }
    var body: some View {
        HStack(spacing: 8) {
            Button { adjust(-step) } label: { Image(systemName: "minus").frame(width: 36, height: 36).background(Circle().fill(look.raise)).edenTapTarget(width: 36, height: 36) }
                .buttonStyle(.plain).accessibilityLabel("Decrease amount")
            TextField("–", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.center)
                .font(typeScale.body.monospacedDigit()).frame(minWidth: 56).accessibilityLabel("Amount")
                .accessibilityActions {
                    Button("Decrease amount") { adjust(-step) }
                    Button("Increase amount") { adjust(step) }
                }
            Button { adjust(step) } label: { Image(systemName: "plus").frame(width: 36, height: 36).background(Circle().fill(look.raise)).edenTapTarget(width: 36, height: 36) }
                .buttonStyle(.plain).accessibilityLabel("Increase amount")
            TextField("unit", text: $unit).multilineTextAlignment(.leading).foregroundStyle(look.mute)
                .frame(width: 64).textInputAutocapitalization(.never).accessibilityLabel("Unit")
        }
    }
    private func adjust(_ delta: Double) {
        let value = Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0
        amount = FoodDef.fmt(max(0, value + delta))
    }
}
