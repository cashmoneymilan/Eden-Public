import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct MedicationLevelsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private func date(_ day: Int, hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))!
    }
    private func dose(at date: Date, product: String = "Ozempic", unit: String = "mg") -> PeptideDose {
        PeptideDose(product: product, amountMg: 1, day: "2026-10-13", time: date, unit: unit)
    }
    private var plan: PeptidePlan {
        PeptidePlan(id: "ozempic", product: "Ozempic", doseMg: 1, weekdays: [2], timing: "morning")
    }

    @Test func nameMatching() {
        for name in ["semaglutide", "OZEMPIC", " Wegovy "] {
            #expect(MedicationLevels.drug(for: name)?.name == "semaglutide")
        }
        for name in ["tirzepatide", "Mounjaro", "zEpBoUnD"] {
            #expect(MedicationLevels.drug(for: name)?.name == "tirzepatide")
        }
        for name in ["Rybelsus", "oral semaglutide", "Retatrutide", "", "Unknown"] {
            #expect(MedicationLevels.drug(for: name) == nil)
        }
    }

    @Test func absorptionPeakAndHalfLife() {
        for drug in MedicationLevels.drugs {
            let start = date(1)
            let doses = [dose(at: start, product: drug.name)]
            let peakDate = start.addingTimeInterval(drug.tmaxHours * 3600)
            let peak = MedicationLevels.level(at: peakDate, doses: doses, drug: drug)
            #expect(MedicationLevels.level(at: start, doses: doses, drug: drug) == 0)
            #expect(MedicationLevels.level(at: start.addingTimeInterval(-1), doses: doses, drug: drug) == 0)
            #expect(MedicationLevels.level(at: peakDate.addingTimeInterval(-3600), doses: doses, drug: drug) < peak)
            #expect(MedicationLevels.level(at: peakDate.addingTimeInterval(3600), doses: doses, drug: drug) < peak)
            let later = MedicationLevels.level(at: peakDate.addingTimeInterval(drug.halfLifeHours * 3600), doses: doses, drug: drug)
            // Residual absorption makes the ratio slightly above 0.5; tolerance is five percentage points.
            #expect(abs(later / peak - 0.5) <= 0.05)
        }
    }

    @Test func weeklyAccumulationAndExtrema() {
        for drug in MedicationLevels.drugs {
            let start = date(1)
            let doses = (0..<12).map { dose(at: start.addingTimeInterval(Double($0) * 7 * 86400), product: drug.name) }
            let first = MedicationLevels.curve(doses: [doses[0]], drug: drug, from: start, to: start.addingTimeInterval(7 * 86400)).map(\.1).max()!
            let last = doses.last!.time
            let peak = MedicationLevels.curve(doses: doses, drug: drug, from: last, to: last.addingTimeInterval(7 * 86400)).map(\.1).max()!
            let previous = MedicationLevels.curve(doses: Array(doses.dropLast()), drug: drug, from: doses[10].time, to: last).map(\.1).max()!
            #expect(peak > first)
            #expect(abs(peak - previous) / peak < 0.01)
            let end = last.addingTimeInterval(7 * 86400)
            let extrema = MedicationLevels.peakTrough(doses: doses, drug: drug, at: end)
            #expect(extrema.peak >= peak)
            #expect(extrema.trough > 0 && extrema.trough < extrema.peak)
        }
    }

    @Test func filtersAndCurveBounds() throws {
        let drug = try #require(MedicationLevels.drug(for: "Ozempic"))
        let start = date(1), end = date(2)
        let excluded = [dose(at: start, product: "Rybelsus"), dose(at: start, unit: "units"), dose(at: start, product: "Zepbound")]
        #expect(MedicationLevels.level(at: end, doses: excluded, drug: drug) == 0)
        #expect(MedicationLevels.curve(doses: [], drug: drug, from: end, to: start).isEmpty)
        #expect(MedicationLevels.curve(doses: [], drug: drug, from: start, to: end, step: 0).isEmpty)
        let curve = MedicationLevels.curve(doses: [], drug: drug, from: start, to: end, step: 5000)
        #expect(curve.first?.0 == start && curve.last?.0 == end)
    }

    @Test func weeklyScheduleIncludingOverdue() {
        func next(_ now: Date, _ doses: [PeptideDose] = []) -> Date? {
            MedicationLevels.nextDose(plan: plan, after: now, doses: doses, calendar: calendar)
        }
        #expect(next(date(13)) == date(13)) // Tuesday, due now.
        #expect(next(date(14)) == date(13)) // Missed Tuesday.
        #expect(next(date(14), [dose(at: date(13))]) == date(20))
        #expect(next(date(14, hour: 12), [dose(at: date(14))]) == date(20)) // Late log clears it.
        #expect(next(date(13, hour: 8), [dose(at: date(6))]) == date(13))
        #expect(next(date(13, hour: 8), [dose(at: date(13, hour: 7))]) == date(20))
        #expect(next(date(14), [dose(at: date(13), product: "Other")]) == date(13))
        #expect(next(date(14), [dose(at: date(20))]) == date(13)) // Future log cannot clear overdue.
    }

    @Test func multipleWeekdaysAndInvalidSchedule() {
        var plan = plan
        plan.weekdays = [2, 4]; plan.timing = "evening"
        #expect(MedicationLevels.nextDose(plan: plan, after: date(14), doses: [dose(at: date(13))], calendar: calendar) == date(15, hour: 19))
        plan.weekdays = []
        #expect(MedicationLevels.nextDose(plan: plan, after: date(14), doses: [], calendar: calendar) == nil)
        plan.weekdays = [2]; plan.timing = "unknown"
        #expect(MedicationLevels.nextDose(plan: plan, after: date(14), doses: [], calendar: calendar) == nil)
    }
}
