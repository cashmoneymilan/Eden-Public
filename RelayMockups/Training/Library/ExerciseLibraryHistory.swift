import Foundation

/// Collapse aliases without losing the person's names or numbers. Uses the existing training-stat calculations.
struct LibraryPersonalExercise: Identifiable {
    var id: String
    var name: String
    var entry: LibraryExercise?
    var note: String?
    var best: WorkoutSet?
    var estimatedMax: Double?
    var last: ExerciseSession?
}

extension TrainingModel {
    func libraryPersonalExercises(library: ExerciseLibrary = .shared) -> [LibraryPersonalExercise] {
        let allNames = Set(routines.flatMap(\.exercises).map(\.name) + history.flatMap(\.exercises).map(\.name))
        let groups = Dictionary(grouping: allNames) { library.match($0)?.id ?? ExerciseLibrary.normalized($0) }
        return groups.map { id, names in
            let sessions = names.flatMap { sessions(of: $0) }.sorted { $0.date > $1.date }
            let records = names.map { records(of: $0) }
            let best = records.compactMap { $0.heaviest?.set ?? $0.mostReps?.set }.max {
                ($0.weight ?? 0, $0.reps) < ($1.weight ?? 0, $1.reps)
            }
            let name = sessions.first?.exercise.name ?? names.sorted().first!
            return LibraryPersonalExercise(id: id, name: name, entry: library.match(name),
                note: sessions.first?.exercise.note ?? routines.flatMap(\.exercises).first { $0.name == name }?.note,
                best: best, estimatedMax: records.compactMap { $0.bestE1RM?.value }.max(), last: sessions.first)
        }.sorted {
            if $0.last?.date != $1.last?.date { return ($0.last?.date ?? .distantPast) > ($1.last?.date ?? .distantPast) }
            return $0.name < $1.name
        }
    }
}
