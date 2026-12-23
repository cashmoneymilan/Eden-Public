import SwiftUI

// Life Next (variant c, Life Thread's frame + the best of Canvas): pinned answers at the top of today's stream,
// "Asked today" in History, and the meal page a meal card opens (edit amounts, delete).
//
// Pins reuse Canvas's naming and replace logic (`LCAnswers.derive`): every block an answer shows has a stable name
// (metric + range for a chart), the newest answer owns a name, and a pin is kept by name. So asking for the same
// chart again replaces the pinned one with the new answer. LNRecipeStore persists the per-day recipe and history.

extension EnvironmentValues {
    /// Opens a logged meal (Life Next pushes its meal page). nil where meals don't open.
    @Entry var ltOpenMeal: ((UUID) -> Void)? = nil
}

extension LCCanvasState {
    /// Life Next's pins (separate from Life Canvas's page state).
    static let lnKey = "ln.pinned.day"
}

extension AppStore {
    /// Today's questions and answers, named the Canvas way, with this phone's pins.
    func lnAnswers(day: DayKey, pins: LNRecipeStore) -> LCAnswers {
        LCAnswers.derive(messages: chat.ltMessages(on: day), pinned: pins.pinned, removed: [])
    }

    /// The group (question + what its answer shows) a reply belongs to, if it can be pinned: answered questions
    /// only, not logs or changes ("said"), and not an older answer whose chart a newer one replaced.
    func lnPinGroup(for reply: ChatMessage, day: DayKey, pins: LNRecipeStore) -> LCAnswerGroup? {
        guard reply.role == .assistant, reply.status == .complete, reply.mode != .local else { return nil }
        guard !reply.blocks.isEmpty || reply.mode == .chatgpt || reply.mode == .demo else { return nil }
        let messages = chat.ltMessages(on: day)
        guard let i = messages.firstIndex(where: { $0.id == reply.id }), i > 0, messages[i - 1].role == .user else { return nil }
        let question = messages[i - 1].id
        return LCAnswers.derive(messages: messages, pinned: pins.pinned, removed: []).groups
            .first { $0.id == question && !$0.said }
    }
}

// MARK: Pinned

/// Ordered, persisted recipe; its header remains reachable even after the last block is removed.
struct LNPinnedSection: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins
    @Environment(\.look) var look
    @State private var showHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionHeader(title: "Top of today", detail: "your pins and Life's picks")
                Button { showHistory = true } label: {
                    Label("Canvas history", systemImage: "clock.arrow.circlepath").labelStyle(.iconOnly)
                }
                .buttonStyle(.plain).foregroundStyle(look.accentInk)
            }
            // The change chip and the evening "came in / went out" note read like developer notes (the user, 2026-10-09);
            // the full history stays behind the clock button.
            ForEach(pins.current.blocks) { block in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        if block.source == .pinned {
                            Image(systemName: "pin.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(look.accentInk)
                        }
                        Text(block.label).font(typeScale.label).foregroundStyle(look.mute)
                        Text(block.source == .pinned ? "· pinned by you" : "· \(pins.current.moment == .evening ? "for tonight" : "for this morning")")
                            .font(typeScale.caption).foregroundStyle(look.faint)
                        Spacer()
                        Button(block.source == .pinned ? "Unpin" : "Hide") {
                            withAnimation(reduceMotion ? nil : .snappy) {
                                if block.source == .pinned {
                                    pins.apply(.remove(block.name), time: store.clock.now, why: "Unpinned \(block.label)")
                                } else {
                                    pins.hide(block.name, label: block.label, time: store.clock.now)
                                }
                            }
                        }.buttonStyle(.plain).font(typeScale.label).foregroundStyle(look.accentInk)
                    }
                    content(block.spec)
                }
            }
            if !pins.hiddenLabels.isEmpty {
                HStack(spacing: 6) {
                    Text("Hidden today: \(pins.hiddenLabels.joined(separator: ", "))").font(typeScale.caption).foregroundStyle(look.faint)
                        .lineLimit(1)
                    Spacer()
                    Button("Show again") { withAnimation(reduceMotion ? nil : .snappy) { pins.showHidden(time: store.clock.now) } }
                        .buttonStyle(.plain).font(typeScale.label).foregroundStyle(look.accentInk)
                }
            }
        }
        .sheet(isPresented: $showHistory) {
            LNRecipeHistory().environment(pins).protoSheet(look, store: store).presentationDetents([.medium, .large])
        }
    }

    var eveningTime: String {
        guard let batch = pins.current.eveningBatch,
              let change = pins.current.history.first(where: { $0.batch == batch }) else { return "" }
        return " · \(Clock.time(change.time))"
    }

    func changeLabel(_ changes: [LNRecipeChange]) -> String {
        let count = changes.count
        let added = changes.filter { $0.kind == .add }.count
        let removed = changes.filter { $0.kind == .remove }.count
        if added > 0, added == removed, added + removed == count { return "\(added) swapped" }
        let kinds = Set(changes.map { $0.kind.rawValue })
        let word = kinds.count == 1 ? (changes[0].kind == .add ? "added" : changes[0].kind == .remove ? "removed" : "replaced") : "changed"
        return "\(count) block\(count == 1 ? "" : "s") \(word)"
    }

    @ViewBuilder func content(_ spec: LNRecipeSpec) -> some View {
        switch spec {
        case .answer(let spec): BlockView(block: spec)
        case .text(let text): Text(text).font(typeScale.body).foregroundStyle(look.ink)
        case .brief: LCBriefBlock()
        case .bodyPair: LCBodyPair()
        case .plan: LBPlanBlock()
        case .checkIn: LBCheckInBlock()
        case .tonight: TonightPanel()
        case .freshStart: FreshStartBanner()
        }
    }
}

struct LNRecipeHistory: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins
    @Environment(\.look) private var look

    var body: some View {
        LBSheet {
            Page(spacing: 18) {
                DetailHeader(title: "Canvas history", subtitle: store.clock.dayTitle)
                ForEach(pins.current.history.reversed()) { change in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Clock.time(change.time)).font(typeScale.caption).foregroundStyle(look.faint)
                        HStack(alignment: .firstTextBaseline) {
                            Text(change.summary).font(typeScale.body).foregroundStyle(look.ink)
                            Spacer()
                            Button("Undo") { pins.undo(change.id, time: store.clock.now) }
                                .buttonStyle(.plain).foregroundStyle(look.accentInk)
                                .disabled(!pins.current.canUndo(change))
                        }
                        Text(change.why).font(typeScale.secondary).foregroundStyle(look.mute)
                        if !pins.current.canUndo(change) {
                            Text(pins.current.history.contains { $0.undoOf == change.id } ? "Undone" : "A newer change uses this block")
                                .font(typeScale.caption).foregroundStyle(look.faint)
                        }
                    }
                    Rule()
                }
            }
        }
    }
}

/// Pin / Pinned under an answer.
struct LNPinButton: View {
    @EdenTypography private var fontScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    var group: LCAnswerGroup
    /// Called after pinning so the shell can keep this answer on screen (the top section grows above it).
    var keepInView: () -> Void = {}
    @Environment(LNRecipeStore.self) private var pins: LNRecipeStore?
    @Environment(\.look) var look

    var body: some View {
        let already = !group.pinned && (pins?.shownByLife(group.blocks.map(\.name)) ?? false)
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { pins?.pin(group, !group.pinned, time: store.clock.now) }
            keepInView()
        } label: {
            Label(group.pinned ? "Pinned · Unpin" : already ? "On top already" : "Pin to the top",
                  systemImage: group.pinned ? "pin.fill" : "pin")
                .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(already ? look.faint : look.accentInk)
        }
        .buttonStyle(.plain)
        .disabled(already)
        .labelStyle(LTTightLabel())
        .accessibilityHint(group.pinned ? "Takes it off the top of today" : "Keeps this on Today, updating itself, until you unpin it")
    }
}

// MARK: Asked today

/// Today's questions, newest first, each with where its answer is. Tap goes back to it in the conversation.
struct LNAskedToday: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var open: (UUID) -> Void
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins: LNRecipeStore?
    @Environment(\.look) var look

    var body: some View {
        let answers = pins.map { store.lnAnswers(day: store.todayKey, pins: $0) }
        let asked = (answers?.asked ?? []).reversed()
        Page(spacing: 18) {
            DetailHeader(title: "Asked today", subtitle: asked.isEmpty ? "Nothing asked yet" : "\(asked.count) question\(asked.count == 1 ? "" : "s")").appear()
            VStack(spacing: 0) {
                ForEach(Array(asked.enumerated()), id: \.element.id) { i, a in
                    let group = answers?.groups.first { g in
                        if case .shown(let id) = a.status { return g.id == id }
                        return false
                    }
                    Button { open(a.id) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(Clock.time(a.date)).font(typeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                                .frame(width: 62, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(a.question).font(typeScale.body).foregroundStyle(look.ink).lineLimit(2)
                                Text(status(a, group)).font(typeScale.caption).foregroundStyle(group?.pinned == true && group?.id == a.id ? look.accentInk : look.mute)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                        }
                        .padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < asked.count - 1 { Rule() }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    func status(_ a: LCAskedItem, _ g: LCAnswerGroup?) -> String {
        if case .working = a.status { return "Eden is working on it" }
        if g?.pinned == true { return g?.id == a.id ? "Pinned" : "Replaced by a newer answer" }
        if let line = g?.line, g?.id == a.id { return line }
        return "In the conversation"
    }
}

// MARK: Meal

/// A logged meal from Life Next's stream: totals, each item (tap to change the amount, move or delete it), what
/// you said, and Remove. Every change goes through the action registry.
struct LNMealPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var entryID: UUID
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var item: FoodItemRef?

    var body: some View {
        Group {
            if let e = store.food.entries.first(where: { $0.id == entryID }) {
                let m = e.macros
                Page(spacing: 20) {
                    DetailHeader(title: e.displayTitle, subtitle: "\(e.meal.title) · \(store.clock.relativeDay(e.time)), \(Clock.time(e.time))").appear()
                    Panel(padding: 16) {
                        Grid(horizontalSpacing: 14) {
                            GridRow {
                                MiniStat(label: "Calories", value: Fmt.n(m.kcal), color: Domain.calories(look))
                                MiniStat(label: "Protein", value: Fmt.n(m.protein), unit: "g", color: Domain.protein(look))
                                MiniStat(label: "Carbs", value: Fmt.n(m.carbs), unit: "g", color: Domain.carbs(look))
                                MiniStat(label: "Fat", value: Fmt.n(m.fat), unit: "g", color: Domain.fat(look))
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeader(title: "Items")
                        VStack(spacing: 0) {
                            ForEach(Array(e.items.enumerated()), id: \.element.id) { i, it in
                                Button { item = FoodItemRef(entryID: e.id, itemID: it.id) } label: { row(it) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Change the amount, move or delete")
                                if i < e.items.count - 1 { Rule() }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    if let heard = e.heard, !heard.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("You said").font(typeScale.label).foregroundStyle(look.mute)
                            Text("“\(heard)”").font(.system(size: 18 * fontScale, design: .serif)).foregroundStyle(look.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 4)
                    }
                    Button("Delete this meal", role: .destructive) { remove(e) }
                        .buttonStyle(RelayButton(kind: .secondary, full: true, destructive: true))
                }
            } else {
                Page { DetailHeader(title: "Meal removed", subtitle: nil) }
            }
        }
        .sheet(item: $item) { ref in
            FoodItemDetail(ref: ref).protoSheet(look, store: store).presentationDetents([.large])
        }
    }

    func row(_ it: FoodItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            FoodIconView(name: it.name, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(it.name).font(typeScale.body).foregroundStyle(look.ink)
                HStack(spacing: 6) {
                    Text(it.amount).font(typeScale.label).foregroundStyle(look.mute)
                    Badge(kind: it.source.badge.0, text: it.source.badge.1).scaleEffect(0.9, anchor: .leading)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.n(it.kcal)) kcal").font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                Text("\(Fmt.n(it.protein)) g protein").font(typeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    func remove(_ e: FoodEntry) {
        guard let applied = store.chat.perform(.removeFoodEntry(e.id)) else { return }
        store.capture.showToast(Toast(title: "Deleted \(e.meal.title.lowercased())", detail: "\(Fmt.n(e.macros.kcal)) kcal",
                                      undo: applied.undo))
        dismiss()
    }
}
