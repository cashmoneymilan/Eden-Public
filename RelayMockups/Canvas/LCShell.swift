import SwiftUI

// Life Canvas (variant d): Today is a page Coach composes for the moment. No tabs, no transcript. A command bar at the
// bottom; asking inserts (or replaces) labelled blocks on the canvas; "Asked today" says where each one went.
//
// Debug launch args (simulator review):
//   --lc-sample              Life A's sample store with this shell (run `proto.sh a sim … --lc-sample`)
//   --lc-ask "q1|q2"         asks on launch, one after another (with `--engine-demo 0` for canned answers)
//   --lc-time morning|midday|gym|evening   arranges the page for that moment
//   --lc-pin                 pins the first answer after asking
//   --lc-remove              removes the oldest answer after asking ("Removed" in Asked today)
//   --lc-scroll asked|<block name>         scrolls there after asking (once the toast has gone)
//   --lc-page food|training|care|body      pushes that page
//   --lb-drop lunch          removes today's lunch from the sample diary (missed-log review)

/// Pages reachable from the grid circle: Life A's full pages.
enum LCPageLink: String, Hashable, CaseIterable {
    case food, training, care, body
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self { case .food: "fork.knife"; case .training: "dumbbell"; case .care: "heart.text.square"; case .body: "figure.stand" }
    }
}

struct LCShell: View {
    /// Debug: show this shell over Life A's sample store (`--lc-sample`), for review without signing in.
    static let debugSample: Bool = {
        #if DEBUG
        return LaunchArgs.has("--lc-sample")
        #else
        return false
        #endif
    }()

    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var state = LCCanvasState()
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var path: [LCPageLink] = []
    @State private var drill: PageLinkSpec?
    /// Debug review: scrolls to a block id (`--lc-scroll asked`).
    @State private var debugScroll: String?
    @AppStorage("lb.skippedMeals") private var skippedMeals = ""

    private var override: LCMoment? {
        #if DEBUG
        return LaunchArgs.value("--lc-time").flatMap(LCMoment.init(rawValue:))
        #else
        return nil
        #endif
    }

    var answers: LCAnswers {
        LCAnswers.derive(messages: store.chat.lcThread(state.current.threadID)?.messages ?? [],
                         pinned: state.pinned, removed: state.removed)
    }

    var body: some View {
        let page = LCComposer.compose(LCInput(store: store, skippedMeals: skippedMeals, override: override))
        let answers = answers
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header(page.moment)
                        ForEach(page.blocks.filter { !answers.names.contains($0.name) }, id: \.self) { b in
                            block(b, answers: answers)
                        }
                        if !answers.asked.isEmpty {
                            LCAskedToday(items: answers.asked) { item in tapAsked(item, proxy: proxy) }
                                .padding(.top, 6)
                                .id("asked")
                                .transition(.lcBlock)
                        }
                    }
                    .padding(.horizontal, 18).padding(.bottom, 28)
                    .animation(.spring(response: 0.42, dampingFraction: 0.86), value: answers)
                    .animation(.spring(response: 0.42, dampingFraction: 0.86), value: page)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .background(PageBackground())
                .overlay(alignment: .top) { TopFade() }
                .safeAreaInset(edge: .bottom, spacing: 0) { commandBar(page.moment) }
                .onChange(of: answers.asked) { old, new in landed(old, new, answers: answers, proxy: proxy) }
                .onChange(of: debugScroll) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: LCPageLink.self) { destination($0) }
        }
        .environment(\.openDrill, { drill = $0 })
        .environment(\.openWorkout, { store.ui.showWorkout = true })
        .sheet(item: $drill) { spec in
            DrillSheet(spec: spec).protoSheet(look, store: store).presentationDetents([.large])
        }
        .captureHost(toastInset: 86)
        .onChange(of: store.todayKey) { _, day in state.roll(to: day) }
        .onChange(of: store.ui.showCoach) { _, open in if !open { store.chat.lcFocus(state.current.threadID) } }
        .task {
            state.roll(to: store.todayKey)
            store.chat.lcFocus(state.current.threadID)
            #if DEBUG
            await debugLaunch()
            #endif
        }
    }

    // MARK: Header

    func header(_ m: LCMoment) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Today").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                Text("\(store.clock.dayTitle) · \(m.phrase)").font(TypeScale.subtitle).foregroundStyle(look.mute)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer()
            HStack(spacing: 10) {
                Menu {
                    ForEach(LCPageLink.allCases, id: \.self) { p in
                        Button { path.append(p) } label: { Label(p.title, systemImage: p.symbol) }
                    }
                } label: {
                    Image(systemName: "square.grid.2x2").font(.system(size: 16)).foregroundStyle(look.mute)
                        .frame(width: 44, height: 44).contentShape(Circle())
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Pages")
                SettingsButton { store.ui.showSettings = true }
            }
        }
        .padding(.top, 6)
    }

    // MARK: Blocks

    @ViewBuilder func block(_ b: LCBlock, answers: LCAnswers) -> some View {
        switch b {
        case .brief: LCBriefBlock().id(b.name)
        case .plan: LBPlanBlock().id(b.name)
        case .bodyPair: LCBodyPair().id(b.name)
        case .meals: LCMealsBlock(openFood: { path.append(.food) }).id(b.name)
        case .nutrition: LCNutritionBlock().id(b.name)
        case .missedLog: LBMissedLogCard().id(b.name).transition(.lcBlock)
        case .workout: LCWorkoutBlock().id(b.name).transition(.lcBlock)
        case .checkIn: LBCheckInBlock().id(b.name)
        case .summary: LCSummaryBlock().id(b.name)
        case .tomorrow: LBTomorrowPlan().id(b.name)
        case .pattern: LBPatternCard().id(b.name)
        case .answers:
            if !answers.groups.isEmpty {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(answers.groups) { g in
                        LCInsertedGroup(group: g, onPin: { pin(g) }, onRemove: { remove(g) })
                            .padding(.top, 70).id(g.id).padding(.top, -70)
                            .transition(.lcBlock)
                    }
                }
                .transition(.lcBlock)
            }
        }
    }

    @ViewBuilder func destination(_ p: LCPageLink) -> some View {
        switch p {
        case .food: FoodTab()
        case .training: TrainingTab()
        case .care: CareTab()
        case .body: LCBodyPage()
        }
    }

    // MARK: Command bar

    func placeholder(_ m: LCMoment) -> String {
        if let w = store.training.active, let ei = w.currentExerciseIndex, let si = w.exercises[ei].currentSetIndex {
            let s = w.exercises[ei].sets[si]
            return "Say a set, like “\(s.weight.map { FoodDef.fmt($0) } ?? "bodyweight") for \(s.reps)”"
        }
        return "Ask or tell Life…"
    }

    func commandBar(_ m: LCMoment) -> some View {
        HStack(spacing: 10) {
            TextField(placeholder(m), text: $text)
                .font(TypeScale.body).foregroundStyle(look.ink)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
            LCOrbButton(hasText: !text.trimmingCharacters(in: .whitespaces).isEmpty, busy: store.chat.busy, send: send)
        }
        .padding(.leading, 20).padding(.trailing, 6).frame(height: 56)
        .plusGated("Eden’s answers", store: store)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 6)
        .background {
            LinearGradient(stops: [.init(color: look.bg.opacity(0), location: 0), .init(color: look.bg.opacity(look.isGlass ? 0.55 : 0.92), location: 0.45),
                                   .init(color: look.bg.opacity(look.isGlass ? 0.75 : 1), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -36)
                .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }

    // MARK: Asking

    func send() {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            store.capture.beginListening(source: .orb)
            return
        }
        guard ask(q) else { return }
        text = ""
        focused = false
    }

    @discardableResult
    func ask(_ q: String) -> Bool {
        guard let id = store.chat.lcAsk(q, thread: state.current.threadID, context: store.todayAskContext) else { return false }
        if id != state.current.threadID { state.setThread(id) }
        return true
    }

    func pin(_ g: LCAnswerGroup) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { state.pin(g, !g.pinned) }
    }

    func remove(_ g: LCAnswerGroup) {
        let keys = g.blocks.map(\.key)
        let pinned = g.pinned ? g.blocks.map(\.name) : []
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { state.remove(g) }
        store.capture.showToast(Toast(title: "Removed from Today", detail: "“\(g.question)”", undo: { [state] in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { state.restore(keys, pinned: pinned) }
        }))
    }

    func tapAsked(_ item: LCAskedItem, proxy: ScrollViewProxy) {
        switch item.status {
        case .shown(let g): withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { proxy.scrollTo(g, anchor: .top) }
        case .working: withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { proxy.scrollTo(item.id, anchor: .top) }
        case .removed: store.capture.showToast(Toast(title: "Removed", detail: "“\(item.question)” was taken off Today"))
        }
    }

    /// An answer just landed (right under the page's lead block): say what was added, with Undo.
    func landed(_ old: [LCAskedItem], _ new: [LCAskedItem], answers: LCAnswers, proxy: ScrollViewProxy) {
        for item in new where old.first(where: { $0.id == item.id })?.status == .working {
            guard case .shown(let gid) = item.status, let g = answers.groups.first(where: { $0.id == gid }) else { continue }
            if let what = Self.added(g) {
                store.capture.showToast(Toast(title: what, undo: { remove(g) }))
            }
        }
    }

    /// "Added a strain chart to Today". nil for cards that ask for a decision (they say it themselves).
    static func added(_ g: LCAnswerGroup) -> String? {
        guard let spec = g.blocks.compactMap(\.spec).first else { return nil }
        switch spec {
        case .chart(let c): return "Added a \(c.metric.title.lowercased()) chart to Today"
        case .table(let t): return "Added a \(t.metrics.first?.title.lowercased() ?? "") table to Today"
        case .metricRow: return "Added today's numbers to Today"
        case .workout: return "Added the workout to Today"
        case .goals: return "Added your goals to Today"
        case .page: return "Added a link to Today"
        case .proposal: return nil
        }
    }

    // MARK: Debug

    #if DEBUG
    func debugLaunch() async {
        // `--lb-drop lunch` (sample store only) takes today's lunch out so the missed-log card can be reviewed.
        if store.live == nil, let m = LaunchArgs.value("--lb-drop").flatMap(Meal.init(rawValue:)) {
            for e in store.food.entries(on: store.todayKey, meal: m) { store.food.remove(e.id) }
            skippedMeals = ""
        }
        if let p = LaunchArgs.value("--lc-page").flatMap(LCPageLink.init(rawValue:)) {
            try? await Task.sleep(for: .milliseconds(600))
            path = [p]
        }
        guard let raw = LaunchArgs.value("--lc-ask") else { return }
        if LaunchArgs.has("--engine-demo") {
            // EngineLaunch installs the canned transport and opens Coach; the canvas asks instead.
            for _ in 0..<60 where store.chat.demoTransport == nil { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .milliseconds(700))
            store.ui.showCoach = false
            try? await Task.sleep(for: .milliseconds(500))
        } else {
            try? await Task.sleep(for: .milliseconds(900))
        }
        for q in raw.split(separator: "|").map(String.init) {
            ask(q)
            try? await Task.sleep(for: .milliseconds(150))
            while store.chat.busy { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .milliseconds(400))
        }
        if LaunchArgs.has("--lc-pin"), let g = answers.groups.first(where: { !$0.pinned }) { state.pin(g, true) }
        if LaunchArgs.has("--lc-remove"), let g = answers.groups.last { state.remove(g) }
        if let target = LaunchArgs.value("--lc-scroll") {
            try? await Task.sleep(for: .seconds(4))
            debugScroll = target
        }
    }
    #endif
}

/// The command bar's orb: tap sends what's typed (or starts talking when empty); hold talks through the capture
/// pipeline, like every other orb.
struct LCOrbButton: View {
    var hasText: Bool
    var busy: Bool
    var send: () -> Void
    @Environment(AppStore.self) private var store
    @State private var pressed = false
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var cancelArmed = false

    private var state: OrbState {
        if holding || (store.capture.phase == .listening && store.capture.holdMode) { return .listening }
        return busy ? .working : .idle
    }

    var body: some View {
        OrbView(state: state, size: 32)
            .frame(width: 44, height: 44)
            .overlay {
                if hasText {
                    Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.92))
                        .shadow(color: .black.opacity(0.25), radius: 2)
                }
            }
            .scaleEffect(pressed ? 0.92 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: pressed)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { v in
                        if !pressed {
                            pressed = true
                            holdTask = Task {
                                try? await Task.sleep(for: .milliseconds(260))
                                guard !Task.isCancelled else { return }
                                holding = true
                                store.capture.holdBegan(source: .orb)
                            }
                        }
                        if holding {
                            cancelArmed = hypot(v.translation.width, v.translation.height) > 110
                            if store.capture.cancelArmed != cancelArmed { store.capture.cancelArmed = cancelArmed }
                        }
                    }
                    .onEnded { _ in
                        holdTask?.cancel()
                        if holding { store.capture.holdEnded(cancelled: cancelArmed) } else { send() }
                        pressed = false
                        holding = false
                        cancelArmed = false
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: holding) { _, new in new }
            .accessibilityLabel(hasText ? "Send" : "Talk to Life")
            .accessibilityHint("Tap to send or talk. Touch and hold to talk.")
            .accessibilityAction { send() }
    }
}

/// Body as a full page, from Life A's panels: sleep, heart, weight.
struct LCBodyPage: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Page(spacing: 22) {
            PageHeader(title: "Body", subtitle: store.weightAverage().map { "7-day average \(Fmt.one($0)) lb" } ?? "Sleep, heart and weight")
                .appear()
            SleepPanel()
            HeartPanel()
            WeightTrendPanel()
            SleepTrendPanel()
            HRVTrendPanel()
        }
    }
}
