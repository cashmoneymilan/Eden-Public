import Foundation

extension ActionRegistry {
    func swapLibraryExercise(_ exerciseID: UUID, replacement: String) throws -> Applied {
        let library = ExerciseLibrary.shared
        guard let before = store.training.active,
              let index = before.exercises.firstIndex(where: { $0.id == exerciseID }),
              let current = library.match(before.exercises[index].name),
              let next = library.exercises.first(where: { $0.id == replacement }),
              library.swaps(for: current).contains(where: { $0.id == next.id }) else {
            throw Failure(message: "That exercise can no longer be swapped.")
        }
        let original = before.exercises[index]
        let pending = original.sets.filter { !$0.done }
        guard !pending.isEmpty else { throw Failure(message: "All sets of this exercise are already logged.") }
        let own = store.training.libraryPersonalExercises().first { $0.id == next.id }
        var after = before
        var swapped = WorkoutExercise(name: own?.name ?? next.name, note: next.equipmentLabel, sets: pending)
        // Keep the planned set values and IDs: this action changes exercise identity only.
        // Existing progression can suggest the replacement's own history on the next set.
        if original.sets.contains(where: \.done) {
            after.exercises[index].sets = original.sets.filter(\.done)
            after.exercises.insert(swapped, at: index + 1)
        } else {
            swapped.id = original.id
            after.exercises[index] = swapped
        }
        let inputBefore = store.training.setInputs
        let movedIDs = Set(pending.map(\.id))
        store.training.active = after
        // Draft text belongs to the old movement; don't silently carry an unlogged typed load across.
        store.training.setInputs = inputBefore.filter { !movedIDs.contains($0.key) }
        return Applied(summary: "\(original.name) swapped for \(swapped.name)", canUndo: { [store] in
            store.training.active == after
        }) { [store] in
            store.training.active = before
            for id in movedIDs { store.training.setInputs[id] = inputBefore[id] }
        }
    }

    func addLibraryExercise(_ name: String, routine id: UUID) throws -> Applied {
        guard let index = store.training.routines.firstIndex(where: { $0.id == id }) else {
            throw Failure(message: "That routine is no longer available.")
        }
        let library = ExerciseLibrary.shared
        let key = library.match(name)?.id ?? ExerciseLibrary.normalized(name)
        guard !key.isEmpty, !store.training.routines[index].exercises.contains(where: {
            (library.match($0.name)?.id ?? ExerciseLibrary.normalized($0.name)) == key
        }) else { throw Failure(message: "That exercise is already in the routine.") }
        let before = store.training.routines[index]
        let prior = store.training.libraryPersonalExercises().first { $0.id == key }
        // Match the existing Add exercise defaults, using the person's last working set when available.
        let last = prior?.last?.exercise
        let template = ExerciseTemplate(name: prior?.name ?? name, note: library.match(name)?.equipmentLabel ?? prior?.note,
            sets: max(1, last?.doneWorking.count ?? 3), reps: last?.topSet?.reps ?? 10, weight: last?.topSet?.weight)
        store.training.routines[index].exercises.append(template)
        let after = store.training.routines[index]
        return Applied(summary: "\(template.name) added to \(before.name)", canUndo: { [store] in
            store.training.routines.first { $0.id == id } == after
        }) { [store] in
            if let current = store.training.routines.firstIndex(where: { $0.id == id }) { store.training.routines[current] = before }
        }
    }
}
