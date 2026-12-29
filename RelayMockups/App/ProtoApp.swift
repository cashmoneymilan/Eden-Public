import SwiftUI

@main
struct ProtoApp: App {
    @State private var store: AppStore
    private let crashReports: CrashReports?
    init() {
        #if DEBUG
        let sampleClock = LaunchArgs.has("--goals-sample") && !Variant.current.usesLiveData
            ? Clock(realNow: { GoalProgress.date("2026-10-12")!.addingTimeInterval(20.5 * 3600) }) : Clock()
        let store = AppStore(clock: sampleClock, personalDirectory: AppIdentity.isPublic ? AppStore.personalRoot : nil)
        #else
        let store = AppStore(personalDirectory: AppIdentity.isPublic ? AppStore.personalRoot : nil)
        #endif
        _store = State(initialValue: store)
        if let live = store.live, !live.visualAudit {
            let url = ChatEngine.defaultURL.deletingLastPathComponent().appending(path: "eden-diagnostics.json")
            let reports = CrashReports(queue: DiagnosticQueue(url: url, live: live))
            crashReports = reports
            reports.register()
        } else {
            crashReports = nil
        }
        store.plus.listen()
        NDScheduler.shared.bootstrap(store)
        WidgetBridge.shared.attach(store)
        NDScheduler.registerBackgroundTask()
    }
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if WidgetGallery.isOn { WidgetGallery().environment(store) } else if let id = L3.id { L3Root(id: id).environment(store) } else if let id = L4.id { L4Root(id: id).environment(store) } else if let id = R2Chat.id { R2ChatRoot(id: id).environment(store) } else if let p = LBGallery.page { LBGalleryRoot(page: p).environment(store) } else { EdenEntry(diagnostics: crashReports?.queue).environment(store) }
            #else
            EdenEntry(diagnostics: crashReports?.queue).environment(store)
            #endif
        }
    }
}

/// The prototype root: picks the shell for the variant, applies the look, hosts the shared sheets and covers.
struct ProtoRoot: View {
    var diagnostics: DiagnosticQueue? = nil
    @Environment(AppStore.self) private var store
    @State private var countedForeground = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        @Bindable var ui = store.ui
        let look = store.settings.look(system: systemScheme)
        Group {
            if let r2 = R2Frame.current { R2Root(frame: r2) } else {
            if let live = store.live, !live.signedIn, !live.needsSignIn, !LiveDebug.offlineReview {
                // Life Thread / Canvas: nothing to show until the user's records are connected.
                NavigationStack { LifeAccountView(welcome: true) }
            } else if let live = store.live, !ConsentCenter.allows(store) {
                NavigationStack { ConsentView(live: live) }
            } else {
            switch Variant.current {
            case .c: LTShell()
            case .d: LCShell()
            // Debug review of the new shells on Life A's sample data: --lt-sample / --lc-sample.
            case .a: if LTShell.sampleReview { LTShell() } else if LCShell.debugSample { LCShell() } else { ShellA() }
            case .b: ShellB()
            }
            }
            }
        }
        .environment(\.look, look)
        .environment(\.openCoach, { store.ui.showCoach = true })
        .tint(look.accentInk)
        .preferredColorScheme(store.settings.preferredScheme)
        .overlay(alignment: .topLeading) {
            if Variant.current.showsPrototypeUI && Variant.current != .c && !LTShell.sampleReview {
                ProtoMark().environment(\.look, look)
                    .padding(.leading, 38).padding(.top, 46).ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .modifier(GRLaunch(look: look))
        .modifier(OBLaunch(look: look))
        .modifier(FreshStartLaunch(look: look))
        .sheet(isPresented: $ui.showCoach) {
            CoachSheetView().protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $ui.showSettings) {
            SettingsView().protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $ui.showCaptureSheet) {
            CaptureSheet().protoSheet(look, store: store).presentationDetents([.fraction(0.78), .large])
        }
        .fullScreenCover(isPresented: $ui.showWorkout) {
            WorkoutScreen()
                .captureHost(toastInset: 24)
                .environment(store)
                .environment(\.look, look)
                .tint(look.accentInk)
                .preferredColorScheme(store.settings.preferredScheme)
                .overlay(alignment: .topLeading) {
                    if Variant.current.showsPrototypeUI && Variant.current != .c && !LTShell.sampleReview {
                        ProtoMark().environment(\.look, look).padding(.leading, 38).padding(.top, 46).ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                }
        }
        .onChange(of: ConsentCenter.shared.agreed) { _, _ in
            // Agreed: now read Health, ask for notifications, and start setup.
            Task { await store.refreshLive(); await NDScheduler.shared.start(store) }
        }
        .onChange(of: store.clock.todayKey) { _, _ in store.body.generateIfNeeded(clock: store.clock) }
        .task(id: scenePhase == .active ? store.live?.plusPersonID : nil) {
            if scenePhase == .active { await store.plus.refresh() }
        }
        .onChange(of: scenePhase == .active ? store.live?.me?.id : nil, initial: true) { _, owner in
            if owner != nil { refreshPersonalSync() }
        }
        .onChange(of: store.live?.isOnline) { _, online in
            if online == true {
                Task { await store.plus.refresh() }
                if scenePhase == .active { refreshPersonalSync() }
            }
        }
        .onOpenURL { WidgetBridge.shared.open($0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background {
                countedForeground = false
                Task { await store.flushPersistence() }
            }
            if phase == .active, !countedForeground {
                countedForeground = true
                NDScheduler.shared.openedApp(store)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active || phase == .background {
                UserDefaults.standard.set(Date(), forKey: "app.lastActive")
            }
            if phase == .background, NDScheduler.enabled { Task { await NDScheduler.shared.reschedule(store) } }
            if phase == .active {
                if store.live != nil { Task { await store.refreshLive(); await NDScheduler.shared.reschedule(store) } }
                store.clock.refresh()
                store.body.generateIfNeeded(clock: store.clock)
                if NDScheduler.enabled { Task { await NDScheduler.shared.reschedule(store) } }
            }
        }
        .task {
            UserDefaults.standard.set(Date(), forKey: "app.lastActive")
            await LaunchActions.run(store)
            #if DEBUG
            if LaunchArgs.has("--ci-sample"), !store.usesLiveData { FreshStartSample.seed(store) }
            #endif
            await LiveDebug.devLogin(store)
            await LiveDebug.offlineMap(store)
            await store.refreshLive()
            await NDScheduler.shared.start(store)
        }
    }

    private func refreshPersonalSync() {
        Task { await store.chat.sync?.refresh() }
        Task { await diagnostics?.retry() }
    }
}

/// The persistent "Sample" mark, plus what's being pretended.
struct ProtoMark: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 4) {
            if store.live == nil { SampleMark() }
            if store.clock.isPretending {
                Text("· \(store.clock.pretend.title)")
                    .font(.system(size: 10, weight: .medium)).tracking(0.6)
                    .foregroundStyle(look.faint.opacity(0.75))
            }
        }
    }
}

extension View {
    /// Look, store, tint and sheet chrome for every prototype sheet.
    func protoSheet(_ look: Look, store: AppStore) -> some View {
        self
            .environment(store)
            .environment(\.look, look)
            .tint(look.accentInk)
            .preferredColorScheme(store.settings.preferredScheme)
            .presentationBackground { SheetBackground().environment(\.look, look) }
            .presentationCornerRadius(28)
    }
}

/// Launch-argument actions for demos and screenshots (see `LaunchArgs`).
enum LaunchActions {
    static func run(_ store: AppStore) async {
        if let l = LaunchArgs.value("--look") { store.settings.appearance = l == "glass" || l == "light" ? .light : (l == "system" ? .system : .dark) }
        if let a = LaunchArgs.value("--accent"), let acc = Accent(rawValue: a) { store.settings.accent = acc }
        if let p = LaunchArgs.value("--pretend") { store.clock.pretend = Pretend(rawValue: p) ?? (p.hasPrefix("mon") ? .monday : .now) }
        if let t = LaunchArgs.value("--tab") {
            switch t {
            case "today": store.ui.tabA = .today
            case "food": store.ui.tabA = .food
            case "training": store.ui.tabA = .training
            case "trends": store.ui.tabA = .trends
            case "care": store.ui.tabA = .care
            case "do": store.ui.tabB = .do
            case "understand": store.ui.tabB = .understand
            default: break
            }
        }
        if LaunchArgs.has("--start-workout"), store.training.active == nil, let r = store.training.nextRoutine {
            store.chat.perform(.workout(.init(action: .start, routine: r.name, percent: 0, startTime: store.clock.now.addingTimeInterval(-19 * 60))))
            // Mark the first two sets done so the capsule and screen show progress.
            if let ex = store.training.active?.exercises.first {
                for s in ex.sets.prefix(2) { store.chat.perform(.toggleSet(exercise: ex.id, set: s.id)) }
            }
        }
        if LaunchArgs.has("--matcher-selfcheck") { MatcherSelfCheck.run() }
        if LaunchArgs.has("--regression-selfcheck") { RegressionSelfCheck.run(store) }
        try? await Task.sleep(for: .milliseconds(700))
        // --url eden://body opens a widget link without the system "Open in Eden?" prompt (simulator screenshots).
        if let link = LaunchArgs.value("--url"), let url = URL(string: link) { WidgetBridge.shared.open(url) }
        switch LaunchArgs.value("--open") {
        case "coach": store.ui.showCoach = true
        case "settings": store.ui.showSettings = true
        case "capture": store.ui.openCapture()
        case "search": store.ui.openCapture(.search)
        case "photo": store.ui.openCapture(.photo)
        case "scan": store.ui.openCapture(.scan)
        case "workout": store.ui.showWorkout = true
        default: break
        }
        await EngineLaunch.run(store)
        if let q = LaunchArgs.value("--coach-ask") {
            store.ui.showCoach = true
            try? await Task.sleep(for: .milliseconds(500))
            store.chat.send(q)
        }
        if let text = LaunchArgs.value("--demo-capture") {
            try? await Task.sleep(for: .milliseconds(300))
            store.capture.submit(text)
            #if DEBUG
            if LaunchArgs.has("--demo-edit") { store.capture.edit() }
            #endif
            if LaunchArgs.has("--approve") {
                try? await Task.sleep(for: .milliseconds(900))
                store.capture.approve()
            }
        }
        if LaunchArgs.has("--demo-typing") { store.capture.beginTyping(source: .orb) }
        #if DEBUG
        await scrollForScreenshot()
        #endif
    }

    #if DEBUG
    /// Pose Life A's visible scroll view for simulator QA, including sheets without Page anchors.
    /// `--qa-scroll 0.5|1` selects the middle or bottom. No effect in normal launches or Release.
    private static func scrollForScreenshot() async {
        guard Variant.current.layoutA,
              let raw = LaunchArgs.value("--qa-scroll"), let fraction = Double(raw) else { return }
        try? await Task.sleep(for: .seconds(4))
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        var controller = window.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        guard let root = controller?.view else { return }
        func candidates(_ view: UIView) -> [UIScrollView] {
            guard !view.isHidden, view.alpha > 0,
                  view.convert(view.bounds, to: window).intersects(window.bounds) else { return [] }
            var found = view.subviews.flatMap { candidates($0) }
            if let scroll = view as? UIScrollView, scroll.bounds.width > 250,
               scroll.bounds.height > 200, scroll.contentSize.height > scroll.bounds.height {
                found.append(scroll)
            }
            return found
        }
        // A navigation stack can retain a larger root scroll view behind its pushed page.
        guard let scroll = candidates(root).last else { return }
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top + (bottom - top) * min(1, max(0, fraction))), animated: false)
    }
    #endif
}
