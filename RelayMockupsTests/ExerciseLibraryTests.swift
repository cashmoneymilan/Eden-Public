import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct ExerciseLibraryTests {
    private let library = ExerciseLibrary.shared

    @Test func bundledDataAndEveryPrimaryMuscleHaveShapes() throws {
        #expect(library.loadError == nil)
        #expect(library.exercises.count == 876)
        #expect(Set(library.exercises.map(\.id)).count == 876)
        let shapes = Set((ExerciseMuscleMap.front + ExerciseMuscleMap.back).compactMap(\.muscle))
        for muscle in Set(library.exercises.flatMap(\.primaryMuscles)) {
            #expect(shapes.contains(try #require(ExerciseMuscles.shapes[muscle])))
        }
        #expect((ExerciseMuscleMap.front + ExerciseMuscleMap.back).allSatisfy { !$0.path.isEmpty })
    }

    @Test func browseFiltersAndAliasesUseActualDataset() throws {
        #expect(library.filter(muscle: "Chest", equipment: "Barbell").count == 9)
        #expect(library.filter(muscle: "Chest", equipment: "Barbell").allSatisfy {
            $0.primaryMuscles.contains("chest") && $0.equipment == "barbell" && !$0.isMobility
        })
        #expect(!library.filter().contains { $0.isMobility })
        #expect(!library.filter(muscle: "Mobility").isEmpty)
        #expect(library.filter(muscle: "Mobility").allSatisfy { $0.isMobility })
        #expect(library.match("Bench Press")?.id == "Barbell_Bench_Press_-_Medium_Grip")
        #expect(library.match("RDL")?.id == "Romanian_Deadlift")
        #expect(library.match("Back Squat")?.id == "Barbell_Squat")
        #expect(library.match("  ROMANIAN-deadlift ")?.id == "Romanian_Deadlift")
        #expect(library.filter(query: "RDL").contains { $0.id == "Romanian_Deadlift" })
        for target in ExerciseLibrary.aliases.values { #expect(library.match(target) != nil) }
        #expect(library.match("Milan's custom exercise") == nil)
    }

    @Test func swapsShareMusclesAndSortDoneBeforeFirst() throws {
        let bench = try #require(library.match("Bench Press"))
        let dumbbell = try #require(library.match("Dumbbell Bench Press"))
        let swaps = library.swaps(for: bench, differentEquipment: true, done: [dumbbell.id])
        #expect(swaps.first?.id == dumbbell.id)
        #expect(swaps.allSatisfy { $0.id != bench.id && $0.equipment != bench.equipment
            && !Set($0.primaryMuscles).isDisjoint(with: bench.primaryMuscles) })
        let onlyDumbbells = library.swaps(for: bench, filter: .dumbbells)
        #expect(!onlyDumbbells.isEmpty && onlyDumbbells.allSatisfy { $0.equipment == "dumbbell" })
        let noBench = library.swaps(for: bench, filter: .noBench)
        #expect(!noBench.isEmpty && noBench.allSatisfy { !$0.needsBench })
        #expect(!noBench.contains { $0.id == dumbbell.id })
    }

    @Test func cuesAreShortAndFallbackRemovesBoilerplate() throws {
        #expect(library.writtenCues.count >= 120)
        let ids = Set(library.exercises.map(\.id))
        for (id, cues) in library.writtenCues {
            #expect(ids.contains(id) && !cues.isEmpty && cues.count <= 3)
            #expect(cues.allSatisfy { $0.split(whereSeparator: { $0.isWhitespace }).count <= 14 })
        }
        for entry in library.exercises where ["barbell", "dumbbell", "cable", "machine"].contains(entry.equipment ?? "") && entry.mechanic == "compound" {
            #expect(library.writtenCues[entry.id] != nil)
        }
        let cues = ExerciseLibrary.deriveCues([
            "This will be your starting position. Keep your feet planted. Ignore this later sentence.",
            "Repeat for the recommended amount of repetitions.",
            "Keep your shoulders steady as you slowly move your arms outward while maintaining a soft bend in both elbows throughout the movement.",
            "This fourth step should not appear."
        ])
        #expect(cues.count == 2 && cues.first == "Keep your feet planted.")
        #expect(cues.last?.split(separator: " ").count == 18)
        #expect(cues.allSatisfy { !$0.contains("starting position") && !$0.contains("recommended") })
    }

    @Test func svgAbsoluteRelativeRepeatedCommandsAndShapes() throws {
        let absolute = try ExerciseSVGPath.parse("M10 10 L20 10 H30 V20 C30 30 20 30 10 20 Z")
        let relative = try ExerciseSVGPath.parse("m10 10 l10 0 h10 v10 c0 10 -10 10 -20 0 z")
        #expect(absolute == relative)
        #expect(try ExerciseSVGPath.parse("M1 2 4 6 8 2z") == ExerciseSVGPath.parse("M1 2L4 6L8 2Z"))
        let closed = try ExerciseSVGPath.parse("M10 10h10v10z m5 0h5")
        #expect(closed.currentPoint == CGPoint(x: 20, y: 10))
        #expect(try ExerciseSVGPath.parse("M1e1,-2.5h-3.5").currentPoint == CGPoint(x: 6.5, y: -2.5))
        #expect(throws: ExerciseSVGPath.ParseError.self) { try ExerciseSVGPath.parse("M10") }
        #expect(throws: ExerciseSVGPath.ParseError.self) { try ExerciseSVGPath.parse("M0 0Q1 2 3 4") }
        #expect(ExerciseMuscleMap.Part.ellipse(nil, 10, 20, 3, 4).path.boundingRect == CGRect(x: 7, y: 16, width: 6, height: 8))
        #expect(ExerciseMuscleMap.Part.rect(nil, 1, 2, 10, 20, 3).path.boundingRect == CGRect(x: 1, y: 2, width: 10, height: 20))
    }

    @Test func swapKeepsLoggedSetsAndRoutineAndUndoesExactly() throws {
        let store = AppStore(usesLiveData: true, persists: false, liveStore: nil)
        let routine = Routine(name: "Upper A", exercises: [.init(name: "Bench Press", sets: 3, reps: 8, weight: 185)])
        store.training.routines = [routine]
        let completed = WorkoutSet(weight: 185, reps: 8, done: true, loggedAt: store.now)
        let pending = WorkoutSet(weight: 185, reps: 8)
        let exercise = WorkoutExercise(name: "Bench Press", note: "Barbell", sets: [completed, pending])
        let original = Workout(name: "Upper A", start: store.now, exercises: [exercise])
        store.training.active = original
        store.training.setInputs[pending.id] = SetInput(weight: "190", reps: "9")
        let action = try store.chat.registry.perform(.swapExercise(exercise: exercise.id, replacement: "Dumbbell_Bench_Press"))
        let after = try #require(store.training.active)
        #expect(after.exercises.count == 2)
        #expect(after.exercises[0].name == "Bench Press" && after.exercises[0].sets == [completed])
        #expect(after.exercises[1].name == "Dumbbell Bench Press" && after.exercises[1].sets == [pending])
        #expect(store.training.routines == [routine] && store.training.history.isEmpty)
        #expect(store.training.setInputs[pending.id] == nil)
        action.undo()
        #expect(store.training.active == original)
        #expect(store.training.setInputs[pending.id]?.weight == "190")
        #expect(store.training.setInputs[pending.id]?.reps == "9")
        _ = try store.chat.registry.perform(.swapExercise(exercise: exercise.id, replacement: "Dumbbell_Bench_Press"))
        let swapped = try #require(store.training.active?.exercises.last)
        store.training.active?.exercises[1].sets[0].done = true
        store.training.finish(at: store.now)
        #expect(store.training.history.last?.exercises.map(\.name) == ["Bench Press", "Dumbbell Bench Press"])
        #expect(store.training.history.last?.exercises.last?.sets.first?.id == swapped.sets.first?.id)
    }

    @Test func swapRejectsStaleOrUnrelatedSelectionsAndDoesNotEraseLaterSets() throws {
        let store = AppStore(usesLiveData: true, persists: false, liveStore: nil)
        let exercise = WorkoutExercise(name: "Bench Press", sets: [.init(weight: 185, reps: 8)])
        store.training.active = Workout(name: "Upper", start: store.now, exercises: [exercise])
        #expect(throws: ActionRegistry.Failure.self) {
            try store.chat.registry.perform(.swapExercise(exercise: exercise.id, replacement: "Barbell_Squat"))
        }
        let change = try store.chat.registry.perform(.swapExercise(exercise: exercise.id, replacement: "Dumbbell_Bench_Press"))
        #expect(store.training.active?.exercises.count == 1)
        #expect(store.training.active?.exercises.first?.id == exercise.id)
        store.training.addSet(exercise: exercise.id)
        let after = store.training.active
        #expect(!change.canUndo())
        change.undo()
        #expect(store.training.active == after)
    }

    @Test func addToRoutineAndPersonalStatsRespectAliasesAndUnknownNames() throws {
        let store = AppStore(usesLiveData: true, persists: false, liveStore: nil)
        let routine = Routine(name: "Upper", exercises: [])
        store.training.routines = [routine]
        let date = store.now.addingTimeInterval(-86400)
        store.training.history = [.init(name: "Upper", start: date, end: date.addingTimeInterval(600), exercises: [
            .init(name: "Bench Press", sets: [.init(weight: 185, reps: 8, done: true)]),
            .init(name: "Milan's custom exercise", sets: [.init(weight: 20, reps: 12, done: true)])
        ])]
        let action = try store.chat.registry.perform(.addRoutineExercise(routine: routine.id, name: "Barbell Bench Press - Medium Grip"))
        #expect(store.training.routines[0].exercises.first?.name == "Bench Press")
        #expect(store.training.routines[0].exercises.first?.weight == 185)
        #expect(throws: ActionRegistry.Failure.self) {
            try store.chat.registry.perform(.addRoutineExercise(routine: routine.id, name: "Bench Press"))
        }
        let personal = store.training.libraryPersonalExercises()
        #expect(personal.count == 2)
        #expect(personal.first { $0.entry?.id == "Barbell_Bench_Press_-_Medium_Grip" }?.best?.weight == 185)
        let unknown = try #require(personal.first { $0.name == "Milan's custom exercise" })
        #expect(unknown.entry == nil && unknown.best?.weight == 20 && unknown.last?.date == date)
        action.undo()
        #expect(store.training.routines == [routine])
    }

    @Test func edenFindsExercisesWithoutWritingAndCanOpenLibrary() throws {
        let store = AppStore(usesLiveData: true, persists: false, liveStore: nil)
        let runner = ToolRunner(store: store)
        let before = store.training.data
        let result = runner.run(name: "find_exercises", arguments: #"{"muscle":"Chest","equipment":"Barbell"}"#)
        let json = try #require(JSONSerialization.jsonObject(with: Data(result.output.utf8)) as? [String: Any])
        let matches = try #require(json["matches"] as? [[String: Any]])
        #expect(result.ok && matches.count == 8)
        #expect(matches.allSatisfy { ($0["primary_muscles"] as? [String])?.contains("chest") == true && $0["equipment"] as? String == "Barbell" })
        #expect(store.training.routines == before.routines && store.training.history == before.history && store.training.active == before.active)
        #expect(store.activity.entries.isEmpty)
        var opened: AppCapabilities.Screen?
        store.chat.openScreen = { opened = $0.screen; return "Exercises" }
        #expect(runner.run(name: "open_screen", arguments: #"{"screen":"exercise_library"}"#).ok)
        #expect(opened == .exercise_library)
    }
}

@MainActor struct StrongNameMatchingTests {
    @Test(arguments: ["Incline Bench Press (Dumbbell)", "Lat Pulldown (Cable)", "Seated Row (Cable)", "Preacher Curl (Machine)",
                      "Shoulder Press (Machine)", "Triceps Pushdown (Cable - Straight Bar)", "Chest Press (Machine)", "Bicep Curl (Dumbbell)"])
    func strongNamesMatchSomething(name: String) {
        #expect(ExerciseLibrary.shared.match(name) != nil, "\(name) matched nothing")
    }

    @Test func equipmentInBracketsIsRespected() throws {
        let hit = try #require(ExerciseLibrary.shared.match("Incline Bench Press (Dumbbell)"))
        #expect(hit.equipment == "dumbbell")
        #expect(hit.primaryMuscles.contains("chest"))
    }
}
