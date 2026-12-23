import SwiftUI

/// Food (docs/design/merged-pages/groceries.html): the diary and groceries as two tabs of one page.
enum FoodSection: Hashable { case diary, groceries }

struct FoodHub: View {
    @State private var section: FoodSection
    init(start: FoodSection = .diary) { _section = State(initialValue: start) }

    var body: some View {
        let tabs = AnyView(FoodTabsBar(section: $section))
        switch section {
        case .diary: FoodTab(tabs: tabs, openGroceries: { section = .groceries })
        case .groceries: GroceriesPage(tabs: tabs)
        }
    }
}

/// Diary | Groceries, with a count on Groceries when something is waiting (to buy or just delivered).
struct FoodTabsBar: View {
    @EdenTypography private var fontScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var section: FoodSection
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        let waiting = store.groceries.needed.count + store.groceries.pantry.filter(\.toCheck).count
        HStack(spacing: 2) {
            tab("Diary", .diary, badge: 0)
            tab("Groceries", .groceries, badge: waiting)
        }
        .padding(2)
        .background(look.track, in: .rect(cornerRadius: 9))
        .accessibilityElement(children: .contain)
    }

    private func tab(_ title: String, _ value: FoodSection, badge: Int) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { section = value }
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 11 * fontScale, weight: .semibold).monospacedDigit()).foregroundStyle(look.onAccent)
                        .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(look.accent, in: .capsule)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(section == value ? (look.isGlass ? Color.white : Color(hex: 0x636366)) : .clear, in: .rect(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge > 0 ? "\(title), \(badge) waiting" : title)
        .accessibilityAddTraits(section == value ? .isSelected : [])
    }
}

/// End of today's diary: what's in the kitchen, with the way into Groceries.
struct KitchenLinkCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var open: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        let have = store.groceries.pantry.filter { !$0.toCheck }
        let low = have.filter(\.lowStock).count
        let toBuy = store.groceries.needed.count
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "basket").font(.system(size: 16)).foregroundStyle(look.mute).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(have.isEmpty ? "Groceries" : "Dinner from what you have").font(typeScale.body).foregroundStyle(look.ink)
                    Text(detail(have: have, low: low, toBuy: toBuy)).font(typeScale.label).foregroundStyle(look.mute)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text("Groceries").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.accentInk)
            }
            .padding(14)
            .background(look.accentSoft.opacity(0.5), in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(look.accent.opacity(0.35), lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    private func detail(have: [GroceryModel.Pantry], low: Int, toBuy: Int) -> String {
        var parts: [String] = []
        if !have.isEmpty {
            let names = have.prefix(3).map { $0.name.lowercased() }
            parts.append(ListFormatter.localizedString(byJoining: names).capitalizedFirst + (have.count > 3 ? " and \(have.count - 3) more" : "") + " in")
        }
        if toBuy > 0 { parts.append("\(toBuy) to buy") }
        if low > 0 { parts.append("\(low) running low") }
        return parts.isEmpty ? "Your list and what's in your kitchen" : parts.joined(separator: " · ")
    }
}
