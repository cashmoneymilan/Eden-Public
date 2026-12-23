import SwiftUI
import Observation
import UserNotifications

enum FreshStartMode: String, Identifiable { case choose, tap, talk; var id: String { rawValue } }
@Observable final class FreshStartCenter {
    static let shared = FreshStartCenter()
    var open: FreshStartMode?
}

struct FreshStartBanner: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        Panel(padding: 16) {
            Text("Fresh start").font(.system(size: 23, design: .serif)).foregroundStyle(look.ink)
            Text("Clear what's piled up and set the basics. About 5 minutes.")
                .font(TypeScale.body).foregroundStyle(look.mute).padding(.top, 4)
            HStack(spacing: 10) {
                Button("Tap through") { FreshStartCenter.shared.open = .tap }.buttonStyle(RelayButton(kind: .primary, full: true))
                Button("Talk it through") { FreshStartCenter.shared.open = .talk }.buttonStyle(RelayButton(kind: .secondary, full: true))
                    .plusGated("Talk it through", store: store)
            }.padding(.top, 14)
        }
    }
}

struct FreshStartLaunch: ViewModifier {
    var look: Look
    @Environment(AppStore.self) private var store
    private var center: FreshStartCenter { .shared }
    func body(content: Content) -> some View {
        content.fullScreenCover(item: Binding(get: { center.open }, set: { center.open = $0 })) { mode in
            FreshStartHost(mode: mode).environment(store).environment(\.look, look)
                .tint(look.accentInk).preferredColorScheme(store.settings.preferredScheme)
        }
        .task {
            #if DEBUG
            if let raw = LaunchArgs.value("--fs-open"), let mode = FreshStartMode(rawValue: raw) {
                try? await Task.sleep(for: .milliseconds(1700))
                center.open = mode
            }
            #endif
        }
    }
}

private struct FreshStartHost: View {
    @State var mode: FreshStartMode
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        switch mode {
        case .tap: FreshStartFlow(close: { FreshStartCenter.shared.open = nil })
        case .talk: VoiceModeView(day: store.todayKey, opening: "Start my fresh start.")
        case .choose:
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("Fresh start").font(TypeScale.pageTitle)
                    Spacer()
                    Button("Close") { FreshStartCenter.shared.open = nil }.buttonStyle(.plain)
                }
                Text("Clear what's piled up and set the basics. About 5 minutes.").font(TypeScale.body).foregroundStyle(look.mute)
                Button("Tap through") { mode = .tap }.buttonStyle(RelayButton(kind: .primary, full: true))
                Button("Talk it through") { mode = .talk }.buttonStyle(RelayButton(kind: .secondary, full: true))
                    .plusGated("Talk it through", store: store)
                Spacer()
            }.padding(20).foregroundStyle(look.ink).background(PageBackground())
        }
    }
}

struct FreshStartFlow: View {
    var close: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 1
    @State private var error: String?
    @State private var clearSelection: [ResolvedItem] = []
    @State private var confirmClear = false
    @State private var lastApplied: ActionRegistry.Applied?
    private let titles = ["Clear the slate", "Goals", "Supplements", "Peptides", "Weigh-in", "Reminders", "You're fresh."]
    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(titles[step - 1]).font(TypeScale.pageTitle).foregroundStyle(look.ink)
                    content
                    if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
            }.scrollIndicators(.hidden)
            footer
        }
        .background(PageBackground().ignoresSafeArea())
        .animation(reduceMotion ? nil : .snappy, value: step)
        .captureHost(toastInset: 24)
        .confirmationDialog("Clear \(clearCount) items? Nothing is deleted from history.", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear the rest") { apply(.resolveOpenItems(clearSelection)) }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear {
            #if DEBUG
            if let n = LaunchArgs.value("--fs-step").flatMap(Int.init), (1...7).contains(n) { step = n }
            #endif
        }
    }
    private var clearCount: Int {
        clearSelection.reduce(0) { count, selection in
            switch selection.effect {
            case .resolveHalfSaved(let ids, _): count + ids.count
            case .perform(.checkPantry(let ids, _)): count + ids.count
            default: count
            }
        }
    }
    private var topBar: some View {
        HStack(spacing: 12) {
            if step > 1 {
                Button { step -= 1; error = nil } label: {
                    Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Back")
            }
            HStack(spacing: 4) {
                ForEach(1...7, id: \.self) { n in
                    Capsule().fill(n <= step ? look.accent : look.track).frame(width: n == step ? 18 : 8, height: 4)
                }
            }.accessibilityElement(children: .ignore).accessibilityLabel("Step \(step) of 7")
            Spacer()
            if step < 7 { Button("Skip step") { next() }.buttonStyle(.plain).font(TypeScale.label) }
            Button("Close", action: close).buttonStyle(.plain).font(TypeScale.label)
        }.foregroundStyle(look.mute).padding(.horizontal, 16).padding(.top, 6).frame(height: 56)
    }
    @ViewBuilder private var content: some View {
        switch step {
        case 1: FreshStartSlate(applied: { lastApplied = $0 })
        case 2: FreshStartGoals()
        case 3: OBSupplementsStep()
        case 4:
            if store.care.peptides.isEmpty { PeptideSetupForm(close: next) }
            else { PeptideSection() }
        case 5: FreshStartWeight(next: next)
        case 6: FreshStartReminders()
        default:
            Text("Eden checks in at 12:30 and 8:30.").font(TypeScale.body).foregroundStyle(look.mute)
        }
    }
    private var footer: some View {
        VStack(spacing: 10) {
            if step == 1 {
                if let applied = lastApplied, applied.canUndo() {
                    Button("Undo \(applied.summary.lowercased())") { applied.undo(); lastApplied = nil }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                }
                Button("Clear the rest") {
                    clearSelection = OpenItems.clearRest(store: store, now: store.now)
                    confirmClear = true
                }.buttonStyle(RelayButton(kind: .secondary, full: true))
                    .disabled(OpenItems.clearRest(store: store, now: store.now).isEmpty)
            }
            Button(step == 7 ? "Done" : step == 2 ? "Looks right" : step == 4 && !store.care.peptides.isEmpty ? "Already set" : "Next") {
                if step == 7 {
                    if apply(.freshStartDone(true)) { close() }
                } else { next() }
            }.buttonStyle(RelayButton(kind: .primary, full: true))
        }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
    }
    private func next() { step = min(7, step + 1); error = nil }
    @discardableResult private func apply(_ action: AppAction) -> Bool {
        do { lastApplied = try store.chat.registry.perform(action, source: .you); error = nil; return true }
        catch { self.error = error.localizedDescription; return false }
    }
}

private struct FreshStartSlate: View {
    var applied: (ActionRegistry.Applied) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Set<String> = []
    @State private var error: String?
    private struct Group: Identifiable {
        var id: String
        var title: String
        var items: [OpenItem]
        var latest: String
    }
    private var groups: [Group] {
        let drafts = OpenItems.drafts(store)
        let items = OpenItems.compute(store: store, now: store.now).filter { $0.kind == .halfSaved || $0.kind == .groceries }
        return Dictionary(grouping: items) { item in
            item.kind == .groceries ? "groceries" : drafts.first { $0.id == item.id }?.resource ?? "unfinished"
        }.map { key, items in
            let names = ["foods": "Half-saved foods", "workouts": "Half-saved workouts", "intakes": "Half-saved meals", "supplements": "Half-saved supplements", "peptides": "Half-saved peptides", "weigh-ins": "Half-saved weigh-ins", "groceries": "Groceries to check"]
            let sorted = items.sorted { a, b in
                let ad = drafts.first { $0.id == a.id }.map { OpenItems.recordDay($0.record) } ?? ""
                let bd = drafts.first { $0.id == b.id }.map { OpenItems.recordDay($0.record) } ?? ""
                return ad == bd ? a.id < b.id : ad > bd
            }
            return Group(id: key, title: names[key] ?? "Unfinished items", items: sorted,
                         latest: key == "groceries" ? (store.groceries.pantry.filter(\.toCheck).map { store.groceries.pantryDate($0) }.max() ?? "")
                            : (drafts.filter { d in items.contains { $0.id == d.id } }.map { OpenItems.recordDay($0.record) }.max() ?? ""))
        }.sorted { $0.latest == $1.latest ? $0.id < $1.id : $0.latest > $1.latest }
    }
    var body: some View {
        let groups = groups
        VStack(alignment: .leading, spacing: 14) {
            if let group = groups.first {
                Text(group.id == "groceries"
                     ? "From your Instacart orders. Tell Life what's still in the kitchen."
                     : "Things Life started saving but never finished. They don't count toward anything yet. Clearing them never deletes your history.")
                    .font(TypeScale.label).foregroundStyle(look.mute)
                Panel(padding: 16) {
                    Text("\(group.title) · \(group.id == "groceries" ? store.groceries.pantry.filter(\.toCheck).count : group.items.count)")
                        .font(.system(size: 22, design: .serif)).foregroundStyle(look.ink)
                    if group.id == "groceries" {
                        GroceriesToCheckList(applied: applied)
                    } else if expanded.contains(group.id) {
                        ForEach(group.items) { item in Rule().padding(.vertical, 10); OpenItemRow(item: item) }
                    } else {
                        Text(group.items.map(\.title).joined(separator: "\n")).font(TypeScale.body).foregroundStyle(look.mute).padding(.vertical, 12)
                        Button("Not needed for all") {
                            do {
                                let choices = group.items.map { ResolvedItem(id: $0.id, effect: .resolveHalfSaved(ids: [$0.id], how: .void)) }
                                applied(try store.chat.registry.perform(.resolveOpenItems(choices), source: .you)); error = nil
                            } catch { self.error = error.localizedDescription }
                        }.buttonStyle(RelayButton(kind: .primary, full: true))
                        Button("Go one by one") { expanded.insert(group.id) }.buttonStyle(RelayButton(kind: .secondary, full: true)).padding(.top, 8)
                    }
                }
                if groups.count > 1 { Text(groups.count == 2 ? "One more after this" : "\(groups.count - 1) more after this").font(TypeScale.label).foregroundStyle(look.mute) }
            } else {
                Text("Nothing piled up. Nice.").font(TypeScale.body).foregroundStyle(look.mute)
            }
            if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
        }.animation(reduceMotion ? nil : .snappy, value: groups.flatMap(\.items))
    }
}

private struct FreshStartGoals: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        GoalsEditorPanel()
    }
}

private struct FreshStartWeight: View {
    var next: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var weight = ""
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let weight = store.body.weight(on: store.todayKey) {
                Text("\(store.weightUnit.show(weight)) today").font(TypeScale.body).foregroundStyle(look.ink)
                Button("Done", action: next).buttonStyle(RelayButton(kind: .primary, full: true))
            } else {
                PeptideNumberField(title: "Weight · \(store.weightUnit.symbol)", text: $weight)
                Button("Save") {
                    guard let value = store.weightUnit.parse(weight), value.isFinite, value > 0 else { error = "Enter your weight in \(store.weightUnit.symbol)."; return }
                    do { _ = try store.chat.registry.perform(.weighIn(value), source: .you); error = nil }
                    catch { self.error = error.localizedDescription }
                }.buttonStyle(RelayButton(kind: .primary, full: true))
                Button("Skip", action: next).buttonStyle(RelayButton(kind: .secondary, full: true))
            }
            if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
        }
    }
}

private struct FreshStartReminders: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var status = "Checking notification permission…"
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Supplement & peptide reminders", isOn: Binding(get: { store.settings.careReminders }, set: { set(care: $0, coach: store.settings.coachCheckIns) }))
            Toggle("Eden check-ins", isOn: Binding(get: { store.settings.coachCheckIns }, set: { set(care: store.settings.careReminders, coach: $0) }))
            Text("At 12:30 and 8:30, Eden asks about anything still open. No notification if you've opened Life in the last 2 hours.")
                .font(TypeScale.caption).foregroundStyle(look.mute)
            Text(status).font(TypeScale.label).foregroundStyle(look.mute)
            Button("Allow notifications") {
                Task {
                    do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); await readStatus(); await NDScheduler.shared.reschedule(store) }
                    catch { self.error = error.localizedDescription }
                }
            }.buttonStyle(RelayButton(kind: .secondary, full: true))
            if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
        }.font(TypeScale.body).foregroundStyle(look.ink).tint(look.accent).task { await readStatus() }
    }
    private func set(care: Bool, coach: Bool) {
        do { _ = try store.chat.registry.perform(.reminderSettings(care: care, coach: coach), source: .you); error = nil }
        catch { self.error = error.localizedDescription }
    }
    private func readStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: status = "Notifications allowed"
        case .denied: status = "Notifications are off in iPhone Settings"
        case .notDetermined: status = "Notifications haven't been allowed yet"
        @unknown default: status = "Notification permission unavailable"
        }
    }
}
