import SwiftUI

/// Approve / Decline card for a `propose_*` tool result. Logs look like `LogCard` (items with kcal / protein);
/// consequential changes look like `ChangeCard` (old → new, amber "Needs your OK"). Nothing auto-saves here.
struct ProposalCardView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var proposal: Proposal
    var approvalSource: ActivityEntry.Source? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    @State private var editingIndex: Int?
    @State private var quantityText = ""
    @FocusState private var quantityFocused: Bool

    var p: Proposal {
        store.chat.current?.messages.flatMap(\.blocks).compactMap(\.proposal)
            .first { $0.id == proposal.id } ?? proposal
    }
    var foods: [FoodItem] {
        if case .log(let log) = p.payload { return log.foods }
        return []
    }
    var pending: Bool { p.status == .pending }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            statusRow
            Text(p.title).font(typeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
                .fixedSize(horizontal: false, vertical: true)
            if !p.lines.isEmpty { lines.padding(.top, 8) }
            if !(p.adjustedFoodIndices ?? []).isEmpty {
                Text("You changed the amounts.").font(typeScale.caption).foregroundStyle(look.mute).padding(.top, 8)
            }
            if !p.rows.isEmpty { rows.padding(.top, 8) }
            if let n = p.note {
                Text(n).font(typeScale.label).foregroundStyle(look.mute).padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Rule().padding(.vertical, 16)
            footer
        }
        .padding(18)
        .relaySurface(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(border, lineWidth: 1))
        .opacity(p.status == .declined || p.status == .undone ? 0.75 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86), value: p.status)
    }

    var border: Color {
        switch p.status {
        case .pending: return look.amber.opacity(0.55)
        case .applied: return look.accent.opacity(0.45)
        case .failed: return look.red.opacity(0.4)
        default: return .clear
        }
    }

    @ViewBuilder var statusRow: some View {
        HStack(spacing: 8) {
            switch p.status {
            case .pending:
                Circle().fill(look.amber).frame(width: 7, height: 7)
                Text(p.autoSave && store.chat.autoSaveDeadline[p.id] != nil ? "Trusted log · saves itself"
                     : (p.isConsequential ? "Needs your OK" : "Ready · needs your OK")).font(typeScale.label).foregroundStyle(look.amber)
            case .applied:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(look.good)
                Text("Applied").font(typeScale.label).foregroundStyle(look.good)
            case .declined:
                Text("Declined").font(typeScale.label).foregroundStyle(look.faint)
            case .undone:
                Text("Undone").font(typeScale.label).foregroundStyle(look.faint)
            case .failed:
                Image(systemName: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(look.red)
                Text("Not applied").font(typeScale.label).foregroundStyle(look.red)
            }
            Spacer()
            Image(systemName: kindSymbol).font(.system(size: 12, weight: .medium)).foregroundStyle(look.faint)
        }
    }

    var kindSymbol: String {
        switch p.kind {
        case .log, .replaceFood: return "square.and.pencil"
        case .supplement: return "pills"
        case .plan: return "list.bullet"
        case .target: return "target"
        case .workout: return "dumbbell"
        case .pin: return "pin"
        case .journal: return "book"
        case .checkIn: return "face.smiling"
        case .remove: return "trash"
        }
    }

    var lines: some View {
        VStack(spacing: 0) {
            ForEach(Array(p.lines.enumerated()), id: \.offset) { i, l in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if case .addGroceries = p.payload { FoodIconView(name: l.name) }
                    if case .addPantry = p.payload { FoodIconView(name: l.name) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l.name).font(typeScale.body).foregroundStyle(look.ink)
                        HStack(spacing: 6) {
                            Text(l.amount).font(typeScale.label).foregroundStyle(look.mute)
                            if let b = l.badge {
                                Badge(kind: b == "Estimate" || b.contains("estimate") ? .estimate : .library, text: b).scaleEffect(0.9, anchor: .leading)
                            }
                        }
                    }
                    Spacer()
                    if p.reviewsPantryItems {
                        PantryKeepControl(keep: Binding(get: { !(p.skipped ?? []).contains(i) }, set: {
                            store.chat.setPantryItemKept(p.id, index: i, keep: $0)
                        })).disabled(!pending)
                    }
                    if let t = l.trailing {
                        Text(t).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                    } else if let k = l.kcal {
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(k)").font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                                Text("kcal").font(typeScale.caption).foregroundStyle(look.mute)
                            }
                            if let pr = l.protein {
                                Text("\(pr) g protein").font(typeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
                            }
                        }
                    }
                }
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard pending, foods.indices.contains(i) else { return }
                    store.chat.stopAutoSave(p.id)
                    editingIndex = editingIndex == i ? nil : i
                    quantityText = String(foods[i].qty)
                }
                .accessibilityAction(named: "Adjust amount") {
                    guard pending, foods.indices.contains(i) else { return }
                    store.chat.stopAutoSave(p.id)
                    editingIndex = i
                    quantityText = String(foods[i].qty)
                }
                .opacity(p.reviewsPantryItems && (p.skipped ?? []).contains(i) ? 0.45 : 1)
                if pending, editingIndex == i, foods.indices.contains(i) {
                    quantityEditor(i)
                }
                if i < p.lines.count - 1 { Rule() }
            }
        }
    }

    private func changeQuantity(_ index: Int, _ qty: Double) {
        store.chat.setLogItemQuantity(p.id, index: index, qty: qty)
        quantityText = String(foods[index].qty)
    }

    private func quantityEditor(_ index: Int) -> some View {
        let item = foods[index]
        let unit = item.proposalQuantityUnit
        let step = unit == "g" || unit == "mL" ? 10.0 : 0.5
        let original = p.originalFoods?[index].qty ?? item.qty
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button("−") { changeQuantity(index, item.qty - step) }
                    .buttonStyle(RelayButton(kind: .secondary)).frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Decrease \(item.name) amount")
                TextField("Amount", text: $quantityText)
                    .focused($quantityFocused)
                    .onChange(of: quantityFocused) { _, focused in
                        if !focused { quantityText = String(foods[index].qty) }
                    }
                    .keyboardType(.decimalPad).font(typeScale.body.monospacedDigit())
                    .foregroundStyle(look.ink).frame(minHeight: 44)
                    .accessibilityLabel("\(item.name) amount")
                    .onChange(of: quantityText) { _, text in
                        let normalized = text.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
                        if let qty = Double(normalized), qty.isFinite, qty != foods[index].qty {
                            store.chat.setLogItemQuantity(p.id, index: index, qty: qty)
                        }
                    }
                Text(unit).font(typeScale.label).foregroundStyle(look.mute)
                Button("+") { changeQuantity(index, item.qty + step) }
                    .buttonStyle(RelayButton(kind: .secondary)).frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Increase \(item.name) amount")
            }
            HStack(spacing: 8) {
                ForEach(Array(zip(["½", "1×", "1½", "2×"], [0.5, 1.0, 1.5, 2.0])), id: \.0) { label, factor in
                    Button(label) { changeQuantity(index, original * factor) }
                        .buttonStyle(RelayButton(kind: .secondary, full: true)).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("\(label) Eden’s original amount")
                }
            }
        }.padding(.bottom, 10)
    }

    var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(p.rows.enumerated()), id: \.offset) { i, r in
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.label).font(typeScale.secondary).foregroundStyle(look.mute)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if r.old != "–" {
                            Text(r.old).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.faint)
                                .strikethrough(r.old != r.new, color: look.faint)
                                .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)).foregroundStyle(look.faint)
                        }
                        Text(r.new).font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.vertical, 9)
                if i < p.rows.count - 1 { Rule() }
            }
        }
    }

    func pill(_ t: String, filled: Bool) -> some View {
        Text(t).font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(filled ? look.onPrimary : look.ink)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(height: 36)
            .background {
                if filled { Capsule().fill(look.primaryFill) }
                else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
            }
    }

    @ViewBuilder var footer: some View {
        switch p.status {
        case .pending where p.autoSave && store.chat.autoSaveDeadline[p.id] != nil:
            TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                let end = store.chat.autoSaveDeadline[p.id] ?? ctx.date
                let left = max(0, end.timeIntervalSince(ctx.date))
                let total = max(1, Double(store.settings.countdown))
                HStack(spacing: 12) {
                    CountdownRing(remaining: left / total, label: "\(Int(left.rounded(.up)))", size: 34)
                    Text("Saving in \(Int(left.rounded(.up)))…").font(.system(size: 15 * fontScale)).foregroundStyle(look.ink).lineLimit(1).fixedSize()
                    Spacer()
                    Button { store.chat.stopAutoSave(p.id) } label: { pill("Stop", filled: false) }.buttonStyle(.plain)
                    Button { store.chat.approve(p.id, source: approvalSource) } label: { pill("Save now", filled: true) }.buttonStyle(.plain)
                }
            }
        case .pending:
            HStack(spacing: 10) {
                Button("Decline") { store.chat.decline(p.id) }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button(p.reviewsPantryItems ? "Add \(p.keptPantryCount) to pantry" : (p.kind == .log ? "Log it" : "Approve")) { store.chat.approve(p.id, source: approvalSource) }.buttonStyle(RelayButton(kind: p.reviewsPantryItems ? .accent : .primary, full: true))
                    .disabled(p.reviewsPantryItems && p.keptPantryCount == 0)
            }
        case .applied:
            HStack(spacing: 10) {
                Text(p.result ?? "Applied").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                Spacer()
                if store.chat.canUndo(p.id) {
                    Button("Undo") { store.chat.undo(p.id) }.font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                }
            }
        default:
            Text(p.result ?? p.status.rawValue.capitalized).font(typeScale.secondary).foregroundStyle(p.status == .failed ? look.red : look.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
