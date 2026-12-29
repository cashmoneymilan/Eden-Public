import Foundation

extension AppStore {
    /// WHOOP can attach an older activity to a later cycle: use its start's day in the person's zone.
    func whoopWorkouts(on day: DayKey) -> [WhoopWorkout] {
        var seen = Set<String>()
        return body.days.reversed().flatMap { $0.whoopWorkouts ?? [] }
            .filter { JSONValue.personDay($0.start) == day && seen.insert($0.id).inserted }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    func whoopMatch(for workout: Workout) -> WhoopWorkout? {
        whoopMatches(on: JSONValue.personDay(workout.start), including: workout)[workout.id]
    }

    /// Apple Watch workouts on one day in the person's zone (from Apple Health on this phone).
    func watchWorkouts(on day: DayKey) -> [WhoopWorkout] {
        healthSteps.watchWorkouts.filter { JSONValue.personDay($0.start) == day }
    }

    /// WHOOP first; the Apple Watch only when WHOOP didn't see this session.
    func trackedMatch(for workout: Workout) -> WhoopWorkout? {
        if let whoop = whoopMatch(for: workout) { return whoop }
        let day = JSONValue.personDay(workout.start)
        return whoopMatches(on: day, including: workout, activities: watchWorkouts(on: day))[workout.id]
    }

    func unmatchedWhoopWorkouts(on day: DayKey) -> [WhoopWorkout] {
        let matched = Set(whoopMatches(on: day).values.map(\.id))
        return whoopWorkouts(on: day).filter { !matched.contains($0.id) }
    }

    /// Activities neither logged in Life nor already covered: WHOOP's, plus Watch-only ones WHOOP missed.
    func unmatchedTrackedWorkouts(on day: DayKey) -> [WhoopWorkout] {
        let whoop = whoopWorkouts(on: day), watch = watchWorkouts(on: day)
        let matchedWatch = Set(whoopMatches(on: day, activities: watch).values.map(\.id))
        let watchOnly = watch.filter { w in
            !matchedWatch.contains(w.id) && !whoop.contains { Self.sameSession(w, $0) }
        }
        return (unmatchedWhoopWorkouts(on: day) + watchOnly).sorted { $0.start < $1.start }
    }

    nonisolated static func sameSession(_ a: WhoopWorkout, _ b: WhoopWorkout) -> Bool {
        let overlap = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
        return overlap > 0 && (overlap >= 600 || abs(a.start.timeIntervalSince(b.start)) <= 1200)
    }

    private func whoopMatches(on day: DayKey, including workout: Workout? = nil, activities: [WhoopWorkout]? = nil) -> [UUID: WhoopWorkout] {
        let pool = activities ?? whoopWorkouts(on: day)
        var logged = training.history
        if let active = training.active { logged.removeAll { $0.id == active.id }; logged.append(active) }
        if let workout { logged.removeAll { $0.id == workout.id }; logged.append(workout) }
        let now = clock.now
        var candidates: [(logged: UUID, whoop: WhoopWorkout, overlap: Double, startGap: Double)] = []
        for lift in logged where JSONValue.personDay(lift.start) == day {
            for activity in pool {
                let overlap = max(0, min(lift.end ?? now, activity.end).timeIntervalSince(max(lift.start, activity.start)))
                let gap = abs(lift.start.timeIntervalSince(activity.start))
                if (!personal || overlap > 0) && (overlap >= 600 || gap <= 1200) { candidates.append((lift.id, activity, overlap, gap)) }
            }
        }
        candidates.sort {
            if $0.overlap != $1.overlap { return $0.overlap > $1.overlap }
            if $0.startGap != $1.startGap { return $0.startGap < $1.startGap }
            if $0.logged != $1.logged { return $0.logged.uuidString < $1.logged.uuidString }
            return $0.whoop.id < $1.whoop.id
        }
        var matches: [UUID: WhoopWorkout] = [:], used = Set<String>()
        for candidate in candidates where matches[candidate.logged] == nil && !used.contains(candidate.whoop.id) {
            matches[candidate.logged] = candidate.whoop
            used.insert(candidate.whoop.id)
        }
        return matches
    }
}
