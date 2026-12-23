import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct RegistryCoverageTests {
    private func store() -> AppStore { AppStore(usesLiveData: false, persists: false) }

    @Test func mealEditAndUndoPreserveIdentityAndOriginalValues() throws {
        let s = store()
        let actions = ActionRegistry(store: s)
        let before = try #require(s.food.entries.first)
        var items = before.items
        items[0] = items[0].with(qty: items[0].qty + 1)
        let applied = try actions.perform(.editFoodEntry(id: before.id, items: items, meal: .dinner, title: nil))
        let edited = try #require(s.food.entries.first { $0.id == before.id })
        #expect(edited.items == items && edited.meal == .dinner)
        #expect(edited.time == before.time && edited.day == before.day)
        applied.undo()
        #expect(s.food.entries.first { $0.id == before.id } == before)
        #expect(s.activity.entries.first?.undone == true)
        #expect(throws: ActionRegistry.Failure.self) { try actions.perform(.editFoodEntry(id: UUID(), items: items, meal: .lunch, title: nil)) }
    }

    @Test func saveMealUndoRestoresReplacedSavedMeal() throws {
        let s = store(), actions: ActionRegistry
        actions = ActionRegistry(store: s)
        let before = s.food.savedMeals
        let meal = try #require(before.first)
        let applied = try actions.perform(.saveMeal(name: "Renamed usual", items: meal.items))
        #expect(s.food.savedMeals.first { $0.key == meal.key }?.name == "Renamed usual")
        applied.undo()
        #expect(s.food.savedMeals == before)
        applied.undo()
        #expect(s.food.savedMeals == before)
    }

    @Test func setEditAndUndoRestoreBodyweightAndReps() throws {
        let s = store(), actions: ActionRegistry
        actions = ActionRegistry(store: s)
        _ = try actions.perform(.workout(.init(action: .start, routine: "", percent: 0)))
        let before = try #require(s.training.active)
        let exercise = try #require(before.exercises.first), set = try #require(exercise.sets.first)
        let applied = try actions.perform(.editSet(exercise: exercise.id, set: set.id, weight: nil, changeWeight: true, reps: 12))
        let edited = try #require(s.training.active?.exercises.first?.sets.first)
        #expect(edited.weight == nil && edited.reps == 12)
        applied.undo()
        #expect(s.training.active == before)
        #expect(throws: ActionRegistry.Failure.self) { try actions.perform(.editSet(exercise: exercise.id, set: UUID(), weight: 20, changeWeight: true, reps: nil)) }
    }

    @Test func activitySharesOneShotUndoAndPersistsWithoutHandles() throws {
        let s = store(), actions: ActionRegistry
        actions = ActionRegistry(store: s)
        let before = s.body.weighIns
        let applied = try actions.perform(.weighIn(178.4), source: .fastPath)
        let entry = try #require(s.activity.entries.first)
        #expect(entry.source == .fastPath && !entry.undone)
        #expect(abs(entry.time.timeIntervalSince(s.clock.now)) < 1)
        #expect(s.activity.canUndo(entry.id))
        let decoded = try JSONDecoder.proto.decode(AppStore.Snapshot.self, from: JSONEncoder.proto.encode(s.snapshot))
        let restored = ActivityModel()
        restored.load(try #require(decoded.activity))
        #expect(restored.entries.first?.id == entry.id)
        #expect(!restored.canUndo(entry.id) && !restored.undo(entry.id))
        #expect(s.activity.undo(entry.id))
        #expect(s.body.weighIns == before)
        applied.undo()
        #expect(s.body.weighIns == before && s.activity.entries.first?.undone == true)
        _ = try ProposalApplier(store: s).apply(Proposal(kind: .journal, title: "Journal", payload: .journal("Today")))
        #expect(s.activity.entries.first?.source == .coach)
    }

    @Test func activityCapsAndOldSnapshotsDecode() throws {
        let s = store(), actions: ActionRegistry
        actions = ActionRegistry(store: s)
        let first = try actions.perform(.journal("First"))
        let oldestID = try #require(s.activity.entries.first?.id)
        for i in 0..<200 { _ = try actions.perform(.journal("Entry \(i)")) }
        #expect(s.activity.entries.count == 200)
        #expect(!s.activity.canUndo(oldestID))
        first.undo()
        #expect(s.care.journal.contains { $0.text == "First" })
        var old = s.snapshot; old.activity = nil
        let decoded = try JSONDecoder.proto.decode(AppStore.Snapshot.self, from: JSONEncoder.proto.encode(old))
        #expect(decoded.activity == nil)
    }

    @Test func staleWorkoutUndoDoesNotOverwriteLaterEdit() throws {
        let s = store(), actions: ActionRegistry
        actions = ActionRegistry(store: s)
        _ = try actions.perform(.workout(.init(action: .start, routine: "", percent: 0)))
        let first = try actions.perform(.addExercise(name: "New lift", note: nil))
        let id = try #require(s.activity.entries.first?.id)
        _ = try actions.perform(.addExercise(name: "Another lift", note: nil))
        let after = s.training.active
        #expect(!s.activity.canUndo(id))
        first.undo()
        #expect(s.training.active == after)
    }

    @Test func liveEditsAndRemovalsCarryPreviousRecords() throws {
        let s = AppStore(usesLiveData: true, persists: false)
        let actions = ActionRegistry(store: s)
        let item = FoodItem(try #require(FoodLibrary.food("egg")), qty: 2)
        let logged = try actions.perform(.log(.init(heard: "2 eggs", meal: .breakfast, foods: [item])))
        let meal = try #require(logged.foodEntry)
        let edit = try actions.perform(.editFoodEntry(id: meal.id, items: [item.with(qty: 3)], meal: .lunch, title: nil))
        let write = try #require(edit.writes.first)
        #expect(write.resource == "intakes")
        if case .food(let previous) = write.previous { #expect(previous == meal) } else { Issue.record("Missing intake correction before-image") }
        edit.undo()
        #expect(s.food.entries.first == meal)
        s.care.supplements = [.init(id: "creatine", name: "Creatine", dose: "5 g", timing: "Morning", aliases: [])]
        _ = try actions.perform(.logDose(supplementID: "creatine", dose: nil))
        let dose = try #require(s.care.doses.last)
        let removal = try actions.perform(.removeDose(dose.id))
        #expect(removal.writes.first?.removal == true)
        removal.undo()
        #expect(s.care.doses.last == dose)
    }

    @Test func mixedCaptureUsesOneActivityAndRestoresAllParts() throws {
        let s = store()
        let food = s.food.entries, history = s.training.history
        s.capture.beginTyping()
        s.capture.submit("185 for 8 and 2 eggs")
        s.capture.logLooseSets()
        #expect(s.food.entries != food && s.training.history != history)
        #expect(s.activity.entries.count == 1 && s.capture.toast?.title == "Set logged on its own")
        s.capture.undoToast()
        #expect(s.food.entries == food && s.training.history == history)
        #expect(s.activity.entries.first?.undone == true)
    }
}
