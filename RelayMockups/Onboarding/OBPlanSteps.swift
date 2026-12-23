import SwiftUI

// "Set up my plan": routines, supplements and the daily plan, from his real data. Every change goes through the
// action registry (What Coach did, with Undo); supplements are written to his server's plan items.

// MARK: Routines

struct OBRoutinesStep: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var editing: UUID?
    @State private var name = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        let routines = store.training.routines
        VStack(alignment: .leading, spacing: 10) {
            if routines.isEmpty {
                Panel(padding: 16) {
                    Text("No routines yet. They show up here after a few logged workouts.")
                        .font(TypeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Panel(padding: 16) {
                    ForEach(Array(routines.enumerated()), id: \.element.id) { i, r in
                        row(r)
                        if i < routines.count - 1 { Rule() }
                    }
                }
                if let error {
                    Text(error).font(TypeScale.label).foregroundStyle(look.amber).padding(.horizontal, 4)
                }
                Text("Names are kept on this iPhone. Your workouts on the server keep their names.")
                    .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
            }
        }
    }

    func row(_ r: Routine) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if editing == r.id {
                    TextField("Routine name", text: $name)
                        .font(.system(size: 20, design: .serif)).foregroundStyle(look.ink)
                        .focused($focused).submitLabel(.done).onSubmit { save(r) }
                    Button("Cancel") { editing = nil; error = nil }
                        .font(.system(size: 15)).foregroundStyle(look.mute).buttonStyle(.plain)
                    Button("Save") { save(r) }
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk).buttonStyle(.plain)
                } else {
                    Text(r.name).font(.system(size: 20, design: .serif)).foregroundStyle(look.ink)
                    Spacer(minLength: 8)
                    Button("Rename") { name = r.name; error = nil; editing = r.id; focused = true }
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk).buttonStyle(.plain)
                }
            }
            Text("\(r.exercises.count) exercise\(r.exercises.count == 1 ? "" : "s") · \(r.totalSets) set\(r.totalSets == 1 ? "" : "s")")
                .font(TypeScale.label).foregroundStyle(look.mute)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(r.exercises.prefix(6).enumerated()), id: \.offset) { _, e in
                    HStack {
                        Text(e.name).font(TypeScale.secondary).foregroundStyle(look.ink.opacity(0.85)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(e.reps > 0 ? "\(e.sets) × \(e.reps)" : "\(e.sets) sets")
                            .font(TypeScale.secondary.monospacedDigit()).foregroundStyle(look.mute)
                    }
                }
                if r.exercises.count > 6 {
                    Text("and \(r.exercises.count - 6) more").font(TypeScale.caption).foregroundStyle(look.faint)
                }
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 12)
    }

    func save(_ r: Routine) {
        do {
            _ = try store.chat.registry.perform(.renameRoutine(from: r.name, to: name), source: .you)
            editing = nil
            error = nil
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't rename it."
        }
    }
}

// MARK: Supplements

struct OBSupplementsStep: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    /// Added in this session, so "Not daily" can take it back with its own Undo.
    @State private var added: [String: ActionRegistry.Applied] = [:]
    @State private var error: String?
    @State private var newName = ""
    @State private var newDose = ""
    @FocusState private var naming: Bool

    static let times = ["Morning", "Midday", "Evening", "Bedtime"]

    static func inPlan(_ s: Supplement) -> Bool { s.serverID != nil || s.requestID != nil || !s.timing.isEmpty }

    var body: some View {
        // Stable order (by name), so a row stays put when it's added.
        let list = store.care.supplements.sorted { $0.name.lowercased() < $1.name.lowercased() }
        VStack(alignment: .leading, spacing: 10) {
            if list.isEmpty {
                Panel(padding: 16) {
                    Text("Nothing here yet. Add what you take below.").font(TypeScale.secondary).foregroundStyle(look.mute)
                }
            } else {
                Panel(padding: 16) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                        row(s)
                        if i < list.count - 1 { Rule() }
                    }
                }
            }
            if store.live?.me?.legacyOwner != true { addPanel }
            if let error {
                Text(error).font(TypeScale.label).foregroundStyle(look.amber).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Adding one puts it in your daily plan. Each change has Undo in What Eden did.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var addPanel: some View {
        Panel(padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Supplement, e.g. Creatine", text: $newName)
                    .font(TypeScale.body).foregroundStyle(look.ink).focused($naming).submitLabel(.next)
                    .frame(minHeight: 44)
                Rule()
                HStack(spacing: 12) {
                    TextField("Amount, e.g. 1 scoop", text: $newDose)
                        .font(TypeScale.body).foregroundStyle(look.ink).frame(minHeight: 44)
                    Menu {
                        ForEach(Self.times, id: \.self) { t in Button(t) { addNew(t) } }
                    } label: {
                        Text("Add").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accentInk)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    }
                    .disabled(SupplementProduct.slug(newName) == nil)
                    .accessibilityLabel("Add \(newName) and choose when you take it")
                }
            }
        }
    }

    func addNew(_ time: String) {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let dose = newDose.trimmingCharacters(in: .whitespaces)
        let change = SupplementChange(action: .add, supplementID: nil, name: name, dose: dose.isEmpty ? "1 serving" : dose, timing: time)
        do {
            _ = try store.chat.registry.perform(.supplement(change), source: .you)
            newName = ""; newDose = ""; naming = false; error = nil
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't add \(name)."
        }
    }

    func row(_ s: Supplement) -> some View {
        let planned = Self.inPlan(s)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).font(TypeScale.body).foregroundStyle(look.ink)
                Text(planned ? "Every day" + (s.timing.isEmpty ? "" : " · \(s.timing)") : "In your inventory")
                    .font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer(minLength: 8)
            Menu {
                ForEach(Self.times, id: \.self) { t in
                    Button { set(s, t, planned: planned) } label: {
                        if planned && s.timing == t { Label(t, systemImage: "checkmark") } else { Text(t) }
                    }
                }
                if added[s.id] != nil {
                    Button("Not daily", role: .destructive) {
                        added.removeValue(forKey: s.id)?.undo()
                    }
                }
            } label: {
                Text(planned ? "Change" : "Add").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                    .fixedSize()
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            .accessibilityLabel(planned ? "Change when you take \(s.name)" : "Add \(s.name) to your daily plan")
        }
        .padding(.vertical, 6)
    }

    func set(_ s: Supplement, _ time: String, planned: Bool) {
        let change = SupplementChange(action: planned ? .change_time : .add, supplementID: s.id, name: s.name, dose: s.dose, timing: time)
        do {
            let applied = try store.chat.registry.perform(.supplement(change), source: .you)
            if !planned { added[s.id] = applied }
            error = nil
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't change \(s.name)."
        }
    }
}

// MARK: Daily plan

struct OBPlanStep: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var error: String?

    var body: some View {
        let items = store.care.commandments
        let off = OBPrefs.untracked(on: store.todayKey)
        VStack(alignment: .leading, spacing: 10) {
            if items.isEmpty {
                Panel(padding: 16) {
                    Text("No plan targets yet. Set them in Goals.").font(TypeScale.secondary).foregroundStyle(look.mute)
                }
            } else {
                SectionHeader(title: "Today", detail: "\(items.count - off.count) of \(items.count) tracked")
                Panel(padding: 16) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, text in
                        row(i, text, tracked: !off.contains(text))
                        if i < items.count - 1 { Rule() }
                    }
                }
            }
            if let error {
                Text(error).font(TypeScale.label).foregroundStyle(look.amber).padding(.horizontal, 4)
            }
            Text("What you track today and what ticks each item are kept on this iPhone.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
    }

    func row(_ i: Int, _ text: String, tracked: Bool) -> some View {
        let backing = store.chat.backing(for: text)
        let status = store.lbPlanStatus(i)
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { tracked }, set: { on in
                perform(.trackPlanToday(text: text, day: store.todayKey, on: on))
            })) {
                Text(text).font(TypeScale.body).foregroundStyle(tracked ? look.ink : look.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(look.accent)
            HStack(spacing: 10) {
                Menu {
                    ForEach(PlanBacking.allCases, id: \.self) { b in
                        Button { perform(.planBacking(text: text, backing: b)) } label: {
                            if b == backing { Label(b.title, systemImage: "checkmark") } else { Text(b.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(backing.title).font(TypeScale.label)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(look.mute)
                    .frame(minHeight: 32)
                }
                .accessibilityLabel("What ticks \(text): \(backing.title)")
                Spacer(minLength: 6)
                if tracked, let tag = status.tag { LBSourceTag(symbol: status.symbol, text: tag) }
            }
        }
        .padding(.vertical, 8)
    }

    func perform(_ a: AppAction) {
        do { _ = try store.chat.registry.perform(a, source: .you); error = nil }
        catch { self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't change that." }
    }
}

// MARK: Presentation

/// Hosts onboarding over the app: once after the first successful sign-in (Life Next), from Settings → Tour, or
/// from `--ob-open tour|plan` (Debug). Also keeps his routine names over freshly read routines.
struct OBLaunch: ViewModifier {
    var look: Look
    @Environment(AppStore.self) private var store
    private var center: OBCenter { OBCenter.shared }

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: Binding(get: { center.open }, set: { center.open = $0 })) { start in
                OBFlow(start: start, close: { center.open = nil })
                    .environment(store)
                    .environment(\.look, look)
                    .tint(look.accentInk)
                    .preferredColorScheme(store.settings.preferredScheme)
            }
            .onChange(of: store.training.routines.map(\.name)) { _, _ in OBPrefs.applyRoutineNames(store) }
            .onChange(of: store.live?.signedIn) { _, _ in showFirstTime() }
            .onChange(of: ConsentCenter.shared.agreed) { _, _ in
                Task { try? await Task.sleep(for: .seconds(2)); showFirstTime() }
            }
            .task {
                OBPrefs.applyRoutineNames(store)
                #if DEBUG
                if let v = LaunchArgs.value("--ob-open"), let start = OBStart(rawValue: v) {
                    try? await Task.sleep(for: .milliseconds(1600))
                    OBPrefs.applyRoutineNames(store)
                    center.open = start
                    return
                }
                #endif
                try? await Task.sleep(for: .seconds(2))
                showFirstTime()
            }
    }

    /// Once, after a real sign-in in Life Next (never during offline review or other debug launches).
    func showFirstTime() {
        guard Variant.current == .c, !OBPrefs.seen, center.open == nil, FreshStartCenter.shared.open == nil,
              LaunchArgs.value("--fs-open") == nil, !LiveDebug.offlineReview,
              let live = store.live, live.signedIn, !live.needsSignIn, ConsentCenter.allows(store) else { return }
        OBPrefs.seen = true
        // Someone new (no targets yet) needs setting up more than a tour of empty pages.
        if store.food.targets.kcal == 0, !FreshStartPrefs.done { FreshStartCenter.shared.open = .choose } else { center.open = .tour }
    }
}
