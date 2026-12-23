import SwiftUI

/// Life A: Today, Food, Training, Trends, Care, and a + circle beside the tab bar that opens the capture sheet.
///
/// iPhone's native tab bar holds at most five items (a sixth, even a search-role tab, turns into "More"), so the
/// native TabView keeps each tab's state but its bar is hidden, and `ProtoTabBar` (the Liquid Glass bar from the C2
/// concept) draws the five tabs and the +. The running workout capsule sits above it, like `tabViewBottomAccessory`.
struct ShellA: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    static let tabs: [(UIRouter.TabA, String, String)] = [
        (.today, "Today", "sun.max"), (.food, "Food", "fork.knife"), (.training, "Training", "dumbbell"),
        (.trends, "Trends", "chart.xyaxis.line"), (.care, "Care", "heart.text.square"),
    ]

    var body: some View {
        @Bindable var ui = store.ui
        TabView(selection: $ui.tabA) {
            Tab(value: UIRouter.TabA.today) { root { TodayA() } }
            Tab(value: UIRouter.TabA.food) { root { FoodTab() } }
            Tab(value: UIRouter.TabA.training) { root { TrainingTab() } }
            Tab(value: UIRouter.TabA.trends) { root { TrendsTab() } }
            Tab(value: UIRouter.TabA.care) { root { CareTab() } }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if store.training.active != nil {
                    Button { store.ui.showWorkout = true } label: {
                        LiveWorkoutCapsule().frame(height: 48).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                ProtoTabBar(items: Self.tabs.map { ($0.1, $0.2) },
                            selected: Self.tabs.firstIndex { $0.0 == ui.tabA } ?? 0,
                            onSelect: { i in ui.tabA = Self.tabs[i].0 },
                            onPlus: { ui.openCapture() })
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.training.active != nil)
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .captureHost(toastInset: store.training.active == nil ? 86 : 142)
    }

    /// Room the custom bar (and the workout capsule above it) takes at the bottom of every page.
    /// Room for Life A's tab bar (and the workout capsule above it). Life Next has no tab bar, so pages pushed there
    /// must not reserve it — it showed as an empty band at the bottom of sheets during a workout.
    static func barInset(_ workout: Bool) -> CGFloat { Variant.current == .a ? (workout ? 132 : 76) : 0 }

    func root<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        NavigationStack {
            c().toolbar(.hidden, for: .navigationBar)
                .safeAreaPadding(.bottom, Self.barInset(store.training.active != nil))
        }
        .toolbar(.hidden, for: .tabBar)
    }
}

/// Liquid Glass tab bar with a separate + circle (interactive version of `GlassTabBar`).
struct ProtoTabBar: View {
    var items: [(String, String)]
    var selected: Int
    var onSelect: (Int) -> Void
    var onPlus: () -> Void
    @Environment(\.look) var look

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    let sel = i == selected
                    Button { onSelect(i) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: items[i].1).font(.system(size: 19, weight: .regular)).frame(height: 24)
                            Text(items[i].0).font(.system(size: 10, weight: .medium)).lineLimit(1).fixedSize()
                        }
                        .foregroundStyle(sel ? look.accentInk : look.ink)
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background { if sel { Capsule().fill(look.isGlass ? Color.black.opacity(0.06) : Color.white.opacity(0.1)).padding(.horizontal, 1) } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(items[i].0)
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .capsule)
            Button(action: onPlus) {
                Image(systemName: "plus").font(.system(size: 22, weight: .medium)).foregroundStyle(look.ink)
                    .frame(width: 62, height: 62)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Log")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 0)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

/// Life B: Do and Understand. The capture row on Do replaces the +.
struct ShellB: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var ui = store.ui
        TabView(selection: $ui.tabB) {
            Tab("Do", systemImage: "checklist", value: UIRouter.TabB.do) {
                NavigationStack { DoB().toolbar(.hidden, for: .navigationBar) }
            }
            Tab("Understand", systemImage: "chart.xyaxis.line", value: UIRouter.TabB.understand) {
                NavigationStack { UnderstandB().toolbar(.hidden, for: .navigationBar) }
            }
        }
        .workoutAccessory()
        .captureHost(toastInset: store.training.active == nil ? 62 : 118)
    }
}

// MARK: Workout accessory

extension View {
    /// The running workout's capsule in the tab bar accessory. Tap opens the full-screen workout.
    func workoutAccessory() -> some View { modifier(WorkoutAccessory()) }
}

struct WorkoutAccessory: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    func body(content: Content) -> some View {
        let active = store.training.active != nil
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: active) { capsule }
        } else if active {
            content.tabViewBottomAccessory { capsule }
        } else {
            content
        }
    }

    var capsule: some View {
        LiveWorkoutCapsule()
            .environment(store)
            .environment(\.look, look)
            .contentShape(Rectangle())
            .onTapGesture { store.ui.showWorkout = true }
    }
}

/// `WorkoutCapsule` fed from the running workout: name, elapsed · sets, and the rest ring when resting.
struct LiveWorkoutCapsule: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if let w = store.training.active {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let now = store.clock.map(ctx.date)
                let elapsed = max(0, Int(now.timeIntervalSince(w.start)))
                let restLeft = store.training.restEndsAt.map { max(0, $0.timeIntervalSince(ctx.date)) }
                WorkoutCapsule(title: w.name,
                               elapsed: "\(Self.clock(elapsed)) · \(w.doneSets) of \(w.totalSets) sets",
                               rest: restLeft.flatMap { $0 > 0 ? Self.clock(Int($0.rounded(.up))) : nil },
                               restProgress: restLeft.map { $0 / max(1, store.training.restDuration) } ?? 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the workout")
        }
    }
    static func clock(_ s: Int) -> String { s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }
}
