import SwiftUI

/// Launch arguments: --screen today --look black|glass --accent green|indigo [--scroll anchor] [--state offline|saving]
struct Mock {
    var screen = "today"
    var look = Look(material: .black, accentKind: .green)
    var scroll: String?
    var state: String?
    var concept: String?
    var step = 1

    static let current: Mock = {
        var m = Mock()
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String) -> String? {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let s = value("--screen") { m.screen = s }
        if let l = value("--look"), let mat = Material(rawValue: l) { m.look.material = mat }
        if let a = value("--accent"), let acc = Accent(rawValue: a) { m.look.accentKind = acc }
        m.scroll = value("--scroll")
        m.state = value("--state")
        m.concept = value("--concept")
        if let st = value("--step"), let n = Int(st) { m.step = n }
        return m
    }()
}

enum Route: Hashable {
    case kitchen, weekly, record, calendar, exercise, measurements, projections, recovery
    case plan, supplements, labs, journal, account, sync
}

enum SheetKind: String, Identifiable {
    case addFood, barcode, estimate, coach, memory, checkin, workout, summary, model
    var id: String { rawValue }
}

/// The old screenshot-driven root for the static mockups. Kept compiling for reference; the prototype uses `ProtoRoot`.
struct MockRoot: View {
    let mock = Mock.current
    @State private var tab = 0
    @State private var paths: [[Route]] = [[], [], [], [], []]
    @State private var sheet: SheetKind?

    var look: Look { mock.look }

    var body: some View {
        Group {
            if let c = mock.concept {
                ConceptRoot(id: c, step: mock.step)
            } else if mock.screen == "welcome" {
                WelcomeView()
            } else {
                tabs
            }
        }
        .environment(\.look, look)
        .environment(\.openCoach, { sheet = .coach })
        .tint(look.accentInk)
        .preferredColorScheme(look.scheme)
        .overlay(alignment: .topLeading) {
            SampleMark().environment(\.look, look).padding(.leading, 38).padding(.top, 46).ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .onAppear(perform: configure)
    }

    var workoutActive: Bool { ["today", "offline"].contains(mock.screen) }

    @ViewBuilder var tabs: some View {
        let base = TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max", value: 0) {
                NavigationStack(path: $paths[0]) { TodayView().destinations() }
            }
            Tab("Food", systemImage: "fork.knife", value: 1) {
                NavigationStack(path: $paths[1]) { FoodView().destinations() }
            }
            Tab("Training", systemImage: "dumbbell", value: 2) {
                NavigationStack(path: $paths[2]) { TrainingView().destinations() }
            }
            Tab("Trends", systemImage: "chart.xyaxis.line", value: 3) {
                NavigationStack(path: $paths[3]) { TrendsView().destinations() }
            }
            Tab("Care", systemImage: "heart.text.square", value: 4) {
                NavigationStack(path: $paths[4]) { CareView().destinations() }
            }
        }
        .sheet(item: $sheet) { kind in
            SheetHost(kind: kind)
                .environment(\.look, look)
                .tint(look.accentInk)
                .preferredColorScheme(look.scheme)
        }

        if workoutActive {
            base.tabViewBottomAccessory {
                WorkoutCapsule(title: "Upper A", elapsed: "32:14 · 11 of 18 sets", rest: "1:24")
                    .environment(\.look, look)
            }
        } else {
            base
        }
    }

    func configure() {
        switch mock.screen {
        case "today", "offline": tab = 0
        case "account": tab = 0; paths[0] = [.account]
        case "sync": tab = 0; paths[0] = [.account, .sync]
        case "model": tab = 0; paths[0] = [.account]; present(.model)
        case "recovery": tab = 0; paths[0] = [.recovery]
        case "food", "saving": tab = 1
        case "addfood": tab = 1; present(.addFood)
        case "barcode": tab = 1; present(.barcode)
        case "estimate": tab = 1; present(.estimate)
        case "kitchen": tab = 1; paths[1] = [.kitchen]
        case "weekly": tab = 1; paths[1] = [.weekly]
        case "record": tab = 1; paths[1] = [.record]
        case "training": tab = 2
        case "workout": tab = 2; present(.workout)
        case "summary": tab = 2; present(.summary)
        case "calendar": tab = 2; paths[2] = [.calendar]
        case "exercise": tab = 2; paths[2] = [.exercise]
        case "trends": tab = 3
        case "measurements": tab = 3; paths[3] = [.measurements]
        case "projections": tab = 3; paths[3] = [.projections]
        case "care": tab = 4
        case "plan": tab = 4; paths[4] = [.plan]
        case "supplements": tab = 4; paths[4] = [.supplements]
        case "labs": tab = 4; paths[4] = [.labs]
        case "journal": tab = 4; paths[4] = [.journal]
        case "checkin": tab = 4; present(.checkin)
        case "coach": tab = 0; present(.coach)
        case "memory": tab = 0; present(.memory)
        default: break
        }
    }

    func present(_ k: SheetKind) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { sheet = k }
    }
}

extension View {
    /// Root pages hide the nav bar (custom serif header); pushed pages get the native back button.
    func destinations() -> some View {
        self
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                RouteView(route: route)
                    .navigationBarTitleDisplayMode(.inline)
            }
    }
}

struct RouteView: View {
    var route: Route
    var body: some View {
        switch route {
        case .kitchen: KitchenView()
        case .weekly: WeeklyReviewView()
        case .record: RecordDetailView()
        case .calendar: CalendarHistoryView()
        case .exercise: ExerciseDetailView()
        case .measurements: MeasurementsView()
        case .projections: ProjectionsView()
        case .recovery: RecoveryDetailView()
        case .plan: PlanView()
        case .supplements: SupplementsView()
        case .labs: LabsView()
        case .journal: JournalView()
        case .account: AccountView()
        case .sync: SyncQueueView()
        }
    }
}

struct SheetHost: View {
    var kind: SheetKind
    @Environment(\.look) var look
    var body: some View {
        Group {
            switch kind {
            case .addFood: AddFoodSheet(mode: .search)
            case .barcode: AddFoodSheet(mode: .barcode)
            case .estimate: AddFoodSheet(mode: .estimate)
            case .coach: CoachSheet(showMemory: false)
            case .memory: CoachSheet(showMemory: true)
            case .checkin: CheckInSheet()
            case .workout: ActiveWorkoutSheet()
            case .summary: WorkoutSummarySheet()
            case .model: ModelPickerSheet()
            }
        }
        .presentationBackground { SheetBackground() }
        .presentationCornerRadius(28)
    }
}

struct SheetBackground: View {
    @Environment(\.look) var look
    var body: some View {
        if look.isGlass {
            ZStack { PageBackground(); Rectangle().fill(.ultraThinMaterial).opacity(0.4) }
        } else {
            Color(hex: 0x0C0C0D)
        }
    }
}
