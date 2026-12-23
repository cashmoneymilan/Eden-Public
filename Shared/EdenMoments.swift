import Foundation

/// What matters at a given moment of the day, from one EdenSnapshot. Drives the Now widget (it changes itself) and
/// the relevance scores that let iOS's Smart Stack rotate to the right widget. Pure, so it's unit-tested in the app.
nonisolated enum EdenMoment: String, Sendable, CaseIterable {
    case workout       // a workout is running
    case dose          // injection day, from an hour before
    case train         // 90 minutes before the usual start of a due lift, until an hour after
    case supplements   // an untaken supplement is due within half an hour, or up to an hour late
    case daybreak      // 4–11 AM
    case windDown      // from 30 minutes before wind-down
    case fuel          // the rest of the day: protein and calories left

    var title: String {
        switch self {
        case .workout: "Workout"
        case .dose: "Dose day"
        case .train: "Training"
        case .supplements: "Supplements"
        case .daybreak: "Daybreak"
        case .windDown: "Wind-down"
        case .fuel: "Fuel"
        }
    }
}

nonisolated enum EdenMoments {
    static func moment(_ s: EdenSnapshot, at t: Date, calendar: Calendar = .current) -> EdenMoment {
        if s.workoutActive == true { return .workout }
        if let dose = s.doseAt, calendar.isDate(dose, inSameDayAs: t), t >= dose.addingTimeInterval(-3600) { return .dose }
        if let start = s.trainingAt, s.nextRoutine != nil,
           t >= start.addingTimeInterval(-90 * 60), t <= start.addingTimeInterval(60 * 60) { return .train }
        if !dueSupplements(s, at: t).isEmpty { return .supplements }
        let hour = calendar.component(.hour, from: t)
        if hour < 4 { return .windDown }
        if hour < 11 { return .daybreak }
        if let wind = s.windDownAt, t >= wind.addingTimeInterval(-30 * 60) { return .windDown }
        return .fuel
    }

    static func dueSupplements(_ s: EdenSnapshot, at t: Date) -> [EdenSnapshot.Supplement] {
        (s.supplements ?? []).filter { sup in
            guard !sup.taken, let at = sup.at else { return false }
            return t >= at.addingTimeInterval(-30 * 60) && t <= at.addingTimeInterval(60 * 60)
        }
    }

    /// The moments when the answer can change in the next 24 hours, starting with `now`.
    static func changeTimes(_ s: EdenSnapshot, from now: Date, calendar: Calendar = .current) -> [Date] {
        var times: [Date] = [now]
        func add(_ d: Date?) { if let d, d > now, d < now.addingTimeInterval(24 * 3600) { times.append(d) } }
        if let dose = s.doseAt { add(dose.addingTimeInterval(-3600)); add(calendar.startOfDay(for: dose).addingTimeInterval(24 * 3600)) }
        if let start = s.trainingAt { add(start.addingTimeInterval(-90 * 60)); add(start.addingTimeInterval(60 * 60 + 1)) }
        for sup in s.supplements ?? [] where !sup.taken {
            add(sup.at?.addingTimeInterval(-30 * 60)); add(sup.at?.addingTimeInterval(60 * 60 + 1))
        }
        if let wind = s.windDownAt { add(wind.addingTimeInterval(-30 * 60)) }
        for dayOffset in 0...1 {
            let day = calendar.startOfDay(for: now).addingTimeInterval(Double(dayOffset) * 24 * 3600)
            add(calendar.date(byAdding: .hour, value: 4, to: day))
            add(calendar.date(byAdding: .hour, value: 11, to: day))
        }
        return Array(Set(times)).sorted()
    }

    /// How much a widget about `topic` matters now, 0–100, for Smart Stack rotation.
    static func relevance(of topic: EdenMoment, in s: EdenSnapshot, at t: Date, calendar: Calendar = .current) -> Float {
        let now = moment(s, at: t, calendar: calendar)
        if topic == now { return 90 }
        switch topic {
        case .daybreak: return (4..<11).contains(calendar.component(.hour, from: t)) ? 60 : 5
        case .supplements: return dueSupplements(s, at: t).isEmpty ? 5 : 70
        case .train: return s.trainingAt != nil ? 20 : 5
        case .dose: return s.doseAt.map { calendar.isDate($0, inSameDayAs: t) } == true ? 60 : 2
        case .fuel: return 25
        case .workout, .windDown: return 5
        }
    }
}
