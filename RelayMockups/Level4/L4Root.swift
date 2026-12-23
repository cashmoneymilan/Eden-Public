import SwiftUI

// Level 4 · "AI as an operator" storyboards. The Coach starts things, inside limits the user sets, always explainable
// and undoable. Static frames rendered from real SwiftUI over the sample store.
//
//   --l4 <id> [--step n] [--look black|glass]      ids: proactive-day (5), guardrails (2), notices (2)
//   --l4-dump                                       prints the computed facts to the console (DEBUG)
//
// Every figure is computed from the seeded store (L4Facts). The store has no calendar, weather or location data,
// so no frame implies any.

enum L4 {
    static let id: String? = LaunchArgs.value("--l4")
    static let step: Int = Int(LaunchArgs.value("--step") ?? "1") ?? 1
    static var glass: Bool { LaunchArgs.value("--look") == "glass" }
}

struct L4Root: View {
    var id: String
    @Environment(AppStore.self) private var store
    @State private var ready = false

    var body: some View {
        let look = Look(material: L4.glass ? .glass : .black, accentKind: .green)
        ZStack {
            PageBackground()
            if ready { L4Scene(id: id, step: L4.step) }
        }
        .environment(\.look, look)
        .tint(look.accentInk)
        .preferredColorScheme(look.scheme)
        .overlay(alignment: .topLeading) {
            if !L4Scene.isLockScreen(id: id, step: L4.step) {
                SampleMark().environment(\.look, look)
                    .padding(.leading, 38).padding(.top, 46).ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .task {
            store.clock.pretend = .evening
            store.seed()
            L4Prep.run(id, step: L4.step, store: store)
            if LaunchArgs.has("--l4-dump") { L4Facts(store).dump() }
            ready = true
        }
    }
}

struct L4Scene: View {
    var id: String
    var step: Int

    static func isLockScreen(id: String, step: Int) -> Bool { id == "proactive-day" && step <= 3 }

    var body: some View {
        switch (id, step) {
        case ("proactive-day", 1): L4MorningBriefLock()
        case ("proactive-day", 2): L4ProteinNudgeLock()
        case ("proactive-day", 3): L4GymLiveActivity()
        case ("proactive-day", 4): L4TomorrowPlan()
        case ("proactive-day", _): L4WeeklyReview()
        case ("guardrails", 1): L4GuardrailsSettings()
        case ("guardrails", _): L4ActivityLog()
        case ("notices", 1): L4PatternCard()
        case ("notices", _): L4MissedLunch()
        default: Text("Unknown storyboard \(id)").foregroundStyle(.red)
        }
    }
}

/// Scene time of each frame (status bar and "so far" cut-off).
enum L4Time {
    static func of(_ id: String, _ step: Int) -> (h: Int, m: Int) {
        switch (id, step) {
        case ("proactive-day", 1): return (7, 5)
        case ("proactive-day", 2): return (16, 0)
        case ("proactive-day", 3): return (17, 52)
        case ("proactive-day", 4): return (22, 0)
        case ("proactive-day", _): return (18, 0)
        case ("guardrails", _): return (22, 5)
        case ("notices", 1): return (21, 50)
        default: return (14, 30)
        }
    }
}

/// Puts the store in each frame's state, using the models' own writers.
enum L4Prep {
    @MainActor static func run(_ id: String, step: Int, store: AppStore) {
        // The seed leaves out today's meals and doses whose real time hasn't come yet. Storyboards keep their own
        // time of day, so seed today's diary and doses in full, then cut them back to the frame's time.
        let fullDay = Clock(realNow: { store.clock.at(hour: 23, minute: 59) })
        store.food.seed(clock: fullDay)
        store.care.seed(clock: fullDay)
        store.care.clock = store.clock
        let (h, m) = L4Time.of(id, step)
        let sceneTime = store.clock.at(hour: h, minute: m)
        for e in store.food.entries(on: store.clock.todayKey) where e.time > sceneTime { store.food.remove(e.id) }
        store.care.doses.removeAll { $0.day == store.clock.todayKey && $0.time > sceneTime }

        let f = L4Facts(store)
        let morningAdd = !f.proposesLighter   // what the 7:05 brief proposed (and Milan approved at 7:06)
        switch (id, step) {
        case ("proactive-day", 3):
            if morningAdd { logShake(store) }
            L4Session.run(store, f, finished: false)
        case ("proactive-day", 4), ("proactive-day", 5), ("guardrails", 2), ("notices", 1):
            logShake(store)
            L4Session.run(store, f, finished: true)
        case ("notices", 2):
            for e in store.food.entries(on: store.clock.todayKey) where e.meal == .lunch { store.food.remove(e.id) }
        default: break
        }
    }

    /// The Core Power logged from the 4 PM notification (replaces the seed's afternoon snack).
    @MainActor static func logShake(_ store: AppStore) {
        guard let def = FoodLibrary.food("corepower") else { return }
        for e in store.food.entries(on: store.clock.todayKey) where e.meal == .snack { store.food.remove(e.id) }
        store.food.add(FoodEntry(day: store.clock.todayKey, meal: .snack, time: L4Facts.shakeTime(store.clock), items: [FoodItem(def, qty: 1)],
                                 heard: nil, title: nil))
    }
}

/// Today's session as the storyboard tells it: started from the routine, then either made lighter (low recovery,
/// approved in the morning) or, on a normal day, the main lift's remaining sets raised 5 lb after set 1
/// (inside the ±10% Coach may change on its own; it tells the user after).
enum L4Session {
    @MainActor static func run(_ store: AppStore, _ f: L4Facts, finished: Bool) {
        guard let r = f.todayRoutine else { return }
        let t = store.training
        let start = finished ? L4Facts.sessionStart(store.clock) : store.clock.now.addingTimeInterval(-14 * 60)
        t.start(r, at: start)
        if f.proposesLighter { L4Lighter.apply(store) }
        guard var w = t.active, !w.exercises.isEmpty else { return }
        // Warm-up and set 1 of the main lift.
        var at = start
        for si in w.exercises[0].sets.indices.prefix(2) {
            at = at.addingTimeInterval(200)
            w.exercises[0].sets[si].done = true
            w.exercises[0].sets[si].loggedAt = at
        }
        if !f.proposesLighter, let c = f.cue(for: w.exercises[0].name), c.hitAll {
            for si in w.exercises[0].sets.indices where !w.exercises[0].sets[si].done && !w.exercises[0].sets[si].warmup {
                w.exercises[0].sets[si].weight = c.target
            }
        }
        if finished {
            for ei in w.exercises.indices {
                for si in w.exercises[ei].sets.indices where !w.exercises[ei].sets[si].done {
                    at = at.addingTimeInterval(170)
                    w.exercises[ei].sets[si].done = true
                    w.exercises[ei].sets[si].loggedAt = at
                }
            }
            t.active = w
            t.finish(at: at.addingTimeInterval(240))
        } else {
            t.active = w
            t.restDuration = TrainingModel.defaultRest(for: w.exercises[0].name)
            t.restEndsAt = Date().addingTimeInterval(118)
        }
    }
}

/// The lighter plan from a low-recovery morning: the main lift stays as written, every other exercise drops a set.
enum L4Lighter {
    static func sets(_ r: Routine) -> (before: Int, after: Int, rows: [(String, Int, Int)]) {
        let rows = r.exercises.enumerated().map { i, e in (e.name, e.sets, i == 0 ? e.sets : max(1, e.sets - 1)) }
        return (rows.map(\.1).reduce(0, +), rows.map(\.2).reduce(0, +), rows)
    }

    @MainActor static func apply(_ store: AppStore) {
        guard var w = store.training.active else { return }
        for ei in w.exercises.indices where ei > 0 {
            if let last = w.exercises[ei].sets.lastIndex(where: { !$0.warmup }), w.exercises[ei].workingSets.count > 1 {
                w.exercises[ei].sets.remove(at: last)
            }
        }
        store.training.active = w
    }
}
