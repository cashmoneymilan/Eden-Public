import Foundation

struct PeptidePlan: Codable, Hashable, Identifiable {
    var id: String
    var product: String
    /// Legacy storage name; the value is expressed in `unit`.
    var doseMg: Double
    var weekdays: [Int]
    var timing: String
    var serverID: String? = nil
    var revision: Int? = nil
    var unit: String = "mg"
    var dosesLeft: Int? = nil
    var doseIDsAtRefill: [String]? = nil
    var notes: String? = nil
}

nonisolated struct PeptideDose: Codable, Hashable, Identifiable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var product: String
    /// Legacy storage name; the value is expressed in `unit`.
    var amountMg: Double
    var site: String? = nil
    var vialID: String? = nil
    var drawML: Double? = nil
    var day: DayKey
    var time: Date
    var unit: String = "mg"
    var notes: String? = nil
}

struct PeptideVial: Codable, Hashable, Identifiable {
    var id: String
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var product: String
    var strengthMg: Double
    var waterML: Double
    var mixedOn: DayKey
    var finishedOn: DayKey? = nil
    var dosesBeforeTracking: Double = 0
}

struct PeptidePlanChange: Codable, Hashable {
    enum Action: String, Codable, CaseIterable { case add, change, remove }
    var action: Action
    var product: String
    var doseMg: Double? = nil
    var weekdays: [Int]? = nil
    var timing: String? = nil
    var unit: String? = nil
    var dosesLeft: Int? = nil
    var notes: String? = nil
}

/// Arithmetic on the user's own amounts, never a dose recommendation.
enum PeptideMath {
    nonisolated static func concentration(_ vial: PeptideVial) -> Double {
        guard vial.strengthMg.isFinite, vial.waterML.isFinite, vial.strengthMg > 0, vial.waterML > 0 else { return 0 }
        let value = vial.strengthMg / vial.waterML
        return value.isFinite ? value : 0
    }
    static func drawML(_ doseMg: Double, _ vial: PeptideVial) -> Double? {
        let concentration = concentration(vial)
        guard doseMg.isFinite, doseMg > 0, concentration > 0 else { return nil }
        let value = doseMg / concentration
        return value.isFinite && (value * 100).isFinite ? value : nil
    }
    static func syringeUnits(_ ml: Double) -> Double { ml * 100 }
    static func mgUsed(_ vial: PeptideVial, doses: [PeptideDose], planDose: Double? = nil) -> Double {
        max(0, vial.dosesBeforeTracking) * max(0, planDose ?? 0)
            + doses.filter { $0.vialID == vial.id || (vial.serverID != nil && $0.vialID == vial.serverID) }.reduce(0) { $0 + $1.amountMg }
    }
    static func dosesLeft(_ vial: PeptideVial, doses: [PeptideDose], doseMg: Double) -> Int {
        guard doseMg.isFinite, doseMg > 0 else { return 0 }
        let remaining = floor((vial.strengthMg - mgUsed(vial, doses: doses, planDose: doseMg)) / doseMg + 0.0001)
        guard remaining.isFinite else { return 0 }
        return Int(min(Double(Int.max / 2), max(0, remaining)))
    }
    static func activeVial(_ product: String, vials: [PeptideVial]) -> PeptideVial? {
        vials.filter { $0.product.caseInsensitiveCompare(product) == .orderedSame && $0.finishedOn == nil }
            .sorted { $0.mixedOn > $1.mixedOn }.first
    }
}

enum PeptideSites {
    static let all = ["Left belly", "Right belly", "Left thigh", "Right thigh", "Left arm", "Right arm"]
    static func next(after doses: [PeptideDose]) -> String {
        let last = Dictionary(grouping: doses.filter { $0.site != nil }, by: { $0.site! })
            .mapValues { $0.map(\.time).max()! }
        return all.enumerated().min {
            let a = last[$0.element] ?? .distantPast, b = last[$1.element] ?? .distantPast
            return a == b ? $0.offset < $1.offset : a < b
        }!.element
    }
}

nonisolated enum PeptideSchedule {
    static var calendar: Calendar { PersonZone.calendar }
    static func day(_ date: Date) -> DayKey { format(date, "yyyy-MM-dd") }
    static func date(_ day: DayKey) -> Date? {
        let f = DateFormatter(); f.calendar = calendar; f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: day), f.string(from: date) == day else { return nil }
        return date
    }
    static func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone; f.dateFormat = pattern
        return f.string(from: date)
    }
    static func scheduled(_ plan: PeptidePlan, on day: DayKey) -> Bool {
        guard let date = date(day) else { return false }
        let iso = (calendar.component(.weekday, from: date) + 5) % 7 + 1
        return plan.weekdays.contains(iso)
    }
    static func taken(_ plan: PeptidePlan, doses: [PeptideDose], on day: DayKey) -> PeptideDose? {
        doses.filter { $0.product.caseInsensitiveCompare(plan.product) == .orderedSame && $0.day == day }.max { $0.time < $1.time }
    }
    static func isDue(_ plan: PeptidePlan, doses: [PeptideDose], today: DayKey) -> Bool {
        scheduled(plan, on: today) && taken(plan, doses: doses, on: today) == nil
    }
    static func nextDue(_ plan: PeptidePlan, doses: [PeptideDose], today: DayKey) -> DayKey? {
        guard let todayDate = date(today), plan.weekdays.contains(where: { (1...7).contains($0) }) else { return nil }
        for offset in 0...6 {
            let day = day(calendar.date(byAdding: .day, value: -offset, to: todayDate)!)
            if scheduled(plan, on: day) {
                if !doses.contains(where: { $0.product.caseInsensitiveCompare(plan.product) == .orderedSame && $0.day >= day && $0.day <= today }) { return day }
                break
            }
        }
        return (1...7).map { day(calendar.date(byAdding: .day, value: $0, to: todayDate)!) }.first { scheduled(plan, on: $0) }
    }
    static func hour(_ timing: String) -> Int? {
        switch timing.lowercased() { case "morning": 9; case "afternoon": 14; case "evening": 19; default: nil }
    }
}

extension CareModel {
    func activeVial(_ product: String) -> PeptideVial? { PeptideMath.activeVial(product, vials: vials) }
    #if DEBUG
    func seedPeptides(now: Date) {
        let today = PeptideSchedule.calendar.startOfDay(for: now)
        let iso = (PeptideSchedule.calendar.component(.weekday, from: today) + 5) % 7 + 1
        let lastSunday = PeptideSchedule.calendar.date(byAdding: .day, value: -iso, to: today)!
        let mixed = PeptideSchedule.calendar.date(byAdding: .day, value: -14, to: today)!
        peptides = [.init(id: "Retatrutide", product: "Retatrutide", doseMg: 2, weekdays: [7], timing: "evening")]
        vials = [.init(id: "peptide-sample-vial", product: "Retatrutide", strengthMg: 10, waterML: 2,
                       mixedOn: PeptideSchedule.day(mixed), dosesBeforeTracking: 1)]
        peptideDoses = [.init(product: "Retatrutide", amountMg: 2, site: "Left thigh", vialID: vials[0].id, drawML: 0.4,
                             day: PeptideSchedule.day(lastSunday), time: PeptideSchedule.calendar.date(bySettingHour: 19, minute: 42, second: 0, of: lastSunday)!)]
    }
    #endif
}

extension PeptidePlan {
    enum CodingKeys: String, CodingKey { case id, product, doseMg, weekdays, timing, serverID, revision, unit, dosesLeft, doseIDsAtRefill, notes }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        product = try values.decode(String.self, forKey: .product)
        doseMg = try values.decode(Double.self, forKey: .doseMg)
        weekdays = try values.decode([Int].self, forKey: .weekdays)
        timing = try values.decode(String.self, forKey: .timing)
        serverID = try values.decodeIfPresent(String.self, forKey: .serverID)
        revision = try values.decodeIfPresent(Int.self, forKey: .revision)
        unit = try values.decodeIfPresent(String.self, forKey: .unit) ?? "mg"
        dosesLeft = try values.decodeIfPresent(Int.self, forKey: .dosesLeft)
        doseIDsAtRefill = try values.decodeIfPresent([String].self, forKey: .doseIDsAtRefill)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
    }
}

nonisolated extension PeptideDose {
    enum CodingKeys: String, CodingKey { case id, serverID, revision, requestID, product, amountMg, site, vialID, drawML, day, time, unit, notes }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        serverID = try values.decodeIfPresent(String.self, forKey: .serverID)
        revision = try values.decodeIfPresent(Int.self, forKey: .revision)
        requestID = try values.decodeIfPresent(String.self, forKey: .requestID)
        product = try values.decode(String.self, forKey: .product)
        amountMg = try values.decode(Double.self, forKey: .amountMg)
        site = try values.decodeIfPresent(String.self, forKey: .site)
        vialID = try values.decodeIfPresent(String.self, forKey: .vialID)
        drawML = try values.decodeIfPresent(Double.self, forKey: .drawML)
        day = try values.decode(DayKey.self, forKey: .day)
        time = try values.decode(Date.self, forKey: .time)
        unit = try values.decodeIfPresent(String.self, forKey: .unit) ?? "mg"
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
    }
}

nonisolated enum PeptideUnits {
    static let all = ["mg", "mcg", "mL", "units", "IU"]
}

extension PeptidePlan {
    /// A hand-entered inventory, reduced by whole log entries, independent of amount or unit.
    func remainingDoses(in doses: [PeptideDose]) -> Int? {
        guard let dosesLeft else { return nil }
        let previous = Set(doseIDsAtRefill ?? [])
        let used = doses.filter { $0.product.caseInsensitiveCompare(product) == .orderedSame && !previous.contains($0.inventoryID) }.count
        return max(0, dosesLeft - used)
    }
}

extension PeptideDose {
    var inventoryID: String { requestID ?? serverID ?? id.uuidString }
}
