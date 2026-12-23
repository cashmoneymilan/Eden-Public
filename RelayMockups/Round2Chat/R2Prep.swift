import Foundation

/// Puts the sample store into each storyboard's state, using the models' own writers.
enum R2Prep {
    @MainActor static func run(_ id: String, step: Int, store: AppStore) {
        let t = store.training
        let now = store.clock.now
        switch id {
        case "workout-in-chat", "workout-in-chat-glass":
            guard let r = t.routines.first(where: { $0.name == "Upper B" }) else { return }
            t.start(r, at: now.addingTimeInterval(step >= 3 ? -54 * 60 : -4 * 60))
            if step == 1 { done(store, exercise: 0, sets: 1) }                 // warm-up done
            if step == 2 { done(store, exercise: 0, sets: 2); rest(store, left: 131) }
            if step >= 3 {
                for i in 0..<(t.active?.exercises.count ?? 0) { done(store, exercise: i, sets: 99) }
                t.finish(at: now)
            }
        case "today-workout-mode":
            guard step >= 2, let r = t.routines.first(where: { $0.name == "Upper B" }) else { return }
            t.start(r, at: now.addingTimeInterval(-21 * 60))
            done(store, exercise: 0, sets: 99)
            done(store, exercise: 1, sets: 1)
            rest(store, left: 74)
        case "ask-from-page":
            // Scenario: dinner isn't logged yet (the seed logs the whole day), so there's a protein gap to close.
            for e in store.food.entries(on: store.clock.todayKey) where e.meal == .dinner || e.meal == .snack { store.food.remove(e.id) }
        case "plan-autotick":
            // 7:40 AM: drop today's food and doses the seed timed later in the day, so the plan shows what's true so far.
            for e in store.food.entries(on: store.clock.todayKey) where e.time > now { store.food.remove(e.id) }
            store.care.doses.removeAll { $0.day == store.clock.todayKey && $0.time > now }
        case "plan-edit":
            // Scenario: magnesium isn't in the plan yet (the seed has it with dinner), so "I'm adding it" is new.
            store.care.supplements.removeAll { $0.id == "magnesium" }
            store.care.doses.removeAll { $0.supplementID == "magnesium" }
            if step >= 2 {
                store.care.supplements.append(Supplement(id: "magnesium", name: "Magnesium glycinate", dose: "400 mg", timing: "Before bed",
                                                         aliases: ["magnesium"]))
            }
        default: break
        }
    }

    /// Marks the first `sets` sets (warm-up included) of an exercise done, a few minutes apart.
    @MainActor static func done(_ store: AppStore, exercise: Int, sets: Int) {
        let t = store.training
        guard let w = t.active, w.exercises.indices.contains(exercise) else { return }
        let ex = w.exercises[exercise]
        for (i, s) in ex.sets.prefix(sets).enumerated() where !s.done {
            t.toggleSet(exercise: ex.id, set: s.id, at: w.start.addingTimeInterval(Double(exercise * 9 + i * 3) * 60))
        }
        t.skipRest()
    }

    @MainActor static func rest(_ store: AppStore, left: TimeInterval) {
        let t = store.training
        guard let w = t.active, let ex = w.exercises.last(where: { $0.doneCount > 0 }) else { return }
        t.restDuration = TrainingModel.defaultRest(for: ex.name)
        t.restEndsAt = Date().addingTimeInterval(left)
    }
}
