import SwiftUI

// Level 3 · "AI as the interface". Static storyboard frames, real SwiftUI over the sample store.
//
//   --l3 F|G --step n [--look black|glass]
//
// F "One conversation": the home screen is today's conversation (6 frames).
// G "Living canvas": no transcript; Today is a canvas of blocks the Coach composes for the moment (4 frames).
//
// Each frame reseeds the store for the whole day, then trims it back to the frame's scene time, so the figures are
// what the sample data says at that moment. The app clock itself only knows 7:40 AM and 8:35 PM ("Pretend it's…"),
// so midday and gym-time frames run on the evening clock with food, doses and today's strain/steps cut to the scene.

enum L3 {
    static let id: String? = LaunchArgs.value("--l3")
    static let step: Int = Int(LaunchArgs.value("--step") ?? "1") ?? 1
    static var glass: Bool { LaunchArgs.value("--look") == "glass" }
}

/// The time of day a frame shows (status bar is overridden to match when capturing).
struct L3Scene {
    var hour: Int
    var minute: Int
    var morning: Bool { hour < 11 }

    static func of(_ id: String, _ step: Int) -> L3Scene {
        switch (id, step) {
        case ("F", 1), ("G", 1): return .init(hour: 7, minute: 40)
        case ("G", 2): return .init(hour: 7, minute: 40)
        case ("F", 2), ("F", 4), ("F", 5): return .init(hour: 13, minute: 5)
        case ("F", 3), ("G", 3): return .init(hour: 17, minute: 52)
        default: return .init(hour: 20, minute: 35)
        }
    }
}

private struct L3SceneKey: EnvironmentKey { static let defaultValue = L3Scene(hour: 20, minute: 35) }
extension EnvironmentValues {
    var l3Scene: L3Scene {
        get { self[L3SceneKey.self] }
        set { self[L3SceneKey.self] = newValue }
    }
}

struct L3Root: View {
    var id: String
    @Environment(AppStore.self) private var store
    @State private var ready = false

    var body: some View {
        let look = Look(material: L3.glass ? .glass : .black, accentKind: .green)
        let scene = L3Scene.of(id, L3.step)
        ZStack {
            PageBackground()
            if ready {
                switch id {
                case "F": L3ConceptF(step: L3.step)
                case "G": L3ConceptG(step: L3.step)
                default: Text("Unknown Level 3 concept \(id)").foregroundStyle(.red)
                }
            }
        }
        .environment(\.look, look)
        .environment(\.l3Scene, scene)
        .tint(look.accentInk)
        .preferredColorScheme(look.scheme)
        .overlay(alignment: .topLeading) {
            SampleMark().environment(\.look, look)
                .padding(.leading, 38).padding(.top, 46).ignoresSafeArea().allowsHitTesting(false)
        }
        .task {
            store.clock.pretend = scene.morning ? .morning : .evening
            // Pretend regenerates the body series asynchronously; let that land before preparing the frame.
            try? await Task.sleep(for: .milliseconds(150))
            L3Prep.run(id, step: L3.step, scene: scene, store: store)
            ready = true
        }
    }
}

/// Puts the sample store into each frame's state, using the models' own seeds and writers.
enum L3Prep {
    @MainActor static func run(_ id: String, step: Int, scene: L3Scene, store: AppStore) {
        // The whole sample day, independent of the real time of the capture: seed with a clock fixed at 11:59 PM.
        let endOfDay = store.clock.at(hour: 23, minute: 59)
        let full = Clock(realNow: { endOfDay })
        store.seed()
        store.food.seed(clock: full)
        store.care.seed(clock: full)
        // Cut today back to the scene time.
        let at = store.clock.at(hour: scene.hour, minute: scene.minute)
        for e in store.food.entries(on: store.todayKey) where e.time > at { store.food.remove(e.id) }
        store.care.doses.removeAll { $0.day == store.todayKey && $0.time > at }
        // Today's strain and steps scale with the hour (BodyModel's own formula), so generate them for the scene.
        store.body.generate(clock: Clock(realNow: { at }))

        let t = store.training
        switch (id, step) {
        case ("F", 1), ("G", 1), ("G", 2):
            // Breakfast is being logged in F-1 (the card is counting down), so nothing is in the diary yet.
            for e in store.food.entries(on: store.todayKey) { store.food.remove(e.id) }
        case ("F", 3), ("G", 3):
            // Upper B, 24 minutes in: overhead press and pull-ups done, first incline set done, resting.
            guard let r = t.routines.first(where: { $0.name == "Upper B" }) else { return }
            t.start(r, at: store.clock.now.addingTimeInterval(-24 * 60))
            R2Prep.done(store, exercise: 0, sets: 99)
            R2Prep.done(store, exercise: 1, sets: 99)
            R2Prep.done(store, exercise: 2, sets: 1)
            R2Prep.rest(store, left: 104)
        case ("G", 4):
            // "I'm adding magnesium" is new: take it out of the seeded plan, as in round 2's plan-edit.
            store.care.supplements.removeAll { $0.id == "magnesium" }
            store.care.doses.removeAll { $0.supplementID == "magnesium" }
        default: break
        }
    }
}

extension L3Scene {
    /// "1:05 PM" for the scene, or an earlier/later time today.
    @MainActor func time(_ store: AppStore, plus minutes: Int = 0) -> String {
        Clock.time(store.clock.at(hour: hour, minute: minute).addingTimeInterval(Double(minutes) * 60))
    }
}
