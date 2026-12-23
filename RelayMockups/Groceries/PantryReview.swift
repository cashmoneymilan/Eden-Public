import SwiftUI

nonisolated struct PantryCandidate: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var quantity: Double? = nil
    var unit: String? = nil
    var keep = true
    var note: String? = nil
}

/// The sheet and its behavioral tests use this same batch action, with one registry Undo.
enum PantryReview {
    static func action(for candidates: [PantryCandidate]) -> AppAction {
        .addPantry(candidates.filter(\.keep).map {
            GroceryInput(name: $0.name, quantity: $0.quantity, unit: $0.unit)
        })
    }
}

struct PantryReviewSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    let source: String
    var emptyMessage = "Nothing readable in that photo. Try a closer, flatter shot."
    var tryAgain: (() -> Void)?
    @State private var candidates: [PantryCandidate]
    @State private var amounts: [UUID: String]
    @State private var invalidAmounts: Set<UUID> = []
    @State private var error: String?
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss

    init(source: String, candidates: [PantryCandidate], emptyMessage: String? = nil, tryAgain: (() -> Void)? = nil) {
        self.source = source
        _candidates = State(initialValue: candidates)
        _amounts = State(initialValue: Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0.quantity.map(FoodDef.fmt) ?? "") }))
        if let emptyMessage { self.emptyMessage = emptyMessage }
        self.tryAgain = tryAgain
    }

    private var kept: [PantryCandidate] { candidates.filter(\.keep) }
    private var hasInvalidAmount: Bool { kept.contains { invalidAmounts.contains($0.id) } }

    var body: some View {
        LBSheet {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: "Add to pantry", subtitle: "\(source) · \(candidates.count) items")
                if candidates.isEmpty {
                    Text(emptyMessage).font(typeScale.body).foregroundStyle(look.mute)
                    Button("Try again") { tryAgain?(); dismiss() }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                    Spacer()
                } else {
                    // A real List inside the shared panel keeps native swipe-to-delete working.
                    Panel(padding: 0) {
                        List {
                            ForEach($candidates) { $candidate in
                                VStack(spacing: 0) {
                                    PantryCandidateRow(candidate: $candidate, amount: Binding(
                                        get: { amounts[candidate.id] ?? "" }, set: { amounts[candidate.id] = $0 }
                                    )) { valid in
                                        if valid { invalidAmounts.remove(candidate.id) }
                                        else { invalidAmounts.insert(candidate.id) }
                                    }
                                    .padding(.vertical, 10)
                                    if candidate.id != candidates.last?.id { Rule() }
                                }
                                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                                .listRowSeparator(.hidden).listRowBackground(Color.clear)
                                .swipeActions {
                                    Button("Delete", role: .destructive) {
                                        let id = candidate.id
                                        invalidAmounts.remove(id); amounts.removeValue(forKey: id)
                                        candidates.removeAll { $0.id == id }
                                    }
                                }
                            }
                        }
                        .listStyle(.plain).scrollContentBackground(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                    }
                    // Hug the rows; long lists scroll inside the panel and the actions stay at the bottom.
                    .frame(maxHeight: CGFloat(candidates.count) * 74 + 4)
                    Spacer(minLength: 0)
                    Text(source.localizedCaseInsensitiveContains("said") || source.localizedCaseInsensitiveContains("voice")
                         ? "From what you said. Check names and amounts before adding."
                         : "Read from your photo on this iPhone. Check names and amounts before adding.")
                        .font(typeScale.caption).foregroundStyle(look.faint)
                    if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
                    if hasInvalidAmount {
                        Text("Enter a positive amount or leave it blank.").font(typeScale.label).foregroundStyle(look.amber)
                    }
                    Button("Add \(kept.count) to pantry", action: add)
                        .buttonStyle(RelayButton(kind: .accent, full: true))
                        .disabled(kept.isEmpty || hasInvalidAmount)
                    Button("Skip all") { dismiss() }
                        .buttonStyle(RelayButton(kind: .ghost, full: true))
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 18)
            .background(SheetBackground().ignoresSafeArea())
        }
    }

    private func add() {
        guard !kept.isEmpty, !hasInvalidAmount else { return }
        do {
            let applied = try store.chat.registry.perform(PantryReview.action(for: candidates), source: .you)
            store.capture.showToast(Toast(title: applied.summary, undo: applied.undo))
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct PantryCandidateRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Binding var candidate: PantryCandidate
    @Binding var amount: String
    var amountValidity: (Bool) -> Void
    @Environment(\.look) private var look

    var body: some View {
        EdenAdaptiveRow(spacing: 12) {
            FoodIconView(name: candidate.name, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Item name", text: $candidate.name)
                    .font(typeScale.body).foregroundStyle(look.ink).accessibilityLabel("Item name")
                HStack(spacing: 6) {
                    TextField("Amount", text: $amount).keyboardType(.decimalPad)
                        .frame(width: 64).accessibilityLabel("Amount for \(candidate.name)")
                    if let unit = candidate.unit { Text(unit) }
                }.font(typeScale.label).foregroundStyle(look.mute)
                if let note = candidate.note { Text(note).font(typeScale.caption).foregroundStyle(look.faint) }
            }
            PantryKeepControl(keep: $candidate.keep)
        }
        .opacity(candidate.keep ? 1 : 0.45)
        .onChange(of: amount) { _, text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { candidate.quantity = nil; amountValidity(true); return }
            let value = Double(trimmed.replacingOccurrences(of: ",", with: "."))
            let valid = value.map { $0.isFinite && $0 > 0 } ?? false
            if valid { candidate.quantity = value }
            amountValidity(valid)
        }
    }
}

/// Shared decision control for photo review and Coach's pantry proposal rows.
struct PantryKeepControl: View {
    @Binding var keep: Bool
    var body: some View {
        Button(keep ? "Keep" : "Skip") { keep.toggle() }
            .buttonStyle(RelayButton(kind: keep ? .accent : .secondary, compact: true))
            .accessibilityLabel("Keep item")
            .accessibilityValue(keep ? "Kept" : "Skipped")
            .accessibilityAction(named: Text(keep ? "Skip item" : "Keep item")) { keep.toggle() }
    }
}
