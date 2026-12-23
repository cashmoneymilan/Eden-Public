import SwiftUI

struct OpenItemRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var item: OpenItem
    var freshStart = false
    var checkInSlot: CheckInSlot? = nil
    var navigated: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var destination: Destination?
    @State private var error: String?
    enum Destination: Identifiable {
        case route(OpenItem.Route), label(String, String)
        var id: String {
            switch self { case .route(let route): String(describing: route); case .label(_, let id): "label." + id }
        }
    }
    private var actions: [OpenItem.Action] {
        if freshStart, item.kind == .groceries {
            let choices = OpenItems.groceryActions(store: store, now: store.now)
            return choices.isEmpty ? item.actions : choices
        }
        return item.actions
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                icon.frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(typeScale.body).foregroundStyle(look.ink)
                    if let detail = item.detail { Text(detail).font(typeScale.label).foregroundStyle(look.mute) }
                }
            }
            if freshStart && item.kind == .groceries {
                VStack(spacing: 8) { buttons }
            } else {
                EdenAdaptiveRow(spacing: 8) { buttons }
            }
            if let error { Text(error).font(typeScale.label).foregroundStyle(look.amber) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if item.kind == .goalSuggestion, let action = item.actions.first, case .perform(.goal(let change)) = action.effect {
                store.goalSuggestionPrefs.selected[store.todayKey] = change.goal.id
            }
        }
        .sheet(item: $destination) { destination in
            destinationView(destination).protoSheet(look, store: store).presentationDetents([.large])
        }
    }
    private var buttons: some View {
        ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
            Button(action.label) { act(action.effect) }
                .buttonStyle(RelayButton(kind: index == 0 ? .primary : .secondary, full: true, compact: true))
        }
    }
    @ViewBuilder private var icon: some View {
        switch item.kind {
        case .meal(let meal): FoodIconView(name: meal.title, size: 28)
        case .halfSaved where item.actions.contains(where: { if case .snapLabel = $0.effect { return true }; return false }):
            FoodIconView(name: item.title, size: 28)
        default: Image(systemName: symbol).font(typeScale.secondary).foregroundStyle(look.ink).frame(width: 32, height: 32).background(Circle().fill(look.raise))
        }
    }
    private var symbol: String {
        switch item.kind {
        case .supplements: "pills"
        case .peptideDue, .peptideSetup: "syringe"
        case .weighIn: "scalemass"
        case .groceries: "basket"
        case .halfSaved: "exclamationmark.circle"
        case .whoopStale: "battery.25"
        default: "checkmark.circle"
        }
    }
    private func act(_ effect: OpenItem.Effect) {
        do {
            let applied: ActionRegistry.Applied?
            switch effect {
            case .perform:
                applied = try store.chat.registry.perform(.resolveOpenItems([.init(id: item.id, effect: effect)]), source: .you)
            case .resolveHalfSaved(let ids, let how): applied = try store.chat.registry.perform(.resolveHalfSaved(ids: ids, void: how == .void), source: .you)
            case .open(.meal(let meal)):
                store.capture.beginTyping(prefill: "", notice: nil, source: .food(meal)); return
            case .open(.weighIn): store.capture.beginTyping(prefill: "weigh in ", source: .sheet); return
            case .open(.evening): store.ui.pendingJump = "evening"; navigated(); return
            case .open(let route): destination = .route(route); return
            case .snapLabel(let name, let id): destination = .label(name, id); return
            case .open(.whoopApp):
                // WHOOP's app opens on its own scheme; without it installed, its App Store page.
                let app = URL(string: "whoop://")!, store = URL(string: "https://apps.apple.com/app/whoop/id933944389")!
                UIApplication.shared.open(app) { opened in if !opened { UIApplication.shared.open(store) } }
                return
            case .dismiss:
                // "Not now" hides this item until the next quiet spell (its id carries the last day WHOOP sent data).
                store.openItemPrefs.left.insert(item.id); return
            }
            if let applied {
                if let checkInSlot { NDScheduler.shared.answeredCheckIn(checkInSlot, store: store) }
                store.capture.showToast(Toast(title: applied.summary, detail: nil, undo: applied.undo))
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    @ViewBuilder private func destinationView(_ destination: Destination) -> some View {
        switch destination {
        case .label(let name, let id): LivePhotoCapture(labelOnly: true, prefilledName: name, halfSavedID: id)
        case .route(.goal(let id)): GoalSheet(goalID: id)
        case .route(.groceries): NavigationStack { GroceriesPage() }
        case .route(.supplements): DrillSheet(spec: .init(page: .supplements))
        case .route(.peptideSetup): PeptideSetupSheet()
        case .route(.peptides):
            if let plan = store.care.peptides.first(where: { item.id == "peptide.\($0.id).\(store.todayKey)" }) {
                PeptideLogSheet(plan: plan)
            } else { ScrollView { PeptideSection().padding(20) } }
        case .route(.settings): SettingsView()
        case .route(.weeklyCheckIn): NavigationStack { WeeklyCheckInView(closable: true) }
        default: EmptyView()
        }
    }
}

struct OpenItemsList: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var checkInSlot: CheckInSlot? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let items = OpenItems.forDisplay(store: store, now: store.now)
        LBSheet {
            Page(spacing: 18) {
                DetailHeader(title: "Fresh start", subtitle: "Anything still open")
                if items.isEmpty { Text("All caught up").font(typeScale.body).foregroundStyle(look.mute) }
                ForEach(items) { item in
                    OpenItemRow(item: item, freshStart: true, checkInSlot: checkInSlot, navigated: { dismiss() })
                    Rule()
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: items)
        }
        .captureHost(toastInset: 24)
    }
}

struct LTCheckInCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var slot: CheckInSlot
    /// Today's card reads "Check-in" whatever the hour; the stream used the slot's name.
    var title: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showAll = false
    var body: some View {
        // Both slots read the current list. No stale copy of unanswered midday meals is appended in the evening.
        let items = OpenItems.forDisplay(store: store, now: store.now).filter { !$0.backlog }
        LTCoachTurn(provenance: title ?? slot.title, verdict: items.isEmpty ? "All caught up" : (min(items.count, 3) == 1 ? "One quick thing" : "\(min(items.count, 3)) quick things"), detail: nil) {
            ForEach(Array(items.prefix(3))) { item in
                OpenItemRow(item: item, checkInSlot: slot)
                Rule()
            }
            if items.count > 3 {
                Button("\(items.count - 3) more when you have time") { showAll = true }
                    .buttonStyle(.plain).font(typeScale.label).foregroundStyle(look.accentInk)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: items)
        .onAppear { store.openItemPrefs.markShown(slot, day: store.todayKey) }
        .sheet(isPresented: $showAll) { OpenItemsList(checkInSlot: slot).protoSheet(look, store: store).presentationDetents([.large]) }
    }
}
