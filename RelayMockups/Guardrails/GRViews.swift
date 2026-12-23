import SwiftUI

// Level-4 "I": Eden's guardrails (what Eden may change on its own) and "What Eden did" (the activity log).
// Storyboards: shots/level4/guardrails-1.png, guardrails-2.png, guardrails-glass-1.png.
//
// Debug launch arg: --gr-open settings|log   presents that screen on launch.

// MARK: Coach guardrails

struct GRSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let g = store.chat.guardrails
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: "What Eden can do", subtitle: "On its own, inside these limits. All of it is logged.").appear()
                Panel(padding: 14) {
                    ForEach(GRArea.allCases, id: \.self) { a in
                        area(a, g)
                        Rule().padding(.vertical, 4)
                    }
                    Text("Food targets").font(TypeScale.section).foregroundStyle(look.ink).padding(.top, 6).padding(.bottom, 2)
                    Text("Calorie and protein targets always ask first.").font(TypeScale.label).foregroundStyle(look.mute)
                        .padding(.bottom, 6)
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationBarTitleDisplayMode(.inline)
    }

    func area(_ a: GRArea, _ g: GRSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(a.title).font(TypeScale.section).foregroundStyle(look.ink)
            Picker(a.title, selection: Binding(get: { g.mode(a) }, set: { g.set(a, $0) })) {
                ForEach(GRMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(g.mode(a).line).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6).padding(.bottom, 4)
    }
}

// MARK: What Coach did

struct GRActivityLog: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var coachOnly = LaunchArgs.has("--gr-coach-only")

    var body: some View {
        let all = store.activity.entries.sorted { $0.time > $1.time }
        let shown = coachOnly ? all.filter { $0.source == .coach } : all
        let today = store.clock.todayKey
        let days = Dictionary(grouping: shown) { Clock.key($0.time) }.sorted { $0.key > $1.key }
        let todayCount = all.filter { Clock.key($0.time) == today }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: "What Eden did",
                             subtitle: "\(store.clock.dayTitle) · \(todayCount == 1 ? "1 change" : "\(todayCount) changes") today").appear()
                HStack(spacing: 8) {
                    chip("All", on: !coachOnly) { coachOnly = false }
                    chip("Eden only", on: coachOnly) { coachOnly = true }
                }
                if days.isEmpty {
                    Text(coachOnly ? "Eden hasn't changed anything yet." : "Nothing changed yet.")
                        .font(TypeScale.secondary).foregroundStyle(look.mute).padding(.horizontal, 4)
                }
                ForEach(days, id: \.key) { day in
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: title(day.key, today: today))
                        Panel(padding: 14) {
                            ForEach(Array(day.value.enumerated()), id: \.element.id) { i, e in
                                GRActivityRow(entry: e)
                                if i < day.value.count - 1 { Rule(inset: 68) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 30)
            .animation(.snappy, value: coachOnly)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationBarTitleDisplayMode(.inline)
    }

    func title(_ key: DayKey, today: DayKey) -> String {
        if key == today { return "Today" }
        if key == store.clock.key(-1) { return "Yesterday" }
        return Clock.date(fromKey: key).map { Clock.format($0, "EEEE, MMMM d") } ?? key
    }

    func chip(_ text: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(on ? look.onPrimary : look.ink)
                .padding(.horizontal, 13).frame(height: 32)
                .background {
                    if on { Capsule().fill(look.primaryFill) }
                    else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.12) : Color.white.opacity(0.15)) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct GRActivityRow: View {
    var entry: ActivityEntry
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var source: String {
        switch entry.source {
        case .you: return "You"
        case .coach: return "Eden"
        case .fastPath: return "Matched on this phone"
        }
    }

    var body: some View {
        let canUndo = store.activity.canUndo(entry.id)
        HStack(alignment: .top, spacing: 12) {
            Text(Clock.time(entry.time)).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                .lineLimit(1).fixedSize().frame(width: 56, alignment: .leading).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle().fill(entry.source == .coach ? look.accentInk : look.faint).frame(width: 6, height: 6)
                    Text(source).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(entry.source == .coach ? look.accentInk : look.mute)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(entry.summary).font(.system(size: 16, weight: .medium))
                        .foregroundStyle(entry.undone ? look.faint : look.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    if entry.undone {
                        Text("Undone").font(TypeScale.caption).foregroundStyle(look.faint)
                    } else if canUndo {
                        Button("Undo") { withAnimation(.snappy) { _ = store.activity.undo(entry.id) } }
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Entry points

/// "What Eden did" as a link: a list line (Life Thread's History) or quiet text (Life Canvas's Asked today).
struct GRActivityLink: View {
    var quiet = false
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let today = store.activity.entries.filter { Clock.key($0.time) == store.clock.todayKey }.count
        NavigationLink { GRActivityLog() } label: {
            HStack(spacing: 8) {
                Text("What Eden did").font(quiet ? TypeScale.secondary : .system(size: 16, weight: .medium))
                    .foregroundStyle(quiet ? look.mute : look.ink)
                if today > 0 { Text("\(today) today").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint) }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.system(size: quiet ? 10 : 12, weight: .semibold)).foregroundStyle(look.faint)
            }
            .padding(.horizontal, 4).padding(.vertical, quiet ? 7 : 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension GRSettings {
    /// Settings row detail ("Food logs, Workouts: tell me after").
    var summary: String {
        let tell = GRArea.allCases.filter { mode($0) == .tell }.count
        let off = GRArea.allCases.filter { mode($0) == .off }.count
        let ask = GRArea.allCases.count - tell - off
        return [(ask, "ask first"), (tell, "tell me after"), (off, "off")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }
}

/// `--gr-open settings|log`: presents that screen on launch, for review.
struct GRLaunch: ViewModifier {
    var look: Look
    @Environment(AppStore.self) private var store
    @State private var open: String?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { open != nil }, set: { if !$0 { open = nil } })) {
                NavigationStack {
                    Group { if open == "log" { GRActivityLog() } else { GRSettingsView() } }
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(role: .close) { open = nil }.tint(look.ink) } }
                }
                .protoSheet(look, store: store).presentationDetents([.large])
            }
            .task {
                guard let v = LaunchArgs.value("--gr-open"), v == "settings" || v == "log" else { return }
                // After the launch demos (capture, engine demo) have had time to land.
                try? await Task.sleep(for: .seconds(LaunchArgs.has("--engine-demo") || LaunchArgs.has("--demo-capture") ? 9 : 1))
                if store.ui.showCoach || store.ui.showSettings || store.ui.showCaptureSheet {
                    store.ui.showCoach = false; store.ui.showSettings = false; store.ui.showCaptureSheet = false
                    try? await Task.sleep(for: .milliseconds(700))
                }
                open = v
            }
    }
}
