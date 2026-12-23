import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct WorkoutFlowTests {
    @Test func currentExerciseFollowsLatestSetAndWrapsAfterCompletion() throws {
        let training = TrainingModel()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        training.start(TrainingModel.seedRoutines[0], at: now)
        let workout = try #require(training.active)
        let row = workout.exercises[1]
        let pulldown = workout.exercises[3]
        #expect(training.active?.currentExerciseIndex == 0)

        // A single voice batch gives all of its sets the same timestamp.
        _ = try #require(training.logSet(weight: 150, reps: 10, exercise: pulldown.name, at: now))
        #expect(training.active?.currentExerciseIndex == 3)
        let logged = try #require(training.logSet(weight: 145, reps: 10, exercise: row.name, at: now))
        #expect(training.active?.currentExerciseIndex == 1)
        let saved = try JSONEncoder().encode(training.data)
        let restored = TrainingModel()
        restored.load(try JSONDecoder().decode(TrainingModel.Data.self, from: saved))
        #expect(restored.active?.currentExerciseIndex == 1)
        training.undoSet(logged.undo)
        #expect(training.active?.currentExerciseIndex == 3)

        for set in row.sets { training.toggleSet(exercise: row.id, set: set.id, at: now) }
        #expect(training.active?.currentExerciseIndex == 2)

        for exercise in workout.exercises.dropFirst(2) {
            let remaining = try #require(training.active?.exercises.first { $0.id == exercise.id }).sets.filter { !$0.done }
            for set in remaining { training.toggleSet(exercise: exercise.id, set: set.id, at: now) }
        }
        #expect(training.active?.currentExerciseIndex == 0)
        for set in workout.exercises[0].sets {
            training.toggleSet(exercise: workout.exercises[0].id, set: set.id, at: now)
        }
        #expect(training.active?.currentExerciseIndex == nil)
    }

    @Test func legacyWorkoutFollowsMostRecentTimestamp() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let workout = Workout(name: "Upper A", start: now, exercises: [
            .init(name: "Bench Press", sets: [.init(weight: 185, reps: 8, done: true, loggedAt: now), .init(weight: 185, reps: 8)]),
            .init(name: "Lat Pulldown", sets: [.init(weight: 150, reps: 10, done: true, loggedAt: now.addingTimeInterval(60))]),
            .init(name: "Lateral Raise", sets: [.init(weight: 25, reps: 15)])
        ])
        #expect(workout.currentExerciseIndex == 2)
    }

    @Test func restAdjustsInFifteenSecondStepsAndLeavesExpiredRestAlone() {
        let training = TrainingModel()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        training.restoreRest(now.addingTimeInterval(30), duration: 30)

        training.adjustRest(.extend, at: now)
        #expect(training.restEndsAt == now.addingTimeInterval(45))
        #expect(training.restDuration == 45)
        training.adjustRest(.shorten, at: now)
        #expect(training.restEndsAt == now.addingTimeInterval(30))
        training.adjustRest(.shorten, at: now.addingTimeInterval(25))
        #expect(training.restEndsAt == now.addingTimeInterval(26))
        #expect(training.restDuration == 26)
        training.adjustRest(.shorten, at: now.addingTimeInterval(25.5))
        training.adjustRest(.extend, at: now.addingTimeInterval(26))
        #expect(training.restEndsAt == now.addingTimeInterval(26))
        training.skipRest()
        training.adjustRest(.extend, at: now)
        #expect(training.restEndsAt == nil)
    }

    @Test func workoutSearchIncludesEveryLibraryCategoryAndAliases() {
        let library = ExerciseLibrary.shared
        #expect(library.search(" ").count == 876)
        #expect(library.search("treadmill jogging").map(\.id).contains("Jogging_Treadmill"))
        #expect(library.search("cat stretch").map(\.id).contains("Cat_Stretch"))
        #expect(library.search("  RDL  ").map(\.id).contains("Romanian_Deadlift"))
        #expect(library.search("Eden unknown exercise").isEmpty)
    }

    @Test func restBellReplacesDeadlineAndFallsBackOnlyAfterPlaybackFails() throws {
        let audio = AudioSpy()
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        var notifications: [(delay: TimeInterval, exercise: String?)] = []
        let bell = RestBell(audio: audio, now: { now }, notify: { notifications.append(($0, $1)) },
                            cancelNotification: { notifications.removeAll() })
        let training = TrainingModel(restBell: bell)
        training.restoreRest(now.addingTimeInterval(30), duration: 30, exercise: "Bench Press")
        #expect(audio.delays == [30])
        #expect(notifications.isEmpty)
        let obsoleteFailure = try #require(audio.onFailure)

        now += 5
        training.adjustRest(.extend, at: now)
        #expect(audio.delays == [30, 40])
        obsoleteFailure()
        #expect(notifications.isEmpty)
        now += 7
        let interruption = try #require(audio.onFailure)
        interruption()
        #expect(audio.stopCount == 1)
        #expect(notifications.map(\.delay) == [33])
        training.skipRest()
        interruption()
        #expect(notifications.isEmpty)
        #expect(audio.stopCount == 2)

        audio.failToStart = true
        training.restoreRest(now.addingTimeInterval(15), duration: 15, exercise: "Bench Press")
        #expect(notifications.map(\.delay) == [15])
        #expect(notifications.first?.exercise == "Bench Press")
        training.restoreRest(now, duration: 15)
        #expect(audio.delays == [30, 40, 15])
        #expect(notifications.isEmpty)
    }

    private final class AudioSpy: RestBellAudio {
        struct CannotStart: Error {}
        var delays: [TimeInterval] = []
        var onFailure: (() -> Void)?
        var failToStart = false
        var stopCount = 0

        func scheduleDing(after delay: TimeInterval, onFailure: @escaping () -> Void) throws {
            delays.append(delay)
            if failToStart { throw CannotStart() }
            self.onFailure = onFailure
        }

        func stopRest() {
            stopCount += 1
            onFailure = nil
        }

        func playSetChime() {}
    }
}
