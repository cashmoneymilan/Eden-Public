import SwiftUI

/// One logged meal as a compact card: meal · time · status, the title in serif, kcal and protein on the right.
/// An amber Estimate badge when any item is an estimate. Tap hands the entry to the shell (edit).
struct LBMealChip: View {
    var entry: FoodEntry
    var onTap: ((FoodEntry) -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if let onTap {
            Button { onTap(entry) } label: { card }.buttonStyle(.plain).accessibilityHint("Edit this meal")
        } else {
            card
        }
    }

    /// Live records not on the server yet read "queued"; everything else in the diary was approved.
    var status: String { store.live != nil && entry.serverID == nil ? "queued" : "approved" }
    var isEstimate: Bool { entry.items.contains { $0.source == .estimate || $0.source == .photo } }

    var card: some View {
        let m = entry.macros
        return HStack(alignment: .center, spacing: 12) {
            FoodIconView(name: entry.items.first?.name ?? entry.displayTitle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // An estimate shows its badge in place of the status word, so the line never truncates.
                    Text("\(entry.meal.title) · \(Clock.time(entry.time))\(isEstimate ? "" : " · \(status)")")
                        .font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    if isEstimate { Badge(kind: .estimate, text: "Estimate").fixedSize() }
                }
                Text(entry.displayTitle).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink).lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Fmt.n(m.kcal)).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                    Text("kcal").font(TypeScale.caption).foregroundStyle(look.mute)
                }
                Text("\(Fmt.n(m.protein)) g protein").font(TypeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
            }
            .fixedSize()
            if onTap != nil {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
                    .padding(.leading, -7).padding(.trailing, -3)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .relaySurface(radius: 16)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
