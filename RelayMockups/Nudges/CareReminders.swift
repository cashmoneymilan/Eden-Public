import Foundation

struct CareReminderSnapshot {
    var doseCalculator = true
    var timing = CheckInTiming()
    /// His own usual time per supplement: a bedtime supplement he takes inside quiet hours is reminded then, not next morning.
    var supplementUsualTimes: [String: Int] = [:]
    var enabled: Bool
    var plans: [PeptidePlan]
    var doses: [PeptideDose]
    var vials: [PeptideVial]
    var supplements: [Supplement]
    var supplementDoses: [SupplementDose]
    /// Supplement id → minute of the day it counts as not ticked (`SupplementClock.nudge`). Missing → 8 PM.
    var supplementNudges: [String: Int]

    init(enabled: Bool, plans: [PeptidePlan] = [], doses: [PeptideDose] = [], vials: [PeptideVial] = [],
         supplements: [Supplement] = [], supplementDoses: [SupplementDose] = [], supplementNudges: [String: Int] = [:]) {
        self.enabled = enabled; self.plans = plans; self.doses = doses; self.vials = vials
        self.supplements = supplements; self.supplementDoses = supplementDoses; self.supplementNudges = supplementNudges
    }
    init(store: AppStore) {
        let sc = store.supplementClock
        self.init(enabled: store.settings.careReminders, plans: store.care.peptides, doses: store.care.peptideDoses,
                  vials: store.care.vials, supplements: store.care.supplements, supplementDoses: store.care.doses,
                  supplementNudges: Dictionary(store.care.supplements.map { ($0.id, sc.nudge($0, doses: store.care.doses, now: store.now)) },
                                               uniquingKeysWith: { a, _ in a }))
        doseCalculator = store.settings.doseCalculator
        timing = store.settings.checkInTiming
        supplementUsualTimes = Dictionary(store.care.supplements.compactMap { s in
            sc.usual(s, doses: store.care.doses, now: store.now).map { (s.id, $0) }
        }, uniquingKeysWith: { a, _ in a })
    }
}

struct CareReminder: Equatable, Identifiable {
    var id: String
    var title: String
    var body: String
    var fireDate: Date
    var category: String = ""
}

/// Produces candidates for the shared notification budget.
enum CareReminders {
    static func plan(_ snapshot: CareReminderSnapshot, now: Date) -> [CareReminder] {
        guard snapshot.enabled else { return [] }
        let calendar = PeptideSchedule.calendar
        var result: [CareReminder] = []
        for offset in 0...7 {
            let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
            let day = PeptideSchedule.day(date)
            for plan in snapshot.plans {
                guard PeptideSchedule.isDue(plan, doses: snapshot.doses, today: day),
                      let hour = PeptideSchedule.hour(plan.timing),
                      let proposed = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) else { continue }
                let fire = snapshot.timing.shifted(proposed, calendar: calendar)
                guard fire > now else { continue }
                var parts: [String] = []
                if plan.doseMg > 0 { parts.append("\(FoodDef.fmt(plan.doseMg)) \(plan.unit)") }
                parts.append("suggested site: \(PeptideSites.next(after: snapshot.doses))")
                if !snapshot.doseCalculator, let left = plan.remainingDoses(in: snapshot.doses) {
                    parts.append("\(left) doses left")
                }
                if snapshot.doseCalculator, let vial = PeptideMath.activeVial(plan.product, vials: snapshot.vials), plan.doseMg > 0 {
                    parts.append("\(PeptideMath.dosesLeft(vial, doses: snapshot.doses, doseMg: plan.doseMg)) doses left in this vial")
                }
                let when = hour == 19 ? "tonight" : (hour == 9 ? "this morning" : "this afternoon")
                result.append(.init(id: "care.peptide.\(day).\(plan.product)", title: "\(plan.product) \(when)",
                                    body: parts.joined(separator: " · "), fireDate: fire))
            }
        }
        // Each day's ticks and identifier are independent. Quiet hours move reminders, except at his own usual time.
        var supplementsByDay: [Date: (fire: Date, ids: Set<String>, day: DayKey)] = [:]
        for offset in 0...1 {
            let date = calendar.date(byAdding: .day, value: offset, to: now)!
            let day = PeptideSchedule.day(date)
            let untaken = snapshot.supplements.filter { supplement in
                !snapshot.supplementDoses.contains { $0.supplementID == supplement.id && $0.day == day }
            }
            let times = untaken.map { supplement -> Date in
                let minute = snapshot.supplementNudges[supplement.id] ?? SupplementClock.anytimeNudge
                let proposed = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date)!
                let usual = snapshot.supplementUsualTimes[supplement.id]
                    ?? (SupplementClock.slot(supplement.timing) == .anytime ? nil : minute)
                return snapshot.timing.shifted(proposed, keepingUsualTime: usual.map { snapshot.timing.isQuiet($0) } ?? false, calendar: calendar)
            }
            guard let fire = times.filter({ $0 > now }).min() else { continue }
            let fireDay = calendar.startOfDay(for: fire)
            var group = supplementsByDay[fireDay] ?? (fire, [], day)
            group.ids.formUnion(untaken.map(\.id))
            if fire < group.fire { group.fire = fire; group.day = day }
            supplementsByDay[fireDay] = group
        }
        for group in supplementsByDay.values {
            let minute = calendar.component(.hour, from: group.fire) * 60 + calendar.component(.minute, from: group.fire)
            let names = snapshot.supplements.filter { group.ids.contains($0.id) }.map(\.name)
            var summary = names.prefix(3).joined(separator: ", ")
            if names.count > 3 { summary += " +\(names.count - 3) more" }
            result.append(.init(id: "care.supps.\(group.day).\(minute)", title: minute >= 21 * 60 ? "Bedtime supplements" : "Supplements",
                                body: "Not ticked yet: " + summary, fireDate: group.fire))
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }
}
