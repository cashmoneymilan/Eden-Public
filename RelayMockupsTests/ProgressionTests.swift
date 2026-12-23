import Foundation
import Testing
@testable import RelayMockups

@MainActor @Suite(.serialized)
struct ProgressionTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private let bench = ExerciseTemplate(name: "Bench Press", sets: 3, reps: 8, weight: 185)

    private func session(_ reps: [Int], exercise: String = "Bench Press", weight: Double? = 185,
                         offset: TimeInterval = -3600) -> Workout {
        Workout(name: "Upper A", start: start.addingTimeInterval(offset), end: start.addingTimeInterval(offset + 60),
                exercises: [WorkoutExercise(name: exercise, sets: reps.map { WorkoutSet(weight: weight, reps: $0, done: true) })])
    }

    private func suggestion(_ reps: [Int], index: Int = 0, recovery: Double? = nil) -> SetSuggestion? {
        Progression.suggest(exercise: bench.name, setIndex: index, template: bench, history: [session(reps)],
                            recovery: recovery, isLower: false)
    }

    @Test func allSetsAtTopIncreaseLoadAndResetReps() throws {
        let result = try #require(suggestion([10, 10, 10]))
        #expect(result.kind == .increase && result.weight == 190 && result.reps == 6)
        #expect(result.reason == "All sets hit 8 last time, so add 5 lb.")
    }

    @Test func repeatTargetsOnlyTheFirstLowestSet() throws {
        // The routine says 8 reps, so 8 is the top of the range; [8, 6, 6] hasn't reached it on every set.
        let lowest = try #require(suggestion([8, 6, 6], index: 1))
        #expect(lowest.kind == .repeat && lowest.weight == 185 && lowest.reps == 7)
        #expect(lowest.reason == "Aim for 7 on this set; last time 6.")
        #expect(suggestion([8, 6, 6], index: 0)?.reps == 8)
        #expect(suggestion([8, 6, 6], index: 2)?.reps == 6)
    }

    @Test func lowRecoveryHoldsLoadAndReps() throws {
        let result = try #require(suggestion([10, 10, 10], recovery: 33))
        #expect(result.kind == .repeat && result.weight == 185 && result.reps == 10)
        #expect(result.reason == "Recovery is low (33%), so hold last time's weight.")
    }

    @Test(arguments: [34.0, 66.0, 67.0, 100.0])
    func otherRecoveryBandsUseTheNormalJump(recovery: Double) {
        #expect(suggestion([10, 10, 10], recovery: recovery)?.weight == 190)
    }

    @Test(arguments: ["Back Squat", "Deadlift", "Leg Press", "Lunge", "Hip Thrust", "RDL", "Calf Raise"])
    func lowerBodyAddsTen(exercise: String) throws {
        let template = ExerciseTemplate(name: exercise, sets: 3, reps: 8, weight: 185)
        #expect(Progression.isLowerBody(exercise))
        #expect(!Progression.isLowerBody("Bench Press"))
        let result = try #require(Progression.suggest(exercise: exercise, setIndex: 0, template: template,
                                                    history: [session(exercise == "Calf Raise" ? [12, 12, 12] : [10, 10, 10], exercise: exercise)],
                                                    recovery: 80, isLower: Progression.isLowerBody(exercise)))
        #expect(result.weight == 195 && result.reps == 6 && result.kind == .increase)
    }

    /// The routine's reps are the top of the range and the floor is two below.
    @Test func routineRepsSetTheRange() throws {
        let template = ExerciseTemplate(name: "Dumbbell Curl", sets: 3, reps: 12, weight: 35)
        let result = try #require(Progression.suggest(exercise: template.name, setIndex: 0, template: template,
                                                    history: [session([12, 12, 12], exercise: template.name, weight: 35)],
                                                    recovery: nil, isLower: false))
        #expect(result.kind == .increase && result.weight == 40 && result.reps == 10)
    }

    @Test func noHistoryAndNewSetHaveNoSuggestion() {
        #expect(Progression.suggest(exercise: bench.name, setIndex: 0, template: bench, history: [], recovery: nil, isLower: false) == nil)
        #expect(suggestion([10], index: 1) == nil)
        #expect(suggestion([10], index: -1) == nil)
    }

    @Test func usesLatestFinishedWorkingSetsAndFallbackTarget() throws {
        var latest = session([8, 9], offset: -1200)
        latest.exercises[0].sets.insert(WorkoutSet(weight: 95, reps: 1, done: true, warmup: true), at: 0)
        latest.exercises[0].sets.append(WorkoutSet(weight: 185, reps: 1))
        var unfinished = session([20, 20], offset: -100)
        unfinished.end = nil
        let result = try #require(Progression.suggest(exercise: bench.name, setIndex: 0, template: nil,
                                                    history: [session([10, 10]), unfinished, latest], recovery: nil, isLower: false))
        #expect(result.weight == 185 && result.reps == 9 && result.kind == .repeat)
        let increase = Progression.suggest(exercise: bench.name, setIndex: 0, template: bench,
                                           history: [session([10, 10]), unfinished], recovery: nil, isLower: false)
        #expect(increase?.kind == .increase)
    }

    @Test func bodyweightStaysBodyweight() throws {
        let result = try #require(Progression.suggest(exercise: bench.name, setIndex: 0, template: bench,
                                                    history: [session([10, 10], weight: nil)], recovery: nil, isLower: false))
        #expect(result.weight == nil && result.kind == .repeat && result.reps == 11)
    }

    @Test func emptyFieldsAcceptSuggestionAndTypedFieldsWinIndependently() throws {
        let set = WorkoutSet(weight: 185, reps: 8)
        let next = try #require(suggestion([10, 10, 10]))
        let empty = try #require(SetInput().values(for: set, suggestion: next))
        #expect(empty.weight == 190 && empty.reps == 6)
        let load = try #require(SetInput(weight: "187,5").values(for: set, suggestion: next))
        #expect(load.weight == 187.5 && load.reps == 6)
        let reps = try #require(SetInput(reps: "7").values(for: set, suggestion: next))
        #expect(reps.weight == 190 && reps.reps == 7)
        let both = try #require(SetInput(weight: "180", reps: "6").values(for: set, suggestion: next))
        #expect(both.weight == 180 && both.reps == 6)
        #expect(SetInput(weight: "oops").values(for: set, suggestion: next) == nil)
        #expect(SetInput(weight: "nan").values(for: set, suggestion: next) == nil)
        #expect(SetInput(reps: "0").values(for: set, suggestion: next) == nil)
    }

    private func baseline() -> ExerciseRecords {
        let training = TrainingModel()
        training.history = [session([8])]
        return training.records(of: bench.name, before: start)
    }

    @Test func detectsHeaviest() {
        #expect(SetRecord.detect(WorkoutSet(weight: 190, reps: 1, done: true), before: baseline()) == [.heaviest])
    }

    @Test func detectsRepsAtExactWeight() {
        let training = TrainingModel()
        training.history = [session([13])]
        let before = training.records(of: bench.name, before: start)
        #expect(SetRecord.detect(WorkoutSet(weight: 185, reps: 14, done: true), before: before) == [.reps(weight: 185, count: 14)])
        #expect(SetRecord.detect(WorkoutSet(weight: 180, reps: 14, done: true), before: before).isEmpty)
    }

    @Test func detectsEstimatedOneRM() throws {
        let set = WorkoutSet(weight: 180, reps: 10, done: true)
        let estimate = try #require(set.e1RM)
        #expect(SetRecord.detect(set, before: baseline()) == [.estimatedOneRM(estimate)])
    }

    @Test func equalWarmupUndoneAndFirstPerformanceAreNotRecords() {
        #expect(SetRecord.detect(WorkoutSet(weight: 185, reps: 8, done: true), before: baseline()).isEmpty)
        #expect(SetRecord.detect(WorkoutSet(weight: 200, reps: 10, done: true, warmup: true), before: baseline()).isEmpty)
        #expect(SetRecord.detect(WorkoutSet(weight: 200, reps: 10), before: baseline()).isEmpty)
        #expect(SetRecord.detect(WorkoutSet(weight: 200, reps: 10, done: true), before: ExerciseRecords()).isEmpty)
    }

    @Test func logsSuggestionClearsBadgeOnUndoAndListsAllRecordsInSummary() throws {
        let training = TrainingModel()
        training.history = [session([10, 10, 10])]
        training.start(Routine(name: "Upper A", exercises: [bench]), at: start)
        let exercise = try #require(training.active?.exercises.first)
        let set = try #require(exercise.sets.first)
        let next = try #require(suggestion([10, 10, 10]))
        let values = try #require(SetInput().values(for: set, suggestion: next))
        training.updateSet(exercise: exercise.id, set: set.id, weight: .some(values.weight), reps: values.reps)
        training.toggleSet(exercise: exercise.id, set: set.id, at: start)
        #expect(training.active?.exercises[0].sets[0].weight == 190)
        #expect(training.setRecords[set.id] == [.heaviest])
        training.toggleSet(exercise: exercise.id, set: set.id, at: start)
        #expect(training.setRecords[set.id] == nil)
        let logged = try #require(training.logSet(weight: 185, reps: 11, at: start))
        #expect(training.setRecords[set.id]?.contains(.reps(weight: 185, count: 11)) == true)
        _ = training.logSet(weight: 190, reps: 11, at: start)
        let workout = try #require(training.active)
        let summary = WorkoutSummary.make(workout, training: training)
        #expect(Set(summary.bests.map(\.kind)) == Set(["Heaviest", "Reps at 185", "Est. 1RM"]))
        training.undoSet(logged.undo)
        #expect(training.setRecords[set.id] == nil)
        training.discard()
        #expect(training.setRecords.isEmpty && training.setInputs.isEmpty)
    }

    @Test func recordsExcludeCurrentAndFutureWorkoutsAndRecomputeAfterCorrection() throws {
        let training = TrainingModel()
        training.history = [session([8]), session([20], weight: 300, offset: 0), session([20], weight: 300, offset: 100)]
        training.start(Routine(name: "Upper A", exercises: [bench]), at: start)
        _ = training.logSet(weight: 190, reps: 1, at: start)
        let exercise = try #require(training.active?.exercises.first)
        let set = try #require(exercise.sets.first)
        #expect(training.setRecords[set.id] == [.heaviest])
        training.updateSet(exercise: exercise.id, set: set.id, weight: .some(185), reps: 8)
        #expect(training.setRecords[set.id] == nil)
        #expect(training.setInputs[set.id]?.weight == "185" && training.setInputs[set.id]?.reps == "8")
        training.discard()
    }
}

@MainActor struct BriefVerdictTests {
    @Test func usesWhoopBands() {
        #expect(LTBrief.verdict(recovery: 20, sleep: 8, hrvLow: false) == "Take it easy")
        #expect(LTBrief.verdict(recovery: 58, sleep: 7, hrvLow: false) == "Pace yourself")
        #expect(LTBrief.verdict(recovery: 80, sleep: 7.5, hrvLow: false) == "Go for it")
        #expect(LTBrief.verdict(recovery: 80, sleep: 5.5, hrvLow: false) == "Pace yourself")
        #expect(LTBrief.verdict(recovery: 80, sleep: 7.5, hrvLow: true) == "Pace yourself")
        #expect(LTBrief.verdict(recovery: nil, sleep: 5, hrvLow: false) == "Pace yourself")
        #expect(LTBrief.verdict(recovery: nil, sleep: 7, hrvLow: false) == nil)
    }
}
