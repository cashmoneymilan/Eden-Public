import Foundation

/// Opt-in simulator checks of the reported failures, using the app's real models and capture transaction.
enum RegressionSelfCheck {
    static func run(_ store: AppStore) {
        for text in ["nan eggs", "100000000000000000000 eggs", "nan grams chicken", "100000000000000000000 grams chicken", "inf for 8", "100000000000000000000 dozen eggs"] {
            precondition(Matcher.parse(text).isEmpty, text)
        }
        for value in [Double.nan, .infinity, -.infinity, Double(Int.max), 1e30] {
            precondition(FoodDef.fmt(value) == "—")
            precondition(FoodLibrary.food("chicken")!.amountText(value) == "— g")
        }
        precondition(Matcher.parse("2 eggs and toast").foods.count == 2)
        print("REGRESSION numeric input: rejected safely; normal food still matches")

        let training = store.training
        let saved = training.data
        let food = store.food.data
        let body = store.body.data
        defer {
            training.load(saved)
            store.food.load(food)
            store.body.load(body)
            store.capture.dismissToast()
        }
        let now = store.clock.now
        training.start(TrainingModel.seedRoutines[0], at: now)
        let before = training.active!
        let placed = training.logSet(weight: 185, reps: 8, exercise: "Bench Press", at: now)!
        let exercise = training.active!.exercises[0]
        let next = exercise.sets[exercise.currentSetIndex!]
        training.toggleSet(exercise: exercise.id, set: next.id, at: now.addingTimeInterval(1))
        let manualDeadline = training.restEndsAt
        training.undoSet(placed.undo)
        precondition(training.active!.exercises[0].sets.first { $0.id == placed.undo.setID } == placed.undo.previous)
        precondition(training.active!.exercises[0].sets.first { $0.id == next.id }!.done)
        precondition(training.restEndsAt == manualDeadline)
        training.active = before
        let added = training.logSet(weight: 50, reps: 10, exercise: "New exercise", at: now)!
        training.undoSet(added.undo)
        precondition(training.active == before)
        training.active!.exercises[0].sets.indices.forEach { training.active!.exercises[0].sets[$0].done = true }
        let full = training.active!
        let appended = training.logSet(weight: 185, reps: 8, exercise: "Bench Press", at: now)!
        training.undoSet(appended.undo)
        precondition(training.active == full)
        print("REGRESSION set Undo: original values restored; manual set preserved; created rows removed")

        training.active = nil
        let history = training.history
        store.capture.beginTyping()
        store.capture.submit("185 for 8")
        store.capture.logLooseSets()
        precondition(store.capture.toast?.undo != nil)
        store.capture.undoToast()
        precondition(training.history == history)
        training.logLooseSet(weight: 100, reps: 5, exercise: nil, at: now)
        let existing = training.history
        let entryIDs = store.food.entries.map(\.id)
        store.capture.beginTyping()
        store.capture.submit("185 for 8 and 2 eggs")
        store.capture.logLooseSets()
        precondition(store.food.entries.map(\.id) != entryIDs)
        store.capture.undoToast()
        precondition(training.history == existing && store.food.entries.map(\.id) == entryIDs)
        print("REGRESSION standalone and mixed capture Undo: history and food restored")

        let calendar = Calendar.current
        var real = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: Date())!
        let clock = Clock(realNow: { real })
        clock.pretend = .morning
        let morning = clock.now
        real = real.addingTimeInterval(120)
        clock.refresh()
        precondition(abs(clock.now.timeIntervalSince(morning) - 120) < 0.01)
        precondition(clock.todayKey == Clock.key(clock.now))
        clock.pretend = .evening
        let oldDay = clock.todayKey
        let generated = BodyModel()
        generated.generate(clock: clock)
        real = real.addingTimeInterval(4 * 3600)
        clock.refresh()
        precondition(clock.todayKey != oldDay && clock.todayKey == Clock.key(clock.now))
        generated.generateIfNeeded(clock: clock)
        _ = generated.addWeighIn(178.4, at: clock.now)
        precondition(generated.today?.day == clock.todayKey && generated.weights.last?.value == 178.4)
        print("REGRESSION midnight: continuous Pretend time, matching day keys, current body and weight")

        training.startRest(for: "Bench Press")
        let deadline = training.restEndsAt!
        clock.pretend = .morning
        let persisted = try! JSONEncoder.proto.encode(training.data)
        training.load(try! JSONDecoder.proto.decode(TrainingModel.Data.self, from: persisted))
        // secondsSince1970 round-trips through a Double, so allow sub-millisecond drift.
        precondition(abs((training.restEndsAt ?? .distantPast).timeIntervalSince(deadline)) < 0.001
                     && (175...180).contains(deadline.timeIntervalSinceNow))
        training.seed(clock: clock)
        precondition(training.restEndsAt == nil)
        print("REGRESSION rest: real deadline survives persistence and Pretend; reset clears rest")
        print("REGRESSION SELF-CHECK PASSED")
    }
}
