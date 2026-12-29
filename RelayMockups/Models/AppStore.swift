import SwiftUI
import Observation

/// The one store, injected with `.environment(store)`. Read it with `@Environment(AppStore.self) var store`.
///
///     store.clock      "now" (respects Pretend it's…)
///     store.food       diary, targets, trust ladder           (Models/FoodModel.swift)
///     store.training   routines, active workout, history     (Models/TrainingModel.swift)
///     store.care       commandments, supplements, check-ins  (Models/CareModel.swift)
///     store.body       weight, sleep, HRV, RHR, recovery     (Models/BodyModel.swift)
///     store.settings   appearance, accent, countdown
///     store.capture    the voice/typed capture pipeline      (Capture/CaptureController.swift)
///     store.coach      Coach conversation                     (Coach/CoachEngine.swift)
///     store.ui         which sheet/tab/cover is showing
///
/// Every change to food/training/care/body is saved to JSON automatically (observation-driven, debounced).
@Observable
final class AppStore {
    let clock: Clock
    let food = FoodModel()
    var localBarcodes: [String: FoodItem] = [:]
    var whoopScores: [String: Double] = [:]
    var healthNights: [DayKey: Double] = [:]
    var healthHRV: [DayKey: Double] = [:]
    var groceries = GroceryModel()
    let training: TrainingModel
    let care = CareModel()
    let activity = ActivityModel()
    @ObservationIgnored var foodLogUndos: [UUID: () -> Void] = [:]
    let body: BodyModel
    let todayLayout: TodayLayout
    let settings: SettingsModel
    let ui = UIRouter()
    /// What Eden remembers, available offline and synced to the signed-in account.
    let memory: EdenMemory
    let personalDirectory: URL?
    var personal: Bool { personalDirectory != nil }
    var hasRealRecords: Bool { personal || usesLiveData }
    private(set) var unreadableDiary = false
    static var personalRoot: URL { fileURL.deletingLastPathComponent().appendingPathComponent("EdenPersonal", isDirectory: true) }
    let goalSuggestionPrefs: GoalSuggestionPrefs
    /// See `OpenItems.forDisplay`. Not observed and not persisted.
    @ObservationIgnored var openItemsDisplayCache: (key: String, items: [OpenItem])?
    let openItemPrefs: OpenItemPrefs
    #if DEBUG
    var openItemSampleRecords: [String: [JSONValue]] = [:]
    #endif
    @ObservationIgnored private var _capture: CaptureController?
    @ObservationIgnored private var _coach: ScriptedCoachEngine?
    @ObservationIgnored private var _chat: ChatEngine?
    var capture: CaptureController { _capture! }
    var coach: ScriptedCoachEngine { _coach! }
    /// The real chat engine (Engine/ChatEngine.swift): ChatGPT sign-in, tools, blocks, proposals, threads.
    var chat: ChatEngine { _chat! }

    /// Life Thread / Life Canvas only: the user's real Life records (server of record, durable write queue).
    /// `nil` in the sample-data apps (Life A, Life B).
    let plus: PlusStore
    let live: LiveStore?
    private(set) var liveWriter: LiveWriter?
    @ObservationIgnored private(set) var docSync: DocSync?
    var liveWrites: [LiveWrite] = []
    var pendingLabelResolutions: [String: String] = [:]
    let usesLiveData: Bool
    var liveExtras = LiveExtras()
    let healthSteps = LiveHealthSteps()
    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private let refreshPass = RefreshCoalescer()
    @ObservationIgnored let todayTrainingKind = DerivedValue<Bool>()
    @ObservationIgnored let planStatuses = DerivedValue<[LBPlanStatus]>()
    @ObservationIgnored private var dumpedLive = false
    /// When the live records were last pulled into the models.
    var liveSyncedAt: Date?

    @ObservationIgnored private let snapshotWriter = SnapshotWriter()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var loaded = false

    init(usesLiveData: Bool = Variant.current.usesLiveData, persists: Bool = true, liveStore: LiveStore? = nil, clock: Clock = Clock(), settings: SettingsModel? = nil, personalDirectory: URL? = nil) {
        precondition(personalDirectory == nil || !usesLiveData)
        self.personalDirectory = personalDirectory
        memory = EdenMemory(url: persists ? (personalDirectory?.appendingPathComponent("memory.json") ?? EdenMemory.defaultURL) : nil)
        training = TrainingModel(restBell: persists ? .live() : nil)
        self.settings = settings ?? SettingsModel(defaults: persists ? .standard : UserDefaults(suiteName: "peptide-tests-" + UUID().uuidString)!)
        todayLayout = TodayLayout(defaults: persists && !LaunchArgs.has("--engine-demo") ? .standard : nil)
        self.clock = clock
        goalSuggestionPrefs = GoalSuggestionPrefs(defaults: persists ? .standard : nil)
        openItemPrefs = OpenItemPrefs(defaults: persists ? .standard : nil)
        self.usesLiveData = usesLiveData
        self.persists = persists
        body = BodyModel(liveMode: usesLiveData || personalDirectory != nil)
        live = usesLiveData ? (liveStore ?? (persists ? LiveStore() : nil)) : nil
        plus = PlusStore(live: live, defaults: persists ? .standard : nil, publicBuild: AppIdentity.isPublic && Variant.current.usesLiveData && usesLiveData)
        if live != nil { liveWriter = LiveWriter(store: self) }
        _capture = CaptureController(store: self)
        _coach = ScriptedCoachEngine(store: self)
        _chat = ChatEngine(store: self, fileURL: persists ? (personalDirectory?.appendingPathComponent("chat.json") ?? ChatEngine.defaultURL) : nil, pruneOnLoad: false)
        care.clock = clock
        care.todayLayout = todayLayout
        if personal { clock.pretend = .now }
        if !personal, let p = UserDefaults.standard.string(forKey: "pretend"), let pr = Pretend(rawValue: p) { clock.pretend = pr }
        if LaunchArgs.has("--reset") || !load() {
            if personal && FileManager.default.fileExists(atPath: storeURL.path) {
                unreadableDiary = true
            }
            if hasRealRecords { clearLiveModels() } else { seed() }
            save()
        }
        self.settings.migrateDoseCalculator(care: care)
        if usesLiveData { LiveCatalog.register(liveExtras.foods ?? []) }
        body.generate(clock: clock)
        #if DEBUG
        if !usesLiveData, LaunchArgs.has("--goals-sample") { GoalSample.seed(self) }
        if !usesLiveData, LaunchArgs.has("--peptide-sample") { care.seedPeptides(now: clock.now) }
        #endif
        loaded = true
        if live != nil { docSync = DocSync(store: self, persists: persists) }
        if let live, persists, !live.visualAudit, !LaunchArgs.has("--engine-demo") {
            let directory = ChatEngine.defaultURL.deletingLastPathComponent()
            chat.sync = ChatSync(chat: chat, live: live, url: directory.appending(path: "eden-chat-sync.json"))
        }
        chat.prune(keeping: self.settings.keepChats, now: now)
        if persists { observeForSave() }
        observePretend()
    }

    // MARK: Convenience

    var weightUnit: WeightUnit {
        if let live, live.signedIn, let me = live.me { return me.units }
        return settings.weightUnit
    }

    var now: Date { clock.now }
    var todayKey: DayKey { clock.todayKey }

    // MARK: Live data

    /// Pulls the latest records from the Life server into the models (live variants only).
    func refreshLive() async {
        await refreshPass.run { await self.performRefresh() }
    }

    private func performRefresh() async {
        if personal {
            if UserDefaults.standard.bool(forKey: "eden.health.read") { await readPersonalHealth() }
            return
        }
        guard let live, live.signedIn else { return }
        // Apple Health lives on the phone: read it every time, even when the server pass below is skipped because a
        // sync is already running (opening the app starts one, so Health used to be skipped on every reopen).
        if ConsentCenter.allows(self) {
            await healthSteps.refresh(now: clock.now, observationDate: { [weak self] in
                guard let self, self.live?.signedIn == true, ConsentCenter.allows(self) else { return nil }
                return self.clock.now
            }, weightsChanged: { [weak self] in
                guard let self, let live = self.live, live.signedIn, ConsentCenter.allows(self) else { return }
                self.body.importedWeights = LiveMapper.importedWeights(live.cache.body ?? .null, healthWeights: self.healthSteps.weights)
            })
        }
        await live.refresh()
        guard live.signedIn else { return }
        let owner = live.account
        await docSync?.refresh()
        let extras = await LiveMapper.fetchExtras(live)
        guard live.signedIn, live.account == owner else { return }
        liveExtras.merge(extras)
        liveWriter?.settle()
        guard await LiveMapper.apply(live, to: self) else { return }
        liveWriter?.overlay()
        resolveSavedLabels()
        liveSyncedAt = clock.now
        save()
        LiveSelfTest.runAfterRefresh(self)
        await NDScheduler.shared.reschedule(self)
        #if DEBUG
        if LaunchArgs.has("--live-dump"), !dumpedLive {
            dumpedLive = true
            print(LiveMapper.dump(self))
        }
        #endif
    }

    // MARK: Seed / reset

    /// Restores every area to its sample seed (settings are kept).
    func seed() {
        guard !personal else { return }; guard !usesLiveData else { clearLiveModels(); return }
        food.seed(clock: clock)
        groceries = .sample(day: clock.key(-1))
        training.seed(clock: clock)
        care.seed(clock: clock)
        body.seed(clock: clock)
        _coach?.reset()
    }

    func resetSampleData() {
        activity.load([])
        foodLogUndos = [:]
        seed()
        save()
    }

    private func clearLiveModels() {
        groceries = GroceryModel()
        food.load(FoodModel().data)
        food.targets = .init(kcal: 0, protein: 0, proteinFloor: 0, carbs: 0, fat: 0, carbsSpecified: false, fatSpecified: false)
        food.goalRate = 0
        training.discard()
        training.load(TrainingModel().data)
        care.load(CareModel().data)
        care.commandments = []; care.planItemIDs = []
        body.load(.init(weighIns: [], plan: nil, days: []))
        liveExtras = LiveExtras()
        LiveCatalog.register([])
        liveSyncedAt = nil
        _coach?.reset()
    }

    // MARK: Persistence

    nonisolated struct Snapshot: Codable {
        var version = 1
        var whoopScores: [String: Double]? = nil
        var localBarcodes: [String: FoodItem]? = nil
        var food: FoodModel.Data
        var training: TrainingModel.Data
        var care: CareModel.Data
        var body: BodyModel.Data
        var liveExtras: LiveExtras? = nil
        var liveWrites: [LiveWrite]? = nil
        var activity: [ActivityEntry]? = nil
        var groceries: GroceryModel? = nil
        var pendingLabelResolutions: [String: String]? = nil
    }

    var snapshot: Snapshot { Snapshot(whoopScores: whoopScores, localBarcodes: localBarcodes, food: food.data, training: training.data, care: care.data, body: body.data, liveExtras: hasRealRecords ? liveExtras : nil, liveWrites: usesLiveData ? liveWrites : nil, activity: activity.entries, groceries: groceries, pendingLabelResolutions: pendingLabelResolutions) }

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("life-proto-store.json")
    }

    // Keep old sample caches out of live variants, including simulator --variant overrides.
    private var storeURL: URL {
        if let personalDirectory { return personalDirectory.appendingPathComponent("diary.json") }
        return usesLiveData ? Self.fileURL.deletingLastPathComponent().appendingPathComponent("life-proto-live-store.json") : Self.fileURL
    }

    @discardableResult
    func load() -> Bool {
        guard persists, let data = try? Data(contentsOf: storeURL),
              let snap = try? JSONDecoder.proto.decode(Snapshot.self, from: data), snap.version == 1 else { return false }
        whoopScores = snap.whoopScores ?? [:]
        localBarcodes = snap.localBarcodes ?? [:]
        liveExtras = snap.liveExtras ?? LiveExtras()
        liveWrites = snap.liveWrites ?? []
        pendingLabelResolutions = snap.pendingLabelResolutions ?? [:]
        activity.load(snap.activity ?? [])
        groceries = snap.groceries ?? (hasRealRecords ? GroceryModel() : .sample(day: clock.key(-1)))
        food.load(snap.food); training.load(snap.training); care.load(snap.care); body.load(snap.body)
        return true
    }

    func save() {
        guard persists, !unreadableDiary else { return }
        let value = snapshot, url = storeURL
        snapshotWriter.schedule {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.proto.encode(value).write(to: url, options: .atomic)
        }
    }

    func flushPersistence() async {
        saveTask?.cancel()
        save()
        try? await snapshotWriter.flush()
        try? await chat.flushPersistence()
    }

    /// Re-registers observation of everything persisted; any change schedules a save.
    private func observeForSave() {
        withObservationTracking { _ = snapshot } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.scheduleSave()
                self.observeForSave()
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func observePretend() {
        withObservationTracking { _ = clock.pretend } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                UserDefaults.standard.set(self.clock.pretend.rawValue, forKey: "pretend")
                self.body.generate(clock: self.clock)
                self.observePretend()
            }
        }
    }
}

extension JSONEncoder {
    nonisolated static var proto: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return e }
}
extension JSONDecoder {
    nonisolated static var proto: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }
}

/// Presentation state shared by both shells.
@Observable
final class UIRouter {
    enum TabA: Hashable { case today, food, training, trends, care, plus }
    enum TabB: Hashable { case `do`, understand }

    var tabA: TabA = .today
    var tabB: TabB = .do
    var pendingJump: String?
    var showCoach = false
    var showSettings = false
    var showWorkout = false
    /// Set by widgets, Control Center and Siri: open voice mode / a screen once the shell is up.
    var requestVoice = false
    var pendingScreen: AppCapabilities.Screen?
    var pendingWorkoutStart = false
    /// Settings → What's on Today: open Edit Today once Settings has closed.
    var requestTodayEdit = false
    /// The capture sheet (+ in Life A, the capture row in Life B). `captureMode` picks the page it opens on.
    var showCaptureSheet = false
    var captureMode: CaptureSheetMode = .home

    func openCapture(_ mode: CaptureSheetMode = .home) {
        captureMode = mode
        showCaptureSheet = true
    }
}

enum CaptureSheetMode: String, Hashable {
    case home, type, photo, scan, search
}
