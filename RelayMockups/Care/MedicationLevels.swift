import Foundation

/// Estimates only amounts already logged; never computes a dose to take.
enum MedicationLevels {
    struct Drug: Equatable {
        let name: String
        let brands: [String]
        let halfLifeHours: Double
        let tmaxHours: Double

        var eliminationRate: Double { log(2) / halfLifeHours }
        var absorptionRate: Double {
            // Tmax = log(ka / ke) / (ka - ke). Solve the ka > ke root.
            let ke = eliminationRate
            var low = ke * (1 + 1e-6), high = 1.0
            for _ in 0..<80 {
                let mid = (low + high) / 2
                if log(mid / ke) / (mid - ke) > tmaxHours { low = mid } else { high = mid }
            }
            return (low + high) / 2
        }
    }

    // FDA prescribing information. Injectable products only; Rybelsus is oral.
    static let drugs = [
        Drug(name: "semaglutide", brands: ["Ozempic", "Wegovy"], halfLifeHours: 165, tmaxHours: 48),
        Drug(name: "tirzepatide", brands: ["Mounjaro", "Zepbound"], halfLifeHours: 120, tmaxHours: 24)
    ]

    static func drug(for product: String) -> Drug? {
        // Whole-word match, so "Semaglutide 2.4 mg" or "Zepbound pen" count; "retatrutide" doesn't.
        let words = Set(product.lowercased().split { !$0.isLetter }.map(String.init))
        // Oral forms absorb differently; the injectable curve would be wrong for them.
        guard words.isDisjoint(with: ["oral", "rybelsus", "tablet", "tablets", "pill"]) else { return nil }
        return drugs.first { drug in
            ([drug.name] + drug.brands).contains { words.contains($0.lowercased()) }
        }
    }

    static func eligibleDoses(_ doses: [PeptideDose], drug: Drug) -> [PeptideDose] {
        doses.filter {
            self.drug(for: $0.product) == drug && $0.unit.lowercased() == "mg"
                && $0.amountMg.isFinite && $0.amountMg > 0 && $0.time.timeIntervalSinceReferenceDate.isFinite
        }
    }

    static func level(at date: Date, doses: [PeptideDose], drug: Drug) -> Double {
        amount(at: date, doses: eligibleDoses(doses, drug: drug), ka: drug.absorptionRate, ke: drug.eliminationRate)
    }

    private static func amount(at date: Date, doses: [PeptideDose], ka: Double, ke: Double) -> Double {
        doses.reduce(0) { sum, dose in
            let hours = date.timeIntervalSince(dose.time) / 3600
            guard hours >= 0 else { return sum }
            // Unit bioavailability: estimated mg, not a measured concentration.
            return sum + dose.amountMg * ka / (ka - ke) * (exp(-ke * hours) - exp(-ka * hours))
        }
    }

    static func curve(doses: [PeptideDose], drug: Drug, from: Date, to: Date,
                      step: TimeInterval = 3600) -> [(Date, Double)] {
        let duration = to.timeIntervalSince(from)
        guard duration.isFinite, duration >= 0, step.isFinite, step > 0 else { return [] }
        let doses = eligibleDoses(doses, drug: drug)
        let ka = drug.absorptionRate, ke = drug.eliminationRate
        var result: [(Date, Double)] = []
        var date = from
        while date < to {
            result.append((date, amount(at: date, doses: doses, ka: ka, ke: ke)))
            let next = date.addingTimeInterval(step)
            guard next > date else { return [] }
            date = next
        }
        result.append((to, amount(at: to, doses: doses, ka: ka, ke: ke)))
        return result
    }

    /// Hourly sampled extrema over the preceding four weeks, including older doses' residual amounts.
    static func peakTrough(doses: [PeptideDose], drug: Drug, at date: Date) -> (peak: Double, trough: Double) {
        let values = curve(doses: doses.filter { $0.time <= date }, drug: drug,
                           from: date.addingTimeInterval(-28 * 86400), to: date).map(\.1)
        return (values.max() ?? 0, values.min() ?? 0)
    }

    /// Matches the existing schedule's most recent missed occurrence (at most one week).
    /// A later log clears that occurrence; earlier logs on its calendar day also count.
    /// There is no plan start date in storage, so older missed occurrences are not inferred.
    static func nextDose(plan: PeptidePlan, after now: Date, doses: [PeptideDose],
                         calendar: Calendar = PeptideSchedule.calendar) -> Date? {
        guard let hour = PeptideSchedule.hour(plan.timing), plan.weekdays.contains(where: { (1...7).contains($0) }) else { return nil }
        let today = calendar.startOfDay(for: now)
        let logged = doses.filter { $0.product.caseInsensitiveCompare(plan.product) == .orderedSame && $0.time <= now }
        func occurrence(_ offset: Int) -> Date? {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  plan.weekdays.contains((calendar.component(.weekday, from: day) + 5) % 7 + 1) else { return nil }
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        }
        for offset in stride(from: 0, through: -7, by: -1) {
            guard let date = occurrence(offset), date <= now else { continue }
            if !logged.contains(where: { $0.time >= calendar.startOfDay(for: date) }) { return date }
            break
        }
        for offset in 0...7 {
            guard let date = occurrence(offset), date > now else { continue }
            if !logged.contains(where: { calendar.isDate($0.time, inSameDayAs: date) }) { return date }
        }
        return nil
    }

    static func countdown(plan: PeptidePlan, after now: Date, doses: [PeptideDose]) -> String? {
        guard let next = nextDose(plan: plan, after: now, doses: doses) else { return nil }
        let calendar = PeptideSchedule.calendar
        let weekday = PeptideSchedule.format(next, "EEEE")
        if calendar.isDate(next, inSameDayAs: now) { return "Next dose \(weekday) · today" }
        if next < now { return "Next dose · overdue since \(weekday)" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: next)).day ?? 0
        return "Next dose \(weekday) · in \(days) \(days == 1 ? "day" : "days")"
    }
}
