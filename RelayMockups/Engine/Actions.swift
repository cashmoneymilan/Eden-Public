import Foundation

/// Every change the app can make is one of these. Tools map onto them (`propose_*` wraps one as a pending card that
/// Approve runs), the chat's own buttons (workout card, pins, cards) call them, and the local fast path runs them
/// without the model. Codable so a pending card survives relaunch.
enum AppAction: Codable, Hashable {
    case resolveHalfSaved(ids: [String], void: Bool)
    case resolveOpenItems([ResolvedItem])
    case freshStartDone(Bool)
    case nudgeSettings(Set<NudgeKind>)
    case keepChats(KeepChats)
    case reminderSettings(care: Bool, coach: Bool)
    case checkInTiming(CheckInTiming)
    case memory(MemoryChange)
    case restoreStreakWeek(DayKey)
    case peptidePlan(PeptidePlanChange)
    case logPeptide(product: String, amountMg: Double?, site: String?, unit: String? = nil, notes: String? = nil)
    case removePeptideDose(UUID)
    case mixVial(product: String, strengthMg: Double, waterML: Double, dosesBefore: Double)
    case addGroceries([GroceryInput])
    case addPantry([GroceryInput])
    case editPantry(String, name: String?, remaining: Double?, unit: String? = nil)
    case deletePantry(String)
    case editGrocery(String, GroceryInput)
    case reorderGroceries([String])
    case buyGrocery(String)
    case removeGrocery(String)
    /// A delivered item: the user still has it, or it's used up (leaves the pantry).
    case checkPantry([String], stillHave: Bool)
    /// Food, sets, supplements taken, a weigh-in and check-in feelings, as one undoable log.
    case log(LogPayload)
    case skipMeal(Meal, DayKey)
    case removeFoodEntry(UUID)
    case editFoodEntry(id: UUID, items: [FoodItem], meal: Meal, title: String?, expectedItems: [FoodItem]? = nil)
    case saveMeal(name: String, items: [FoodItem])
    case removeSavedMeal(UUID)
    case addSet(exercise: UUID)
    case removeSet(exercise: UUID, set: UUID)
    case editSet(exercise: UUID, set: UUID, weight: Double?, changeWeight: Bool, reps: Int?)
    case addExercise(name: String, note: String?)
    case swapExercise(exercise: UUID, replacement: String)
    case addRoutineExercise(routine: UUID, name: String)
    case logDose(supplementID: String, dose: String?)
    case removeDose(UUID)
    case removeJournal(UUID)
    case weighIn(Double)
    case startingWeight(Double, date: Date)
    case removeWeighIn(UUID)
    case checkInDraft(scores: [CheckScore], note: String?)
    case eveningCheckIn(scores: [CheckScore], journal: String, ticks: [Int], doses: [LogPayload.Dose])
    case weeklyCheckIn(record: CheckInRecord, targets: FoodModel.Targets?)
    case adjustment(kind: String, decision: String)
    case restartRest(exercise: String)
    case resetSampleData
    case supplement(SupplementChange)
    case goal(GoalChange)
    case logGoalValue(String, Double)
    case dismissGoalSuggestion(String)
    case plan(PlanChange)
    case tickPlan(index: Int, on: Bool)
    case target(TargetsChange)
    /// Start, move, lighten, finish or discard a workout.
    case workout(WorkoutChange)
    case toggleSet(exercise: UUID, set: UUID)
    case saveCheckIn(scores: [CheckScore], note: String?)
    case journal(String)
    case pinChart(ChartSpec)
    case unpinChart(ChartSpec)
    /// Onboarding's plan setup (device-only): his name for a routine, what ticks a plan item, what's tracked today.
    case renameRoutine(from: String, to: String)
    case planBacking(text: String, backing: PlanBacking)
    case trackPlanToday(text: String, day: DayKey, on: Bool)

    /// Registry catalog (name, what it does). Used by the report and kept next to the cases so coverage is visible.
    static let catalog: [(String, String)] = [
        ("resolveHalfSaved / resolveOpenItems", "Close unfinished items as one change with Undo; catalog foods only before sending"),
        ("memory", "Add, edit or remove something Eden remembers, with Undo"),
        ("keepChats", "Choose how long conversations are kept; prune on the next launch"),
        ("checkInTiming / restoreStreakWeek", "Choose check-in and quiet times; excuse a missed week with Undo"),
        ("nudgeSettings", "Choose Eden nudges with Undo"),
        ("freshStartDone / reminderSettings", "Finish Fresh start and choose reminders with Undo"),
        ("peptidePlan / logPeptide / removePeptideDose / mixVial", "Record peptide plans, injections and vials with Undo; arithmetic only"),
        ("addGroceries / buyGrocery / removeGrocery", "Add, tick off or remove shopping items with Undo"),
        ("checkPantry", "Mark a delivered item still in the pantry or used up, with Undo"),
        ("log", "Log foods (sample library), sets (into the running workout or on their own), supplements taken, a weigh-in, check-in feelings"),
        ("skipMeal", "Mark today's missed meal skipped on this device"),
        ("removeFoodEntry / editFoodEntry", "Delete, move or edit a logged meal"),
        ("saveMeal / removeSavedMeal", "Save or remove a reusable meal on this device"),
        ("swapExercise / addRoutineExercise", "Swap pending workout sets or add a routine exercise with Undo"),
        ("addSet / removeSet / editSet / addExercise", "Edit the running workout before finishing"),
        ("logDose / removeDose", "Log or remove a supplement dose"),
        ("removeJournal", "Remove a journal entry"),
        ("weighIn / removeWeighIn", "Log or remove a weigh-in; live variants save to the Life server"),
        ("checkInDraft / eveningCheckIn", "Edit a draft or save scores, journal, ticks and doses together"),
        ("weeklyCheckIn", "Keep or update weekly food targets"),
        ("adjustment", "Approve, decline or clear a device-only plan adjustment"),
        ("restartRest", "Restart a running workout's rest timer"),
        ("resetSampleData", "Restore the sample models"),
        ("supplement", "Add a supplement, change its dose or time, remove it"),
        ("goal / logGoalValue", "Add, edit or remove a custom goal with approval; log manual values with Undo"),
        ("plan", "Add, reword or remove a plan item, with data-backed or manual ticking"),
        ("tickPlan", "Tick or untick a plan item today"),
        ("target", "Propose calorie / protein / protein-floor targets from today; always needs approval, then live variants save to the Life server"),
        ("workout", "Start, move to tomorrow, make lighter, finish or discard a workout"),
        ("toggleSet", "Tick a set in the running workout"),
        ("saveCheckIn", "Save tonight's check-in"),
        ("journal", "Add a journal entry"),
        ("pinChart / unpinChart", "Pin a chart to Eden's home"),
        ("renameRoutine / planBacking / trackPlanToday", "Plan setup on this device: rename a routine, choose what ticks a plan item, set an item aside today"),
    ]
}

/// Runs `AppAction`s against the store and hands back an Undo. The only place user actions change data.
/// Each run re-checks the store, so a stale card (the supplement was removed meanwhile, a workout started)
/// fails with a plain reason instead of doing something unexpected.
@MainActor
struct ActionRegistry {
    let store: AppStore
    /// Records where a plan item's tick comes from (owned by the chat engine).
    var setBacking: (String, PlanBacking?) -> Void = { _, _ in }
    /// Pins or unpins a chart on Coach's home (owned by the chat engine).
    var setPinned: (ChartSpec, Bool) -> Void = { _, _ in }

    struct Applied {
        var summary: String
        var writes: [LiveWrite] = []
        var foodEntry: FoodEntry? = nil
        var loggedSets: [(exercise: String, setNumber: Int)] = []
        var canUndo: () -> Bool = { true }
        var undo: () -> Void
    }

    struct Failure: Error, LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    func perform(_ a: AppAction, source: ActivityEntry.Source = .you) throws -> Applied {
        let restBefore = (store.training.restEndsAt, store.training.restDuration)
        var applied = try performLocal(a)
        if case .workout = a {
            let undo = applied.undo
            applied.undo = { undo(); restoreRest(restBefore.0, duration: restBefore.1) }
        }
        let canUndo = applied.canUndo
        switch a {
        case .supplement:
            let after = supplementContent(store.care.supplements)
            applied.canUndo = { canUndo() && supplementContent(store.care.supplements) == after }
        case .plan:
            let after = (store.care.commandments, store.care.done, store.care.planItemIDs)
            applied.canUndo = { [store] in canUndo() && store.care.commandments == after.0 && store.care.done == after.1 && store.care.planItemIDs == after.2 }
        case .target, .weeklyCheckIn:
            let after = (store.food.targets, store.food.targetHistory, store.food.weeklyCheckIns, store.food.checkInRecords)
            applied.canUndo = { [store] in canUndo() && store.food.targets == after.0 && store.food.targetHistory == after.1 && store.food.weeklyCheckIns == after.2 && store.food.checkInRecords == after.3 }
        case .workout:
            let after = (store.training.active, store.training.history, store.body.plan)
            applied.canUndo = { [store] in canUndo() && store.training.active == after.0 && workoutContent(store.training.history) == workoutContent(after.1) && store.body.plan == after.2 }
        default: break
        }
        if let writer = store.liveWriter, !applied.writes.isEmpty {
            let undo = applied.undo, writes = applied.writes
            writer.submit(writes)
            applied.undo = { undo(); writer.revert(writes) }
        }
        let activity = store.activity
        let id = activity.append(time: store.clock.now, summary: applied.summary, source: source,
                                 canUndo: applied.canUndo, undo: applied.undo)
        applied.undo = { [weak activity] in activity?.undo(id) }
        applied.canUndo = { [weak activity] in activity?.canUndo(id) ?? false }
        return applied
    }

    func performLocal(_ a: AppAction) throws -> Applied {
        switch a {
        case .resolveHalfSaved(let ids, let void): return try resolveHalfSaved(ids: ids, void: void)
        case .resolveOpenItems(let items): return try resolveOpenItems(items)
        case .freshStartDone(let done):
            let before = FreshStartPrefs.done; FreshStartPrefs.done = done
            return Applied(summary: done ? "Fresh start finished" : "Fresh start reopened") { FreshStartPrefs.done = before }
        case .memory(let change):
            let before = store.memory.items
            if case .add(let item) = change, store.memory.items.count >= EdenMemory.maxItems {
                throw Failure(message: "Eden already remembers \(EdenMemory.maxItems) things. Remove one first.")
            }
            store.memory.apply(change)
            let summary: String
            switch change {
            case .add(let item): summary = "Eden will remember: \(item.text)"
            case .edit: summary = "Changed something Eden remembers"
            case .remove: summary = "Eden forgot one thing"
            }
            return Applied(summary: summary) { [store] in store.memory.restore(before) }
        case .checkInTiming(let timing):
            let before = store.settings.checkInTiming
            guard [timing.midday, timing.evening, timing.quietStart, timing.quietEnd].allSatisfy({ (0..<1440).contains($0) }) else {
                throw Failure(message: "Choose a valid time.")
            }
            store.settings.checkInTiming = timing
            return Applied(summary: "Check-in times updated") { [store] in store.settings.checkInTiming = before }
        case .restoreStreakWeek(let week):
            guard Streaks.training(store).canRestoreWeek == week else { throw Failure(message: "That week cannot be restored.") }
            let before = (store.settings.excusedWeeks, store.settings.restoredAtWeeks)
            store.settings.excusedWeeks.insert(week)
            store.settings.restoredAtWeeks.insert(Clock.key(Streaks.weekStart(store.now)))
            return Applied(summary: "Last week excused") { [store] in
                store.settings.excusedWeeks = before.0; store.settings.restoredAtWeeks = before.1
            }
        case .nudgeSettings(let kinds):
            let before = store.settings.nudges
            store.settings.nudges = kinds
            return Applied(summary: "Eden nudges updated") { [store] in store.settings.nudges = before }
        case .keepChats(let keep):
            let before = store.settings.keepChats
            store.settings.keepChats = keep
            return Applied(summary: "Conversation retention updated") { store.settings.keepChats = before }
        case .reminderSettings(let care, let coach):
            let before = (store.settings.careReminders, store.settings.coachCheckIns)
            store.settings.careReminders = care; store.settings.coachCheckIns = coach
            return Applied(summary: "Reminders updated") { [store] in
                store.settings.careReminders = before.0; store.settings.coachCheckIns = before.1
            }
        case .peptidePlan(let change): return try peptidePlan(change)
        case .logPeptide(let product, let amount, let site, let unit, let notes): return try logPeptide(product: product, amountMg: amount, site: site, unit: unit, notes: notes)
        case .removePeptideDose(let id): return try removePeptideDose(id)
        case .mixVial(let product, let strength, let water, let before): return try mixVial(product: product, strengthMg: strength, waterML: water, dosesBefore: before)
        case .addGroceries(let items): return try addGroceries(items)
        case .addPantry(let items): return try addPantry(items)
        case .editPantry(let id, let name, let remaining, let unit): return try editPantry(id, name: name, remaining: remaining, unit: unit)
        case .deletePantry(let id): return try deletePantry(id)
        case .editGrocery(let id, let item): return try editGrocery(id, item: item)
        case .reorderGroceries(let ids): return try reorderGroceries(ids)
        case .buyGrocery(let id): return try changeGrocery(id, remove: false)
        case .removeGrocery(let id): return try changeGrocery(id, remove: true)
        case .checkPantry(let ids, let stillHave): return try checkPantry(ids, stillHave: stillHave)
        case .log(let l): return try log(l)
        case .skipMeal(let meal, let day):
            guard day == store.todayKey, store.food.entries(on: day, meal: meal).isEmpty else {
                throw Failure(message: "That meal is already logged or the day has changed.")
            }
            let key = "lb.skippedMeals"
            let before = UserDefaults.standard.string(forKey: key) ?? ""
            var marks = before.split(separator: "|").map(String.init).filter { $0.hasPrefix(day) }
            let mark = "\(day):\(meal.rawValue)"
            guard !marks.contains(mark) else { throw Failure(message: "Already marked skipped.") }
            marks.append(mark)
            UserDefaults.standard.set(marks.joined(separator: "|"), forKey: key)
            return Applied(summary: "\(meal.title) marked skipped", canUndo: {
                (UserDefaults.standard.string(forKey: key) ?? "").split(separator: "|").contains(Substring(mark))
            }) {
                UserDefaults.standard.set(before, forKey: key)
            }
        case .removeFoodEntry(let id):
            guard let e = store.food.entries.first(where: { $0.id == id }) else { throw Failure(message: "That meal is already gone.") }
            let index = store.food.entries.firstIndex { $0.id == id }!
            store.food.remove(id)
            return Applied(summary: "\(e.displayTitle) removed", writes: store.usesLiveData ? [.food(e, removal: true)] : [],
                           canUndo: { [store] in !store.food.entries.contains { $0.id == id } }) { [store] in
                store.food.entries.insert(e, at: min(index, store.food.entries.count))
            }
        case .editFoodEntry, .saveMeal, .removeSavedMeal, .addSet, .removeSet, .editSet, .addExercise,
             .logDose, .removeDose, .removeJournal, .weighIn, .startingWeight, .removeWeighIn, .checkInDraft,
             .eveningCheckIn, .weeklyCheckIn, .adjustment, .restartRest, .resetSampleData:
            return try screenAction(a)
        case .swapExercise(let exercise, let replacement): return try swapLibraryExercise(exercise, replacement: replacement)
        case .addRoutineExercise(let routine, let name): return try addLibraryExercise(name, routine: routine)
        case .supplement(let c): return try supplement(c)
        case .renameRoutine(let old, let new): return try obRenameRoutine(from: old, to: new)
        case .planBacking(let text, let backing): return try obPlanBacking(text, backing)
        case .trackPlanToday(let text, let day, let on): return try obTrackPlan(text, day: day, on: on)
        case .goal(let c): return try goal(c)
        case .logGoalValue(let id, let value): return try logGoalValue(id, value: value)
        case .dismissGoalSuggestion(let id):
            let before = store.goalSuggestionPrefs.dismissed[id]
            store.goalSuggestionPrefs.dismissed[id] = store.now
            return Applied(summary: "Suggestion hidden for four weeks") { [store] in store.goalSuggestionPrefs.dismissed[id] = before }
        case .plan(let c): return try plan(c)
        case .tickPlan(let i, let on):
            guard store.care.commandments.indices.contains(i) else { throw Failure(message: "No plan item \(i + 1).") }
            if store.care.planItemIDs.indices.contains(i), let id = store.care.planItemIDs[i], let goal = store.care.goal(id), goal.kind != .doIt {
                throw Failure(message: "This goal ticks from its progress. Log a value instead.")
            }
            let isGoal = store.care.planItemIDs.indices.contains(i) && store.care.planItemIDs[i].flatMap { store.care.goal($0) } != nil
            if !isGoal, let sup = store.care.planSupplement(store.care.commandments[i]) {
                // A supplement on the plan is its dose: ticking logs it, unticking removes today's.
                let taken = store.care.taken(sup.id, on: store.todayKey)
                if on { return taken == nil ? try performLocal(.logDose(supplementID: sup.id, dose: nil)) : Applied(summary: "Already taken", undo: {}) }
                guard let taken else { return Applied(summary: "Not taken today", undo: {}) }
                return try performLocal(.removeDose(taken.id))
            }
            let day = store.todayKey, was = store.care.isDone(i, on: day)
            let wording = store.care.commandments[i], before = store.care.done[day]
            let writes = store.usesLiveData && was != on ? liveTick(index: i, on: on) : []
            store.care.setDone(i, on, day: day)
            return Applied(summary: on ? "Ticked" : "Unticked", writes: writes, canUndo: { [store] in
                store.care.commandments.indices.contains(i) && store.care.commandments[i] == wording && store.care.isDone(i, on: day) == on
            }) { [store] in
                store.care.setDone(i, was, day: day)
                if before == nil, store.care.done[day]?.isEmpty == true { store.care.done[day] = nil }
            }
        case .target(let c): return try target(c)
        case .workout(let c): return try workout(c)
        case .toggleSet(let e, let s):
            guard let w = store.training.active, w.exercises.contains(where: { $0.id == e && $0.sets.contains { $0.id == s } }) else {
                throw Failure(message: "That set isn't in the running workout.")
            }
            let rest = store.training.restEndsAt, duration = store.training.restDuration
            store.training.toggleSet(exercise: e, set: s, at: store.clock.now)
            let after = store.training.active
            return Applied(summary: "Set updated", canUndo: { [store] in store.training.active == after }) { [store] in
                store.training.active = w
                restoreRest(rest, duration: duration)
            }
        case .saveCheckIn(let scores, let note):
            guard scores.allSatisfy({ (1...5).contains($0.value) }) else { throw Failure(message: "Check-in scores must be from 1 to 5.") }
            let day = store.todayKey
            let before = (store.care.draft, store.care.checkIns)
            store.care.addToDraft(scores, day: day, at: store.clock.now)
            if let note { store.care.draft?.note = note }
            store.care.draft?.scores.sort { CheckKind.allCases.firstIndex(of: $0.kind)! < CheckKind.allCases.firstIndex(of: $1.kind)! }
            store.care.saveDraft()
            let saved = store.care.checkIn(on: day)
            let writes: [LiveWrite] = store.usesLiveData ? saved.map { [.checkIn($0, before: before.1.first { $0.day == day })] } ?? [] : []
            return Applied(summary: "Tonight's check-in saved", writes: writes,
                           canUndo: { [store] in store.care.draft == nil && store.care.checkIn(on: day)?.scores == saved?.scores && store.care.checkIn(on: day)?.note == saved?.note }) { [store] in
                store.care.draft = before.0
                store.care.checkIns.removeAll { $0.day == day }
                for (i, entry) in before.1.enumerated() where entry.day == day { store.care.checkIns.insert(entry, at: min(i, store.care.checkIns.count)) }
            }
        case .journal(let text):
            let e = store.care.addJournal(text, at: store.clock.now)
            return Applied(summary: "Added to your journal", writes: store.usesLiveData ? [.journal(e)] : [], canUndo: { [store] in store.care.journal.contains { $0.id == e.id && $0.text == e.text } }) { [store] in store.care.removeJournal(e.id) }
        case .pinChart(let c):
            setPinned(c, true)
            return Applied(summary: "Pinned to Eden") { setPinned(c, false) }
        case .unpinChart(let c):
            setPinned(c, false)
            return Applied(summary: "Unpinned") { setPinned(c, true) }
        }
    }

    // MARK: Workouts

    func startWorkout(_ routine: String, at time: Date? = nil) throws -> Applied {
        guard store.training.active == nil else { throw Failure(message: "A workout is already running.") }
        guard let r = store.training.routines.first(where: { $0.name == routine }) ?? (routine.isEmpty ? store.training.nextRoutine : nil) else {
            throw Failure(message: "\(routine) isn't one of your routines.")
        }
        store.training.start(r, at: time ?? store.clock.now)
        return Applied(summary: "\(r.name) started") { [store] in store.training.discard() }
    }

    func finishWorkout() throws -> Applied {
        guard let w = store.training.active else { throw Failure(message: "No workout is running.") }
        guard w.doneSets > 0 else { throw Failure(message: "No sets are done yet, so there's nothing to save.") }
        let history = store.training.history
        store.training.finish(at: store.clock.now)
        let writes: [LiveWrite] = store.usesLiveData ? store.training.history.first(where: { $0.id == w.id }).map { [.workout($0)] } ?? [] : []
        return Applied(summary: "\(w.name) saved · \(w.doneSets) sets", writes: writes) { [store] in store.training.history = history; store.training.active = w }
    }

    // MARK: Logs

    private func log(_ l: LogPayload, weightDate: Date? = nil, isStartingWeight: Bool = false) throws -> Applied {
        let now = store.clock.now
        let day = Clock.key(now)
        var undos: [() -> Void] = []
        var parts: [String] = []
        var checks: [() -> Bool] = []
        var writes: [LiveWrite] = []
        var foodEntry: FoodEntry?
        var loggedSets: [(exercise: String, setNumber: Int)] = []
        guard l.supplements.allSatisfy({ store.care.supplement($0.supplementID) != nil }) else {
            throw Failure(message: "That supplement is no longer in your plan.")
        }
        guard l.sets.allSatisfy({ $0.reps > 0 && $0.reps <= 1000 && ($0.weight == nil || ($0.weight!.isFinite && $0.weight! >= 0)) }),
              l.weight == nil || (l.weight!.isFinite && l.weight! > 0),
              l.foods.allSatisfy({ $0.qty.isFinite && $0.qty > 0 }) else {
            throw Failure(message: "Check the amounts before saving.")
        }
        if store.usesLiveData, let weight = l.weight, !(50...700).contains(weight) {
            throw Failure(message: "Weigh-ins must be from \(store.weightUnit.show(50)) to \(store.weightUnit.show(700)).")
        }
        if !l.sets.isEmpty, let w = store.training.active, w.exercises.isEmpty, l.sets.first?.exercise == nil {
            throw Failure(message: "Add an exercise before logging a set.")
        }
        if !l.foods.isEmpty {
            let items = l.foods.map { var i = $0; i.id = UUID(); return i }
            let entry = FoodEntry(day: day, meal: l.meal, time: now, items: items, heard: l.heard, title: l.usualName)
            store.food.add(entry)
            foodEntry = entry
            if store.usesLiveData { writes.append(.food(entry)) }
            let key = items.trustKey
            let approvalBefore = store.food.trust[key]
            if l.recordApproval != false { store.food.recordApproval(key) }
            checks.append { [store] in store.food.entries.contains { $0.id == entry.id && $0.items == entry.items && $0.meal == entry.meal } }
            undos.append { [store] in
                store.food.remove(entry.id)
                if l.recordApproval != false {
                    store.food.undoApproval(key)
                    if approvalBefore == nil, store.food.trust[key] == 0 { store.food.trust[key] = nil }
                }
            }
            parts.append("Saved to \(l.meal.title)")
        }
        if !l.sets.isEmpty {
            if store.training.active != nil {
                var placed: [TrainingModel.SetUndo] = []
                for s in l.sets {
                    if let r = store.training.logSet(weight: s.weight, reps: s.reps, exercise: s.exercise, at: now) { placed.append(r.undo); loggedSets.append((r.exercise, r.setNumber)) }
                }
                let expected = placed.compactMap { u -> (TrainingModel.SetUndo, WorkoutSet)? in
                    guard let set = store.training.active?.exercises.first(where: { $0.id == u.exerciseID })?.sets.first(where: { $0.id == u.setID }) else { return nil }
                    return (u, set)
                }
                checks.append { [store] in expected.allSatisfy { u, set in
                    store.training.active?.id == u.workoutID && store.training.active?.exercises.first(where: { $0.id == u.exerciseID })?.sets.first(where: { $0.id == u.setID }) == set
                } }
                undos.append { [store] in for u in placed.reversed() { store.training.undoSet(u) } }
                parts.append(placed.count == 1 ? "Set logged" : "\(placed.count) sets logged")
            } else {
                let before = store.training.history.first { $0.name == TrainingModel.looseName && Clock.key($0.start) == day }
                for s in l.sets { store.training.logLooseSet(weight: s.weight, reps: s.reps, exercise: s.exercise, at: now) }
                let id = store.training.history.first { $0.name == TrainingModel.looseName && Clock.key($0.start) == day }?.id
                if store.usesLiveData, let id, let saved = store.training.history.first(where: { $0.id == id }) {
                    writes.append(.workout(saved, before: before))
                }
                let after = store.training.history.first { $0.id == id }
                checks.append { [store] in store.training.history.first { $0.id == id }?.exercises == after?.exercises }
                undos.append { [store] in
                    guard let id else { return }
                    if let before, let i = store.training.history.firstIndex(where: { $0.id == id }) { store.training.history[i] = before }
                    else { store.training.history.removeAll { $0.id == id } }
                }
                parts.append(l.sets.count == 1 ? "Set logged on its own" : "\(l.sets.count) sets logged on their own")
            }
        }
        if !l.supplements.isEmpty {
            let missing = l.supplements.filter { store.care.supplement($0.supplementID) == nil }
            if !missing.isEmpty, missing.count == l.supplements.count, l.foods.isEmpty, l.sets.isEmpty, l.weight == nil {
                throw Failure(message: "That supplement is no longer in your plan.")
            }
            let doses = l.supplements.filter { store.care.supplement($0.supplementID) != nil }
                .map { store.care.logDose($0.supplementID, dose: $0.dose, day: day, at: now) }
            if store.usesLiveData { writes += doses.map { .dose($0) } }
            checks.append { [store] in doses.allSatisfy { dose in store.care.doses.contains { $0.id == dose.id && $0.dose == dose.dose } } }
            undos.append { [store] in doses.forEach { store.care.removeDose($0.id) } }
            parts.append(doses.count == 1 ? "\(store.care.supplement(doses[0].supplementID)?.name ?? "Supplement") taken" : "\(doses.count) supplements taken")
        }
        if !l.feelings.isEmpty {
            let before = store.care.draft
            store.care.addToDraft(l.feelings, day: day, at: now)
            let after = store.care.draft
            checks.append { [store] in store.care.draft == after }
            undos.append { [store] in store.care.draft = before }
            parts.append("Added to tonight's check-in")
        }
        if let w = l.weight {
            let previousStart = store.body.startingWeighInID
            let wi = store.body.addWeighIn(w, at: weightDate ?? now)
            if isStartingWeight { store.body.startingWeighInID = wi.id }
            if store.usesLiveData { writes.append(.weighIn(wi)) }
            checks.append { [store] in
                if isStartingWeight, store.body.startingWeighInID != wi.id { return false }
                if !store.usesLiveData { return store.body.weighIns.contains(wi) }
                return store.body.weighIns.contains {
                    ($0.id == wi.id || $0.requestID == "life-weigh-" + wi.id.uuidString.lowercased()) && $0.weight == wi.weight
                }
            }
            undos.append { [store] in
                store.body.removeWeighIn(wi.id)
                if isStartingWeight { store.body.startingWeighInID = previousStart }
            }
            parts.append(isStartingWeight ? "Starting weight set to \(store.weightUnit.show(w))" : "Weighed \(store.weightUnit.show(w))")
        }
        guard !undos.isEmpty else { throw Failure(message: "Nothing to log.") }
        return Applied(summary: parts.joined(separator: " · "), writes: writes, foodEntry: foodEntry, loggedSets: loggedSets, canUndo: { checks.allSatisfy { $0() } }) { undos.reversed().forEach { $0() } }
    }

    // MARK: Supplements

    private func supplement(_ c: SupplementChange) throws -> Applied {
        let before = store.care.supplements
        let writes = store.usesLiveData ? try liveSupplement(c) : []
        switch c.action {
        case .add:
            // Live: a product from his inventory is already listed (so it can be logged) but isn't in My Plan yet.
            if store.usesLiveData, let i = before.firstIndex(where: { $0.name.lowercased() == c.name.lowercased() }),
               before[i].serverID == nil, before[i].requestID == nil {
                store.care.supplements[i].dose = c.dose
                store.care.supplements[i].timing = c.timing
                if let write = writes.first { store.care.supplements[i].requestID = write.requestID }
                return Applied(summary: "\(c.name) added to your plan", writes: writes) { [store] in store.care.supplements = before }
            }
            guard !before.contains(where: { $0.name.lowercased() == c.name.lowercased() }) else { throw Failure(message: "\(c.name) is already in your plan.") }
            var id = c.name.lowercased().filter { $0.isLetter || $0.isNumber }
            if id.isEmpty { id = "supplement" }
            while before.contains(where: { $0.id == id }) { id += "2" }
            if let write = writes.first, case .record(_, let p) = write.content { id = p["product_id"].string }
            store.care.supplements.append(Supplement(id: id, name: c.name, dose: c.dose, timing: c.timing, aliases: [c.name.lowercased()]))
        case .change_dose, .change_time:
            guard let i = before.firstIndex(where: { $0.id == c.supplementID }) else { throw Failure(message: "\(c.name) is no longer in your plan.") }
            store.care.supplements[i].dose = c.dose
            store.care.supplements[i].timing = c.timing
        case .remove:
            guard let gone = before.first(where: { $0.id == c.supplementID }) else { throw Failure(message: "\(c.name) is already gone.") }
            store.care.supplements.removeAll { $0.id == c.supplementID }
            // The same plan item is a row on his plan checklist: take it off there too, so one removal is enough.
            let care = store.care
            let planBefore = (care.commandments, care.planItemIDs, care.done)
            let rows = care.commandments.indices.filter { i in
                (gone.serverID != nil && care.planItemIDs.indices.contains(i) && care.planItemIDs[i] == gone.serverID)
                    || care.commandments[i].caseInsensitiveCompare(gone.name) == .orderedSame
            }
            if !rows.isEmpty {
                care.removePlanRows(Set(rows))
                return Applied(summary: "\(c.name) removed", writes: writes) { [store] in
                    store.care.supplements = before
                    (store.care.commandments, store.care.planItemIDs, store.care.done) = planBefore
                }
            }
        }
        let summary: String = switch c.action {
        case .add: "\(c.name) added"
        case .change_dose: "\(c.name) is now \(c.dose)"
        case .change_time: "\(c.name) moved to \(c.timing.lowercased())"
        case .remove: "\(c.name) removed"
        }
        if let write = writes.first, let i = store.care.supplements.firstIndex(where: { $0.id == (c.supplementID ?? store.care.supplements.last?.id) }) {
            store.care.supplements[i].requestID = write.requestID
        }
        return Applied(summary: summary, writes: writes) { [store] in store.care.supplements = before }
    }

    // MARK: Plan

    private func plan(_ c: PlanChange) throws -> Applied {
        let care = store.care
        if c.action != .add, let i = c.index, care.planItemIDs.indices.contains(i), let id = care.planItemIDs[i], let existing = care.goal(id) {
            guard existing.title == c.oldText else { throw Failure(message: "That plan item changed since this card was made.") }
            var updated = existing
            if c.action == .edit {
                guard let title = c.newText else { throw Failure(message: "Give the goal a title.") }
                updated.title = title
                if updated.kind == .doIt { updated.backing = c.backing }
            }
            return try goal(.init(action: c.action == .remove ? .remove : .edit, goal: updated, previous: existing))
        }
        let beforeItems = care.commandments
        let beforeDone = care.done
        let beforeIDs = care.planItemIDs
        let writes = store.usesLiveData ? try livePlan(c) : []
        switch c.action {
        case .add:
            guard let t = c.newText else { throw Failure(message: "No wording for the new item.") }
            care.commandments.append(t)
            if store.usesLiveData { care.planItemIDs.append(writes.first.map { "pending:" + $0.requestID }) }
            setBacking(t, c.backing)
            return Applied(summary: "Added to your plan", writes: writes) { [store] in
                store.care.commandments = beforeItems; store.care.done = beforeDone
                if store.usesLiveData { store.care.planItemIDs = beforeIDs }; setBacking(t, nil)
            }
        case .edit:
            guard let i = c.index, beforeItems.indices.contains(i), beforeItems[i] == c.oldText, let t = c.newText else {
                throw Failure(message: "That plan item changed since this card was made.")
            }
            care.commandments[i] = t
            setBacking(t, c.backing)
            return Applied(summary: "Plan item \(i + 1) reworded", writes: writes) { [store] in
                store.care.commandments = beforeItems; store.care.done = beforeDone
                if store.usesLiveData { store.care.planItemIDs = beforeIDs }; setBacking(t, nil)
            }
        case .remove:
            guard let i = c.index, beforeItems.indices.contains(i), beforeItems[i] == c.oldText else {
                throw Failure(message: "That plan item changed since this card was made.")
            }
            care.commandments.remove(at: i)
            if store.usesLiveData, care.planItemIDs.indices.contains(i) { care.planItemIDs.remove(at: i) }
            // Ticks are stored by index: shift the later ones down so history stays with the right item.
            care.done = beforeDone.mapValues { set in Set(set.compactMap { $0 == i ? nil : ($0 > i ? $0 - 1 : $0) }) }
            return Applied(summary: "Removed from your plan", writes: writes) { [store] in
                store.care.commandments = beforeItems; store.care.done = beforeDone
                if store.usesLiveData { store.care.planItemIDs = beforeIDs }
            }
        }
    }

    // MARK: Targets

    private func target(_ c: TargetsChange) throws -> Applied {
        guard store.food.targets == c.old else { throw Failure(message: "Your targets changed. Reopen the editor.") }
        // Real targets go to the server, which enforces these limits; Life A's sample data stays lenient.
        if store.usesLiveData { try DayTargets(c.new).validate(); try c.new.schedule?.validate() }
        let writes = store.usesLiveData ? [try liveTargets(c.new, reason: "Changed in Eden")] : []
        let undo = applyTargets(c.new)
        var parts: [String] = []
        if c.new.kcal != c.old.kcal { parts.append("\(Fmt.n(c.new.kcal)) kcal") }
        if c.new.protein != c.old.protein { parts.append("\(Fmt.n(c.new.protein)) g protein") }
        if c.new.proteinFloor != c.old.proteinFloor { parts.append("\(Fmt.n(c.new.proteinFloor)) g floor") }
        if c.new.schedule != c.old.schedule { parts.append(c.new.schedule?.mode.title ?? "Same every day") }
        return Applied(summary: "Targets now " + parts.joined(separator: ", "), writes: writes, undo: undo)
    }

    private func specifiedTargets(_ targets: FoodModel.Targets) -> FoodModel.Targets {
        var targets = targets
        if targets.carbs != store.food.targets.carbs { targets.carbsSpecified = nil }
        if targets.fat != store.food.targets.fat { targets.fatSpecified = nil }
        return targets
    }

    private func liveTargets(_ targets: FoodModel.Targets, reason: String) throws -> LiveWrite {
        let targets = specifiedTargets(targets)
        let values: [(Double, ClosedRange<Double>)] = [(targets.kcal, 800...6000), (targets.protein, 0...500),
            (targets.proteinFloor, 0...500), (targets.carbs, 0...1000), (targets.fat, 0...1000)]
        guard values.allSatisfy({ $0.0.isFinite && $0.1.contains($0.0) }), targets.proteinFloor <= targets.protein else {
            throw Failure(message: "Targets need 800–6000 kcal, 0–500 g protein and floor, and 0–1000 g carbs and fat. The floor cannot exceed protein.")
        }
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.count <= 300 else {
            throw Failure(message: "Give a target change reason of 1–300 characters.")
        }
        var payload: [String: JSONValue] = [
            "effective_date": .string(JSONValue.personDay(store.clock.now)), "kcal": .number(targets.kcal),
            "protein_g": .number(targets.protein), "protein_floor_g": .number(targets.proteinFloor), "reason": .string(reason)]
        try targets.schedule?.validate()
        payload["schedule"] = targets.schedule?.json ?? .null
        if targets.carbsSpecified != false { payload["carbs_g"] = .number(targets.carbs) }
        if targets.fatSpecified != false { payload["fat_g"] = .number(targets.fat) }
        return LiveWrite(target: "targets", content: .record(resource: "targets", payload: .object(payload)),
            targetsBefore: store.food.targets, targetsSourceBefore: store.food.targetsSource, targetsDateBefore: store.food.effectiveDate)
    }

    private func applyTargets(_ targets: FoodModel.Targets) -> () -> Void {
        let source = store.food.targetsSource, date = store.food.effectiveDate
        let day = store.usesLiveData ? JSONValue.personDay(store.clock.now) : store.todayKey
        let undo = store.food.applyTargets(store.usesLiveData ? specifiedTargets(targets) : targets, from: day)
        if store.usesLiveData { store.food.targetsSource = "app"; store.food.effectiveDate = day }
        return { [store] in
            undo()
            if store.usesLiveData { store.food.targetsSource = source; store.food.effectiveDate = date }
        }
    }

    // MARK: Workout

    private func workout(_ c: WorkoutChange) throws -> Applied {
        let tr = store.training
        switch c.action {
        case .start:
            return try startWorkout(c.routine, at: c.startTime)
        case .finish:
            return try finishWorkout()
        case .discard:
            guard let before = tr.active else { throw Failure(message: "No workout is running.") }
            tr.discard()
            return Applied(summary: "\(before.name) discarded") { [store] in store.training.active = before }
        case .move_to_tomorrow:
            guard tr.active == nil else { throw Failure(message: "A workout is running now.") }
            let key = store.todayKey
            let before = store.body.plan.movedWorkout[key]
            store.body.plan.movedWorkout[key] = c.routine
            return Applied(summary: "\(c.routine) moved to tomorrow") { [store] in store.body.plan.movedWorkout[key] = before }
        case .lighter:
            let before = tr.active
            if c.deferStart == true, tr.active == nil {
                guard tr.routines.contains(where: { $0.name == c.routine }), (5...30).contains(c.percent) else {
                    throw Failure(message: "That routine or lighter amount is no longer available.")
                }
                let previous = tr.plannedLightening
                let planned = TrainingModel.PlannedLightening(day: store.todayKey, routine: c.routine, percent: c.percent)
                tr.plannedLightening = planned
                return Applied(summary: "\(c.routine) planned \(c.percent)% lighter today",
                               canUndo: { [store] in store.training.plannedLightening == planned }) { [store] in
                    store.training.plannedLightening = previous
                }
            }
            if var w = tr.active {
                for ei in w.exercises.indices {
                    for si in w.exercises[ei].sets.indices where !w.exercises[ei].sets[si].done && !w.exercises[ei].sets[si].warmup {
                        if let lb = w.exercises[ei].sets[si].weight { w.exercises[ei].sets[si].weight = ToolRunner.lighter(lb, c.percent) }
                    }
                }
                tr.active = w
                return Applied(summary: "Remaining sets \(c.percent)% lighter") { [store] in store.training.active = before }
            }
            guard let r = tr.routines.first(where: { $0.name == c.routine }) else { throw Failure(message: "\(c.routine) isn't a routine any more.") }
            tr.start(r, at: store.clock.now)
            if var w = tr.active {
                for ei in w.exercises.indices {
                    for si in w.exercises[ei].sets.indices where !w.exercises[ei].sets[si].warmup {
                        if let lb = w.exercises[ei].sets[si].weight { w.exercises[ei].sets[si].weight = ToolRunner.lighter(lb, c.percent) }
                    }
                }
                tr.active = w
            }
            return Applied(summary: "\(r.name) started \(c.percent)% lighter") { [store] in store.training.discard() }
        }
    }
}

extension ActionRegistry {
    /// Screen actions use the same local apply / live write / activity / undo transaction as proposals.
    private func screenAction(_ action: AppAction) throws -> Applied {
        switch action {
        case .editFoodEntry(let id, let items, let meal, let title, let expectedItems):
            guard let before = store.food.entries.first(where: { $0.id == id }) else { throw Failure(message: "That meal is already gone.") }
            if let expectedItems {
                let sameItems = before.items.elementsEqual(expectedItems) { current, expected in
                    // Refresh can rebuild a capture with the same JSON fields in a different encoding order.
                    guard current.capture?.payload == expected.capture?.payload else { return false }
                    var current = current, expected = expected
                    current.capture = nil; expected.capture = nil
                    return current == expected
                }
                guard sameItems, before.meal == meal, before.title == title else {
                    throw Failure(message: "That meal changed. Read the diary and propose the correction again.")
                }
            }
            guard !items.isEmpty, items.allSatisfy({ $0.qty.isFinite && $0.qty > 0 }) else { throw Failure(message: "Check the portions before saving.") }
            var entry = before; entry.items = items; entry.meal = meal; entry.title = title
            store.food.update(entry)
            return Applied(summary: "Meal updated", writes: store.usesLiveData ? [liveFoodEdit(entry, before: before)] : [],
                           canUndo: { [store] in store.food.entries.contains { $0.id == id && $0.items == items && $0.meal == meal } }) { [store] in store.food.update(before) }
        case .saveMeal(let name, let items):
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !items.isEmpty, items.allSatisfy({ $0.qty.isFinite && $0.qty > 0 }) else { throw Failure(message: "Name the meal and add a food first.") }
            let before = store.food.savedMeals
            let saved = store.food.saveMeal(name: name, items: items)
            return Applied(summary: "Saved “\(name)”", canUndo: { [store] in store.food.savedMeals.contains(saved) }) { [store] in
                store.food.removeSavedMeal(saved.id)
                for (i, meal) in before.enumerated() where meal.key == saved.key {
                    store.food.savedMeals.insert(meal, at: min(i, store.food.savedMeals.count))
                }
            }
        case .removeSavedMeal(let id):
            guard let i = store.food.savedMeals.firstIndex(where: { $0.id == id }) else { throw Failure(message: "That saved meal is already gone.") }
            let before = store.food.savedMeals[i]
            store.food.removeSavedMeal(id)
            return Applied(summary: "Saved meal removed", canUndo: { [store] in !store.food.savedMeals.contains { $0.key == before.key } }) { [store] in
                store.food.savedMeals.insert(before, at: min(i, store.food.savedMeals.count))
            }
        case .addSet(let exercise):
            return try editWorkout(exercise: exercise) { store.training.addSet(exercise: exercise) }
        case .removeSet(let exercise, let set):
            return try editWorkout(exercise: exercise, set: set) { store.training.removeSet(exercise: exercise, set: set) }
        case .editSet(let exercise, let set, let weight, let changeWeight, let reps):
            guard weight == nil || (weight!.isFinite && weight! >= 0), reps == nil || (1...1000).contains(reps!) else { throw Failure(message: "Check the weight and reps.") }
            return try editWorkout(exercise: exercise, set: set) {
                store.training.updateSet(exercise: exercise, set: set, weight: changeWeight ? .some(weight) : nil, reps: reps)
            }
        case .addExercise(let name, let note):
            guard let workout = store.training.active else { throw Failure(message: "No workout is running.") }
            guard !name.isEmpty, !workout.exercises.contains(where: { $0.name == name }) else { throw Failure(message: "That exercise is already in the workout.") }
            return try editWorkout { store.training.addExercise(name: name, note: note) }
        case .logDose(let id, let dose):
            return try log(LogPayload(heard: "", meal: Meal.at(store.now), supplements: [.init(supplementID: id, dose: dose)]))
        case .removeDose(let id):
            guard let i = store.care.doses.firstIndex(where: { $0.id == id }) else { throw Failure(message: "That dose is already gone.") }
            let dose = store.care.doses[i]
            store.care.removeDose(id)
            return Applied(summary: "Dose removed", writes: store.usesLiveData ? [liveDoseRemoval(dose)] : [],
                           canUndo: { [store] in !store.care.doses.contains { $0.id == id } }) { [store] in
                store.care.doses.insert(dose, at: min(i, store.care.doses.count))
            }
        case .removeJournal(let id):
            guard let i = store.care.journal.firstIndex(where: { $0.id == id }) else { throw Failure(message: "That journal entry is already gone.") }
            let entry = store.care.journal[i]
            store.care.removeJournal(id)
            return Applied(summary: "Journal entry removed", writes: store.usesLiveData ? [liveJournalRemoval(entry)] : [],
                           canUndo: { [store] in !store.care.journal.contains { $0.id == id } }) { [store] in
                store.care.journal.insert(entry, at: min(i, store.care.journal.count))
            }
        case .weighIn(let weight):
            return try log(LogPayload(heard: "", meal: Meal.at(store.now), weight: weight))
        case .startingWeight(let weight, let date):
            let day = store.clock.calendar.startOfDay(for: date)
            guard day <= store.clock.day(0) else { throw Failure(message: "Choose today or an earlier date.") }
            let time = day == store.clock.day(0) ? store.now : day
            return try log(LogPayload(heard: "", meal: Meal.at(time), weight: weight), weightDate: time, isStartingWeight: true)
        case .removeWeighIn(let id):
            guard let i = store.body.weighIns.firstIndex(where: { $0.id == id }) else { throw Failure(message: "That weigh-in is already gone.") }
            let entry = store.body.weighIns[i]
            store.body.removeWeighIn(id)
            return Applied(summary: "Weigh-in removed", writes: store.usesLiveData && (entry.serverID != nil || entry.requestID != nil) ? [.weighIn(entry, removal: true)] : [], canUndo: { [store] in !store.body.weighIns.contains { $0.id == id } }) { [store] in store.body.weighIns.insert(entry, at: min(i, store.body.weighIns.count)) }
        case .checkInDraft(let scores, let note):
            guard scores.allSatisfy({ (1...5).contains($0.value) }) else { throw Failure(message: "Check-in scores must be from 1 to 5.") }
            let before = store.care.draft
            store.care.addToDraft(scores, day: store.todayKey, at: store.now)
            if let note { store.care.draft?.note = note }
            let after = store.care.draft
            return Applied(summary: "Check-in draft updated", canUndo: { [store] in store.care.draft == after }) { [store] in store.care.draft = before }
        case .eveningCheckIn(let scores, let journal, let ticks, let doses):
            guard ticks.allSatisfy({ store.care.commandments.indices.contains($0) }),
                  doses.allSatisfy({ store.care.supplement($0.supplementID) != nil }),
                  scores.allSatisfy({ (1...5).contains($0.value) }) else { throw Failure(message: "Your plan changed. Review the check-in again.") }
            // Apply as one transaction, with a single activity entry and one server undo for all parts.
            var parts: [Applied] = []
            do {
                parts.append(try performLocal(.saveCheckIn(scores: scores, note: journal)))
                if !journal.isEmpty { parts.append(try performLocal(.journal(journal))) }
                for i in ticks where !store.care.isDone(i, on: store.todayKey) { parts.append(try performLocal(.tickPlan(index: i, on: true))) }
                for dose in doses where store.care.taken(dose.supplementID, on: store.todayKey) == nil {
                    parts.append(try screenAction(.logDose(supplementID: dose.supplementID, dose: dose.dose)))
                }
            } catch { parts.reversed().forEach { $0.undo() }; throw error }
            return Applied(summary: "Check-in saved", writes: parts.flatMap(\.writes), canUndo: { parts.allSatisfy { $0.canUndo() } }) {
                parts.reversed().forEach { $0.undo() }
            }
        case .weeklyCheckIn(let record, let targets):
            guard record.day == store.todayKey, store.food.weeklyCheckIns[record.day] == nil else { throw Failure(message: "That weekly check-in has already changed.") }
            guard record.oldKcal == store.food.targets.kcal else { throw Failure(message: "Your targets changed. Review the weekly check-in again.") }
            if let targets {
                guard [targets.kcal, targets.protein, targets.proteinFloor, targets.carbs, targets.fat].allSatisfy({ $0.isFinite && $0 >= 0 }) else {
                    throw Failure(message: "Check the new targets before saving.")
                }
            }
            if store.usesLiveData, targets != nil, !record.accepted {
                throw Failure(message: "Approve the new targets before saving them.")
            }
            let writes = try store.usesLiveData ? targets.map { [try liveTargets($0, reason: record.reason ?? "Weekly check-in in Eden")] } ?? [] : []
            let revert = targets.map { applyTargets($0) }
            store.food.weeklyCheckIns[record.day] = record.accepted ? "accepted" : "kept"
            store.food.checkInRecords.append(record)
            return Applied(summary: record.accepted ? "Targets updated" : "Targets kept", writes: writes) { [store] in
                revert?()
                store.food.weeklyCheckIns[record.day] = nil
                store.food.checkInRecords.removeAll { $0.id == record.id }
            }
        case .adjustment(let kind, let decision):
            guard ["moveWorkout", "earlierLightsOut"].contains(kind), ["approve", "decline", "clear"].contains(decision) else { throw Failure(message: "That adjustment isn't available.") }
            let day = store.todayKey, before = store.body.plan
            switch decision {
            case "approve":
                if kind == "moveWorkout" { store.body.plan.movedWorkout[day] = store.training.nextRoutine?.name ?? "Workout" }
                else { store.body.plan.lightsOutEarlier[day] = 15 }
                store.body.plan.declined[day] = nil
            case "decline": store.body.plan.declined[day] = kind
            default:
                if kind == "moveWorkout" { store.body.plan.movedWorkout[day] = nil }
                else { store.body.plan.lightsOutEarlier[day] = nil }
                if store.body.plan.declined[day] == kind { store.body.plan.declined[day] = nil }
            }
            let after = store.body.plan
            return Applied(summary: "Plan adjustment \(decision == "approve" ? "saved" : decision == "decline" ? "declined" : "cleared")",
                           canUndo: { [store] in store.body.plan == after }) { [store] in store.body.plan = before }
        case .restartRest(let exercise):
            guard store.training.active?.exercises.contains(where: { $0.name == exercise }) == true else { throw Failure(message: "That exercise isn't in the running workout.") }
            let end = store.training.restEndsAt, duration = store.training.restDuration
            store.training.startRest(for: exercise)
            let after = store.training.restEndsAt
            return Applied(summary: "Rest restarted", canUndo: { [store] in store.training.restEndsAt == after }) { restoreRest(end, duration: duration) }
        case .resetSampleData:
            guard !store.usesLiveData else { throw Failure(message: "Sample reset isn't available for live data.") }
            let before = store.snapshot
            store.resetSampleData()
            let after = modelState()
            return Applied(summary: "Sample data reset", canUndo: { modelState() == after }) { [store] in
                store.food.load(before.food); store.training.load(before.training)
                store.care.load(before.care); store.body.load(before.body)
                store.groceries = before.groceries ?? GroceryModel()
                restoreRest(before.training.restEndsAt, duration: before.training.restDuration)
            }
        default: throw Failure(message: "That action isn't available here.")
        }
    }

    private func editWorkout(exercise: UUID? = nil, set: UUID? = nil, change: () -> Void) throws -> Applied {
        guard let before = store.training.active else { throw Failure(message: "No workout is running.") }
        if let exercise {
            guard let e = before.exercises.first(where: { $0.id == exercise }), set == nil || e.sets.contains(where: { $0.id == set }) else {
                throw Failure(message: "That set or exercise isn't in the running workout.")
            }
        }
        change()
        let after = store.training.active
        // Running workouts are device drafts. The finish action sends the completed workout.
        return Applied(summary: "Workout updated", canUndo: { [store] in store.training.active == after }) { [store] in store.training.active = before }
    }

    // Server receipt metadata may change after apply; it does not make a local undo stale.
    private func workoutContent(_ workouts: [Workout]) -> [Workout] {
        workouts.map { var w = $0; w.serverID = nil; w.revision = nil; w.requestID = nil; return w }
    }

    private func supplementContent(_ supplements: [Supplement]) -> [Supplement] {
        supplements.map { var s = $0; s.serverID = nil; s.revision = nil; s.requestID = nil; return s }
    }

    private func modelState() -> Data? {
        // Stable serialization for reset's conservative undo guard; activity and UI are not model data.
        let encoder = JSONEncoder.proto
        encoder.outputFormatting = .sortedKeys
        let snapshot = AppStore.Snapshot(food: store.food.data, training: store.training.data, care: store.care.data, body: store.body.data, groceries: store.groceries)
        return try? encoder.encode(snapshot)
    }

    private func restoreRest(_ end: Date?, duration: TimeInterval) {
        store.training.restoreRest(end, duration: duration)
    }
}
