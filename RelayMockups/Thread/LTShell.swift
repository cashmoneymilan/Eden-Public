import SwiftUI

// Life Next (variant c; was Life Thread). Home is Today (the user, 2026-10-12: Today and the chat apart): serif "Today"
// with Past days, Edit Today and Settings; the glance strip (each cell opens its page, the chevron opens the Today
// sheet, a due lift shows Start; it turns into the workout capsule while a workout runs); the day's cards in his
// order (`TodayHome`, `TodayLayout`); "Eden · <last thing>" and the composer: Pages, "Ask or tell Life…", the orb
// (tap = send what's typed, or focus the field; hold = talk). Sending opens Coach as a sheet (`LNCoachSheet`).
//
// Debug launch args (screenshots):
//   --lt-sample                 on Life A's bundle (sample store): render this shell instead of Life A's tabs
//   --lt-open today|pages|history|asked|plan|coach|edit|add|past
//   --lt-query "<text>"         History's search text
//   --lt-ask "<text>"           sends a message into today's thread after launch
//   --ln-heard "<text>"         a hold of the orb that heard <text> (same handoff path as real speech)
//   --ln-pin-last               pins the latest pinnable answer
//   --ln-scroll top|evening     scrolls the stream after launch

enum LTPage: Hashable {
    case food, training, care, body, groceries, peptides, goals
    case meal(UUID)
    case saved(UUID)
}

struct LTShell: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Debug: render Life Thread over Life A's sample store for visual review (`scripts/proto.sh a sim … --lt-sample`).
    static var sampleReview: Bool {
        #if DEBUG
        LaunchArgs.has("--lt-sample")
        #else
        false
        #endif
    }

    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @AppStorage("fs.done.v1") private var freshStartDone = false
    @State private var path: [LTPage] = []
    @State private var showToday = false
    @State private var showPages = false
    @State private var showHistory = false
    @State private var drill: PageLinkSpec?
    @State private var reviewWorkout: UUID?
    @State private var voiceMode = false
    /// The composer's text lives in its own object so typing only redraws the field, not the whole Today stream.
    @State private var draft = LTDraft()
    @State private var pins = LNRecipeStore()
    private var layout: TodayLayout { store.todayLayout }
    @State private var showCoach = false
    @State private var showEdit = false
    @State private var showPastDays = false
    @State private var coachJump: String?
    @State private var savedViews = LNSavedViews()
    @State private var showPlan = false
    @State private var showCheckIn = false
    @State private var routineSheet: Routine?
    /// A stream item to scroll to ("lt-pinned", "evening", "m-<id>").
    @State private var jump: String?
    /// Any keyboard is up (the composer, or the check-in note in the stream).
    @State private var keyboardShown = false
    @FocusState private var focused: Bool

    var day: DayKey { store.todayKey }

    var body: some View {
        NavigationStack(path: $path) {
            home
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: LTPage.self) { page($0) }
        }
        .overlay { if showPages { pagesOverlay } }
        .captureHost(toastInset: 84)
        .environment(\.openDrill, { drill = $0 })
        .environment(\.ltKeepInView, { id in Task { try? await Task.sleep(for: .milliseconds(250)); jump = "m-\(id)" } })
        .environment(\.openWorkout, { store.ui.showWorkout = true })
        .environment(\.ltOpenMeal, { id in dismissKeyboard(); path.append(.meal(id)) })
        .environment(pins)
        .environment(savedViews)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardShown = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardShown = false }
        .sheet(isPresented: $showCoach, onDismiss: { coachJump = nil }) {
            LNCoachSheet(day: day, draft: draft, send: send, say: say, voice: { hideKeyboard(); afterCoach { voiceMode = true } },
                         initialJump: coachJump)
                .environment(pins).environment(savedViews)
                .environment(\.openDrill, { spec in afterCoach { drill = spec } })
                .environment(\.ltOpenMeal, { id in afterCoach { path.append(.meal(id)) } })
                .environment(\.openWorkout, { afterCoach { store.ui.showWorkout = true } })
                .captureHost(toastInset: 84)
                .protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showEdit) {
            TodayEditSheet(layout: layout, describe: { text in
                showEdit = false
                Task { try? await Task.sleep(for: .milliseconds(450)); askCoach("Make a card for my Today: \(text)") }
            })
            .environment(pins)
            .protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showPastDays) {
            TodayPastDays().environment(pins).protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showToday) {
            LTTodaySheet().protoSheet(look, store: store).presentationDetents([.large])
                .environment(\.openDrill, { spec in showToday = false; Task { try? await Task.sleep(for: .milliseconds(450)); drill = spec } })
        }
        .sheet(item: Binding(get: { reviewWorkout.map(ReviewWorkoutID.init) }, set: { reviewWorkout = $0?.id })) { item in
            NavigationStack { WorkoutDetailPage(workoutID: item.id) }
        }
        .fullScreenCover(isPresented: $voiceMode) { VoiceModeView(day: day) }
        .sheet(item: $drill) { spec in
            DrillSheet(spec: spec).protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showPlan) {
            LBSheet {
                Page(spacing: 18) {
                    DetailHeader(title: "Your plan", subtitle: "\(store.lbPlanDone) of \(store.lbPlanTotal) today").appear()
                    LBPlanBlock()
                }
            }
            .protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showCheckIn) {
            LBSheet { LBCheckInBlock() }.protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(item: $routineSheet) { r in
            LBSheet { LBRoutineDetail(routine: r) }.protoSheet(look, store: store).presentationDetents([.large])
        }
        .fullScreenCover(isPresented: $showHistory) {
            LTHistory(initialQuery: Self.launchQuery, openAsked: Self.launchAsked, onAsked: { id in
                showHistory = false
                Task { try? await Task.sleep(for: .milliseconds(450)); jump = "m-\(id)" }
            })
                .environment(store).environment(pins).environment(\.look, look).tint(look.accentInk)
                .preferredColorScheme(store.settings.preferredScheme)
        }
        .onAppear {
            store.chat.openScreen = { request in
                dismissKeyboard()
                return try Self.route(request, store: store) { destination in
                    afterCoach {
                    switch destination {
                    case .today: showToday = true
                    case .page(let spec): drill = spec
                    case .plan: showPlan = true
                    case .checkIn: showCheckIn = true
                    case .history: showHistory = true
                    case .goals: path.append(.goals)
                    case .groceries: path.append(.groceries)
                    case .peptides: path.append(.peptides)
                    }
                    }
                }
            }
            store.chat.ltOpenDay(day); refreshRecipe(); consumePendingJump()
        }
        .onChange(of: store.ui.pendingJump) { _, _ in consumePendingJump() }
        .onChange(of: store.ui.showCoach) { _, on in
            guard on else { return }
            store.ui.showCoach = false
            dismissKeyboard(); showCoach = true
        }
        .onChange(of: store.ui.requestVoice, initial: true) { _, on in
            guard on else { return }
            store.ui.requestVoice = false
            guard store.settings.edenEnabled, store.requirePlus() else { return }
            hideKeyboard(); voiceMode = true
        }
        .onChange(of: store.ui.requestTodayEdit, initial: true) { _, on in
            guard on else { return }
            store.ui.requestTodayEdit = false
            showEdit = true
        }
        .onChange(of: store.ui.pendingWorkoutStart, initial: true) { _, on in
            guard on else { return }
            store.ui.pendingWorkoutStart = false
            if let r = store.training.nextRoutine { start(r) }
        }
        .onChange(of: store.ui.pendingScreen, initial: true) { _, screen in
            guard let screen else { return }
            store.ui.pendingScreen = nil
            Task { try? await Task.sleep(for: .milliseconds(300)); _ = try? store.chat.openScreen?(AppScreenRequest(screen: screen)) }
        }
        .onChange(of: pins.current.blocks) { _, _ in layout.syncPins(pins.pinnedBlocks.map { ($0.name, $0.label) }) }
        .onChange(of: store.chat.ltMessages(on: day)) { _, _ in refreshRecipe() }
        .onChange(of: store.clock.todayKey) { _, new in
            // Midnight: the new day gets its own conversation; yesterday's moves to History. Pins carry over.
            store.chat.ltOpenDay(new)
            refreshRecipe()
        }
        .task { await launch() }
    }

    enum CoachDestination: Equatable {
        case today, page(PageLinkSpec), plan, checkIn, history, groceries, peptides, goals
    }

    /// All catalog screens reach the same state/actions as their buttons. Kept callable for behavior tests.
    static func route(_ request: AppScreenRequest, store: AppStore, present: (CoachDestination) -> Void) throws -> String {
        switch request.screen {
        case .scan_barcode: store.ui.openCapture(.scan)
        case .photo_label, .photo_plate:
            store.ui.openCapture(.photo)
            return "Photo opened. Choose Nutrition label or A meal or plate."
        case .search_food: store.ui.openCapture(.search)
        case .weigh_in:
            store.ui.openCapture(.type)
            return "Typed capture opened. Enter 'weigh in' followed by your weight in \(store.weightUnit.symbol)."
        case .start_workout:
            guard let routine = ToolRunner(store: store).matchRoutine(request.routine ?? "") else {
                throw EngineSpecError.invalid("That routine is not available. Read get_active_workout for routine names.")
            }
            guard store.chat.perform(.workout(.init(action: .start, routine: routine.name, percent: 0))) != nil else {
                throw EngineSpecError.invalid("Could not start that workout. Check the running workout first.")
            }
            return "Started " + routine.name
        case .goals: present(.goals)
        case .groceries: present(.groceries)
        case .today: present(.today)
        case .food_day: present(.page(PageLinkSpec(page: .food_day, day: request.day ?? store.todayKey)))
        case .exercise_library: present(.page(PageLinkSpec(page: .exercise_library)))
        case .training_history: present(.page(PageLinkSpec(page: .training_history)))
        case .sleep_recovery: present(.page(PageLinkSpec(page: .sleep)))
        case .body: present(.page(PageLinkSpec(page: .body)))
        case .peptides: present(.peptides)
        case .supplements: present(.page(PageLinkSpec(page: .supplements)))
        case .plan: present(.plan)
        case .check_in: present(.checkIn)
        case .settings: store.ui.showSettings = true
        case .history: present(.history)
        }
        return "Opened " + request.screen.rawValue.replacingOccurrences(of: "_", with: " ")
    }

    func refreshRecipe() {
        pins.roll(to: day)
        let messages = store.chat.ltMessages(on: day)
        pins.migrateLegacy(messages: messages, time: store.clock.now)
        pins.synchronize(messages: messages, time: store.clock.now)
        layout.syncPins(pins.pinnedBlocks.map { ($0.name, $0.label) })
    }

    /// Opens something from inside the Coach sheet: the sheet goes first, then the page.
    func afterCoach(_ action: @escaping () -> Void) {
        guard showCoach else { action(); return }
        showCoach = false
        Task { try? await Task.sleep(for: .milliseconds(450)); action() }
    }

    /// Ask Coach from a card (the brief's "Ask Eden about it", Describe a card): sent, and the sheet opens on it.
    func askCoach(_ text: String) {
        guard !store.chat.busy else { showCoach = true; return }
        store.chat.ltOpenDay(day)
        guard store.chat.send(text) else { return }
        showCoach = true
    }

    private func consumePendingJump() {
        guard let id = store.ui.pendingJump else { return }
        path = []; showToday = false; showHistory = false; showPages = false; drill = nil
        showPlan = false; showCheckIn = false; showCoach = false; showEdit = false; showPastDays = false
        store.ui.showSettings = false; store.ui.showCoach = false; store.ui.showCaptureSheet = false
        store.ui.pendingJump = nil
        // Notification and check-in jumps land on Today's cards.
        let target = id == "evening" ? "evening-checkin" : id.hasPrefix("ci-") ? "checkins" : id
        Task { try? await Task.sleep(for: .milliseconds(250)); jump = target }
    }

    // MARK: Home

    var home: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                topBar
                LBGlanceStrip(onTap: { if store.training.active != nil { store.ui.showWorkout = true } else { showToday = true } },
                              onCell: openCell, onStart: start)
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
            today
            VStack(spacing: 8) {
                if store.settings.edenEnabled {
                    LNCoachPeek { dismissKeyboard(); showCoach = true }
                    composer
                } else {
                    Button { store.ui.openCapture(.home) } label: {
                        Label("Log food, a set or a weigh-in", systemImage: "plus").font(.system(size: 16 * fontScale, weight: .medium))
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.plain).foregroundStyle(look.ink)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 6)
        }
        .background(PageBackground())
    }

    var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Today").font(.system(size: 30 * fontScale, design: .serif)).foregroundStyle(look.ink)
                Text(store.clock.dayTitle).font(typeScale.subtitle).foregroundStyle(look.mute)
            }
            Spacer()
            circle("calendar", "Past days") { showPastDays = true }
            circle("slider.horizontal.3", "Edit Today") { showEdit = true }
            circle("gearshape", "Settings") { store.ui.showSettings = true }
        }
    }

    func circle(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(look.mute)
                .frame(width: 42, height: 42).edenTapTarget(width: 42, height: 42)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    // MARK: Today

    var today: some View {
        ScrollViewReader { proxy in
            ScrollView {
                TodayHome(layout: layout, askCoach: askCoach, openPage: { path.append($0) }, openEdit: { showEdit = true })
                    .id("today-top")
                    .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            // Pull down: Apple Health, then the server (WHOOP, saves, everything else).
            .refreshable { await store.refreshLive() }
            // A swipe down or a tap on Today puts the keyboard away.
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(
                DragGesture(minimumDistance: 14).onChanged { v in
                    guard keyboardUp, v.translation.height > 28, v.translation.height > abs(v.translation.width) else { return }
                    dismissKeyboard()
                }
            )
            .simultaneousGesture(TapGesture().onEnded { if keyboardUp { dismissKeyboard() } })
            .onChange(of: jump) { _, id in
                guard let id else { return }
                if id.hasPrefix("m-") { coachJump = id; showCoach = true; jump = nil; return }
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.05)) }
                jump = nil
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
    }

    // MARK: Composer

    /// The next set of the running workout: (weight × reps text, "set 2 · tap or say it", exercise, set).
    var nextSet: (String, String, UUID, UUID)? {
        guard let w = store.training.active, let ei = w.currentExerciseIndex, let ci = w.exercises[ei].currentSetIndex else { return nil }
        let ex = w.exercises[ei], s = ex.sets[ci]
        let n = ex.sets[..<ci].filter { !$0.warmup }.count + 1
        return ("\(store.weightUnit.load(s.weight)) for \(s.reps)", "set \(n) · tap or say it", ex.id, s.id)
    }

    var placeholder: String {
        if let n = nextSet { return "\(n.0), or ask…" }
        return "Ask or tell Eden…"
    }

    var canSend: Bool { !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.chat.busy }

    var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let n = nextSet {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { _ = store.chat.perform(.toggleSet(exercise: n.2, set: n.3)) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 15)).foregroundStyle(look.accentInk)
                        Text(n.0).font(.system(size: 16 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                        Text(n.1).font(typeScale.label).foregroundStyle(look.mute)
                    }
                    .padding(.horizontal, 14).frame(height: 38)
                    .background(Capsule().fill(look.accentSoft))
                    .overlay(Capsule().strokeBorder(look.accent.opacity(0.35), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Log \(n.0)")
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button { withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86)) { showPages.toggle() } } label: {
                    Image(systemName: "square.grid.2x2").font(.system(size: 19)).foregroundStyle(showPages ? look.accentInk : look.ink)
                        .frame(width: 52, height: 52).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(showPages ? "Close pages" : "Pages")
                LTComposerField(draft: draft, focused: $focused, placeholder: placeholder, send: send, say: say,
                                voice: { hideKeyboard(); voiceMode = true })
                .padding(.leading, 20).padding(.trailing, 6)
                .frame(minHeight: 52)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: nextSet?.3)
    }

    func send() {
        guard canSend else { return }
        store.chat.ltOpenDay(day)
        guard store.chat.send(draft.text) else { return }
        draft.text = ""
        dismissKeyboard()
        showCoach = true
    }

    /// Words heard by holding the orb: sent like a typed message (the engine still logs a confident simple item on
    /// the phone; everything else goes to Coach). While Coach is busy they wait in the field instead.
    func say(_ heard: String) {
        guard !store.chat.busy else { draft.text = heard; focused = true; return }
        store.chat.ltOpenDay(day)
        guard store.chat.send(heard) else { return }
        showCoach = true
    }

    // MARK: Keyboard

    var keyboardUp: Bool { focused || keyboardShown }

    func dismissKeyboard() {
        focused = false
        hideKeyboard()
    }

    // MARK: Strip

    func openCell(_ c: LBGlanceCell) {
        dismissKeyboard()
        switch c {
        case .food: drill = PageLinkSpec(page: .food_day, day: day)
        case .recovery: drill = PageLinkSpec(page: .metric, metric: .recovery)
        case .plan: showPlan = true
        case .today: showToday = true
        case .next:
            guard let n = store.lbNext else { showToday = true; return }
            if Meal.allCases.contains(where: { $0.title == n.value }) { drill = PageLinkSpec(page: .food_day, day: day) }
            else if n.value == "Check-in" { jump = "evening-checkin" }
            else if n.value == "Lights out" { drill = PageLinkSpec(page: .sleep) }
            else if let r = store.training.routines.first(where: { $0.name == n.value }) { routineSheet = r }
            else { showToday = true }
        }
    }

    /// Start from the strip: the workout runs here in the conversation (its card at the bottom, the strip becomes
    /// the capsule; tap it for the full-screen workout).
    func start(_ r: Routine) {
        dismissKeyboard()
        guard store.chat.perform(.workout(.init(action: .start, routine: r.name, percent: 0))) != nil else { return }
        jump = "today-top"
    }

    // MARK: Pages

    var pagesOverlay: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.opacity(look.isGlass ? 0.12 : 0.45).ignoresSafeArea()
                .onTapGesture { withAnimation(reduceMotion ? nil : .snappy) { showPages = false } }
            LTPagesMenu { p in
                withAnimation(reduceMotion ? nil : .snappy) { showPages = false }
                path.append(p)
            }
            .padding(.leading, 14).padding(.bottom, 70)
            .transition(.scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity))
        }
    }

    @ViewBuilder func page(_ p: LTPage) -> some View {
        switch p {
        case .food: FoodHub()
        case .training: TrainingTab()
        // Body, Care and Goals are one page now: You (docs/design/merged-pages/you-hybrid.html).
        case .care, .body, .goals: YouPage()
        case .peptides: CarePeptidesPage()
        case .groceries: FoodHub(start: .groceries)
        case .meal(let id): LNMealPage(entryID: id)
        case .saved(let id): LNSavedPage(id: id)
        }
    }

    // MARK: Launch (Debug)

    static var launchQuery: String {
        #if DEBUG
        LaunchArgs.value("--lt-query") ?? ""
        #else
        ""
        #endif
    }

    func launch() async {
        #if DEBUG
        try? await Task.sleep(for: .milliseconds(1200))
        if let q = LaunchArgs.value("--lt-ask") {
            store.chat.ltOpenDay(day)
            store.chat.send(q)
            try? await Task.sleep(for: .milliseconds(900))
        }
        if let heard = LaunchArgs.value("--ln-heard") {
            store.capture.debugHear(heard, handoff: say)
            try? await Task.sleep(for: .milliseconds(1500))
        }
        if LaunchArgs.has("--ln-pin-last") {
            let replies = store.chat.ltMessages(on: day).reversed()
            if let g = replies.lazy.compactMap({ store.lnPinGroup(for: $0, day: day, pins: pins) }).first(where: { !$0.pinned }) {
                pins.pin(g, true, time: store.clock.now)
            }
        }
        switch LaunchArgs.value("--ln-scroll") {
        case "top": jump = "today-top"
        case "evening": jump = "evening-checkin"
        default: break
        }
        switch LaunchArgs.value("--lt-open") {
        case "today": showToday = true
        case "pages": withAnimation(reduceMotion ? nil : .default) { showPages = true }
        case "history", "asked": showHistory = true
        case "plan": showPlan = true
        case "coach": showCoach = true
        case "edit", "add": showEdit = true
        case "past": showPastDays = true
        default: break
        }
        if LaunchArgs.has("--voice") { voiceMode = true }
        // Review only: open a page directly (`--ln-drill sleep|food|history|burned|whoop-workout|groceries|care`).
        switch LaunchArgs.value("--ln-drill") {
        case "sleep": drill = PageLinkSpec(page: .sleep)
        case "food": drill = PageLinkSpec(page: .food_day, day: LaunchArgs.value("--food-day") ?? store.todayKey)
        case "history": drill = PageLinkSpec(page: .training_history)
        case "exercises": drill = PageLinkSpec(page: .exercise_library)
        case "burned": drill = PageLinkSpec(page: .metric, metric: .burned)
        case "whoop-workout":
            reviewWorkout = store.training.finished.first { store.whoopMatch(for: $0) != nil }?.id
        case "goals": path.append(.goals)
        case "groceries": path.append(.groceries)
        case "care", "you": path.append(.care)
        case "foodpage": path.append(.food)
        default: break
        }
        #endif
    }

    static var launchAsked: Bool {
        #if DEBUG
        LaunchArgs.value("--lt-open") == "asked"
        #else
        false
        #endif
    }
}

// MARK: Orb

/// The composer's orb. Tap: send what's typed, or put the cursor in the field when it's empty. Hold: talk while held,
/// release to send the words to the conversation (`say`), slide away to cancel. Shows Coach's state.
struct LTOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var canSend: Bool
    var send: () -> Void
    var focus: () -> Void
    var say: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var pressed = false
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var cancelArmed = false

    var state: OrbState {
        if holding || store.capture.phase == .listening { return .listening }
        if store.chat.busy { return .working }
        if store.chat.ltMessages(on: store.todayKey).last.map({ $0.blocks.contains { $0.proposal?.status == .pending && $0.proposal?.autoSave != true } }) == true { return .needs }
        return .idle
    }

    var body: some View {
        ZStack {
            OrbView(state: state, size: 30, breathesWhenIdle: true)
            if canSend {
                Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 2)
            }
        }
        .frame(width: 40, height: 40)
        .scaleEffect(pressed ? 0.92 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: pressed)
        .edenTapTarget(width: 40, height: 40)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { v in
                    if !pressed {
                        pressed = true
                        holdTask = Task {
                            try? await Task.sleep(for: .milliseconds(260))
                            guard !Task.isCancelled else { return }
                            holding = true
                            hideKeyboard()
                            store.capture.holdBegan(source: .orb, handoff: say)
                        }
                    }
                    if holding {
                        cancelArmed = hypot(v.translation.width, v.translation.height) > 110
                        if store.capture.cancelArmed != cancelArmed { store.capture.cancelArmed = cancelArmed }
                    }
                }
                .onEnded { _ in
                    holdTask?.cancel()
                    if holding { store.capture.holdEnded(cancelled: cancelArmed) } else { tap() }
                    pressed = false
                    holding = false
                    cancelArmed = false
                }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: holding) { _, new in new }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(store.chat.busy ? "Stop response" : (canSend ? "Send message" : "Type or talk to Eden"))
        .accessibilityHint(canSend || store.chat.busy ? "" : "Opens the composer. Voice input is available in Actions.")
        .accessibilityActions {
            if !store.chat.busy {
                Button("Dictate a message") {
                    hideKeyboard()
                    store.capture.beginListening(source: .orb, handoff: say)
                }
            }
        }
        .accessibilityAction { tap() }
    }

    func tap() {
        if store.chat.busy { store.chat.stop(); return }
        if canSend { send() } else { focus() }
    }
}

// MARK: Pages menu

/// Food, Training, Care and Body as full pages, each with today's figure.
struct LTPagesMenu: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(LNSavedViews.self) private var savedViews: LNSavedViews?
    var open: (LTPage) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let key = store.todayKey
        let t = store.totalsSoFar(key)
        let kcalTarget = store.todayTargets.kcal
        let plan = store.lbPlanTotal
        let sups = store.care.supplements.count
        let taken = store.dosesSoFar(key).count
        var care: [String] = []
        care.append(plan > 0 ? "Plan \(store.lbPlanDone) of \(plan)" : "No plan items yet")
        if sups > 0 { care.append("\(taken) of \(sups) supplements") }
        if store.care.peptides.contains(where: { PeptideSchedule.isDue($0, doses: store.care.peptideDoses, today: key) }) { care.append("Peptide due") }
        return VStack(alignment: .leading, spacing: 0) {
            if let savedViews, !savedViews.views.isEmpty {
                Text("Your pages").font(typeScale.label).foregroundStyle(look.mute).padding(.horizontal, 16).padding(.top, 14)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(savedViews.views) { page in
                            row(.saved(page.id), "pin.fill", page.title, page.specs.map(LNRecipeStore.label).joined(separator: " · "))
                        }
                    }
                }.frame(maxHeight: 180)
                Rule(inset: 16)
            }
            Text("Open a page").font(typeScale.label).foregroundStyle(look.mute).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
            row(.food, "fork.knife", "Food", foodDetail(t: t, kcalTarget: kcalTarget))
            Rule(inset: 52)
            row(.training, "dumbbell", "Training", "\(store.sessionsThisWeek) of \(PlanTargets.sessionsPerWeek) this week" + (store.training.nextRoutine.map { " · \($0.name) next" } ?? ""))
            Rule(inset: 52)
            row(.care, "scope", "You", youDetail(care: care))
        }
        .padding(.bottom, 6)
        .frame(width: 340)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func foodDetail(t: Macros, kcalTarget: Double) -> String {
        let kcal = kcalTarget > 0 ? "\(Fmt.n(t.kcal)) of \(Fmt.n(kcalTarget)) kcal" : "\(Fmt.n(t.kcal)) kcal so far"
        let toBuy = store.groceries.needed.count
        return kcal + (toBuy > 0 ? " · \(toBuy) to buy" : " · diary and groceries")
    }

    private func youDetail(care: [String]) -> String {
        var parts: [String] = []
        if let w = store.weightAverage() { parts.append(store.weightUnit.show(w)) }
        parts.append(contentsOf: care)
        return parts.joined(separator: " · ")
    }

    func row(_ p: LTPage, _ s: String, _ title: String, _ detail: String) -> some View {
        Button { open(p) } label: {
            HStack(spacing: 12) {
                Image(systemName: s).font(.system(size: 16)).foregroundStyle(look.ink).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 20 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    Text(detail).font(typeScale.caption.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// DEBUG review wrapper so a workout page can open as a sheet from a launch argument.
struct ReviewWorkoutID: Identifiable { var id: UUID }


/// The composer's text, observed only by `LTComposerField`.
@Observable final class LTDraft {
    var text = ""
}

/// The text field, voice button and orb. Owns the per-keystroke redraws so Today above doesn't rebuild (and
/// recompute its check-in items) on every letter. Used on Today and in the Coach sheet.
struct LTComposerField: View {
    @EdenTypography private var fontScale
    let draft: LTDraft
    var focused: FocusState<Bool>.Binding
    var placeholder: String
    var send: () -> Void
    var say: (String) -> Void
    var voice: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        @Bindable var draft = draft
        let canSend = !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.chat.busy
        HStack(alignment: .bottom, spacing: 8) {
            TextField("", text: $draft.text, prompt: Text(placeholder).foregroundStyle(look.faint), axis: .vertical)
                .lineLimit(1...5)
                .font(.system(size: 17 * fontScale)).foregroundStyle(look.ink)
                .focused(focused)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.vertical, 15)
            if draft.text.isEmpty && !focused.wrappedValue {
                Button(action: voice) {
                    Image(systemName: "waveform").font(.system(size: 17, weight: .medium)).foregroundStyle(look.ink)
                        .frame(width: 40, height: 40).edenTapTarget(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)
                .accessibilityLabel("Voice conversation")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            LTOrb(canSend: canSend, send: send, focus: { focused.wrappedValue = true }, say: say)
                .padding(.bottom, 6)
        }
        .plusGated("Eden’s answers", store: store)
    }
}
