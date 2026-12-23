import Foundation
import Observation

struct Supplement: Codable, Identifiable, Hashable {
    var id: String               // stable slug, e.g. "creatine"
    var name: String
    var dose: String             // "5 g"
    var timing: String           // "Morning", "With dinner"
    var aliases: [String]
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
}

struct SupplementDose: Codable, Identifiable, Hashable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var supplementID: String
    var day: DayKey
    var time: Date
    var dose: String
}

enum CheckKind: String, Codable, CaseIterable {
    case sleep, energy, soreness, mood, stress
    var title: String { rawValue.capitalized }
}

/// One score (1 = bad, 5 = great) with the words it came from.
struct CheckScore: Codable, Hashable {
    var kind: CheckKind
    var value: Int
    var quote: String?           // the words matched, e.g. "slept badly"
}

struct CheckIn: Codable, Identifiable, Hashable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var day: DayKey
    var time: Date
    var scores: [CheckScore]
    var note: String?
    func score(_ k: CheckKind) -> CheckScore? { scores.first { $0.kind == k } }
}

struct JournalEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var date: Date
    var text: String
}

/// Plan (commandments) checklist, supplements, evening check-ins and the journal.
@Observable
final class CareModel {
    var goals: [Goal] = []
    var goalValues: [GoalValueCheck] = []
    var commandments: [String] = Variant.current.usesLiveData ? [] : Sample.commandments
    var planItemIDs: [String?] = Variant.current.usesLiveData ? [] : Array(repeating: nil, count: Sample.commandments.count)
    /// Commandment indexes ticked, per day.
    var done: [DayKey: Set<Int>] = [:]
    var supplements: [Supplement] = []
    var peptides: [PeptidePlan] = []
    var peptideDoses: [PeptideDose] = []
    var vials: [PeptideVial] = []
    var doses: [SupplementDose] = []
    var checkIns: [CheckIn] = []
    /// Tonight's check-in being filled (by voice feelings or the check-in screen) before it's saved.
    var draft: CheckIn?
    var journal: [JournalEntry] = []
    /// The app clock (set by AppStore), so `eveningCheckInDue` respects "Pretend it's…".
    @ObservationIgnored weak var clock: Clock?

    /// Takes rows off the plan checklist and shifts later ticks down so history stays with the right item.
    func removePlanRows(_ rows: Set<Int>) {
        let keep = commandments.indices.filter { !rows.contains($0) }
        let newIndex = Dictionary(uniqueKeysWithValues: keep.enumerated().map { ($1, $0) })
        commandments = keep.map { commandments[$0] }
        if planItemIDs.count == newIndex.count + rows.count { planItemIDs = keep.map { planItemIDs[$0] } }
        done = done.mapValues { set in Set(set.compactMap { newIndex[$0] }) }
    }

    // MARK: Reading

    weak var todayLayout: TodayLayout?

    /// True from Today's evening start (prototype time) until tonight's check-in is saved. The Do tab (Life B) and Care (Life A) show
    /// `EveningCheckInCard` when this is true.
    var eveningCheckInDue: Bool {
        guard let clock else { return false }
        return todayLayout?.moment(at: clock.now, calendar: clock.calendar) == .evening && checkIn(on: clock.todayKey) == nil
    }

    /// 30 day-marks for a commandment, oldest → newest, ending today (today shows as not-yet when unticked).
    func marks(_ index: Int, clock: Clock, days: Int = 30) -> [DayMark] {
        (0..<days).map { i in
            let key = clock.key(i - days + 1)
            if isDone(index, on: key) { return .hit }
            if i == days - 1 { return .none }
            return done[key] == nil ? .none : .miss
        }
    }

    /// Days ticked in the last `days` (including today).
    func count(_ index: Int, clock: Clock, days: Int = 30) -> Int {
        (0..<days).filter { isDone(index, on: clock.key(-$0)) }.count
    }

    func isDone(_ index: Int, on day: DayKey) -> Bool { done[day]?.contains(index) ?? false }
    @ObservationIgnored private let supplementDays = DerivedValue<[DayKey: [SupplementDose]]>()
    @ObservationIgnored private let peptideDays = DerivedValue<[DayKey: [PeptideDose]]>()

    func doses(on day: DayKey) -> [SupplementDose] {
        supplementDays.read { Dictionary(grouping: doses, by: \.day).mapValues { $0.sorted { $0.time < $1.time } } }[day] ?? []
    }
    func peptideDoses(on day: DayKey) -> [PeptideDose] {
        peptideDays.read { Dictionary(grouping: peptideDoses, by: \.day) }[day] ?? []
    }
    func taken(_ supplementID: String, on day: DayKey) -> SupplementDose? { doses(on: day).first { $0.supplementID == supplementID } }
    func checkIn(on day: DayKey) -> CheckIn? { checkIns.first { $0.day == day } }
    func supplement(_ id: String) -> Supplement? { supplements.first { $0.id == id } }
    /// The supplement a plan item names ("Webber Naturals B12 gummy", "Take creatine"), or nil.
    func planSupplement(_ text: String) -> Supplement? {
        let t = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        guard !t.isEmpty else { return nil }
        return supplements.first { $0.name.lowercased() == t }
            ?? supplements.first { $0.aliases.contains(t) }
            ?? supplements.first { s in t.split(separator: " ").count <= 6 && ([s.name.lowercased()] + s.aliases).contains { $0.count >= 3 && t.contains($0) } }
    }

    // MARK: Writing

    func toggle(_ index: Int, on day: DayKey) {
        var s = done[day] ?? []
        if s.contains(index) { s.remove(index) } else { s.insert(index) }
        done[day] = s
    }

    @discardableResult
    func logDose(_ supplementID: String, dose: String? = nil, day: DayKey, at time: Date) -> SupplementDose {
        let d = SupplementDose(supplementID: supplementID, day: day, time: time, dose: dose ?? supplement(supplementID)?.dose ?? "")
        doses.append(d)
        return d
    }
    func removeDose(_ id: UUID) { doses.removeAll { $0.id == id } }

    /// Merges scores into tonight's draft (newer words win for the same kind).
    func addToDraft(_ scores: [CheckScore], day: DayKey, at time: Date) {
        var d = (draft?.day == day ? draft : nil) ?? CheckIn(day: day, time: time, scores: [])
        for s in scores {
            if let i = d.scores.firstIndex(where: { $0.kind == s.kind }) { d.scores[i] = s } else { d.scores.append(s) }
        }
        d.time = time
        draft = d
    }

    func saveDraft() {
        guard let d = draft else { return }
        checkIns.removeAll { $0.day == d.day }
        checkIns.append(d)
        draft = nil
    }

    @discardableResult
    func addJournal(_ text: String, at date: Date) -> JournalEntry {
        let e = JournalEntry(date: date, text: text)
        journal.append(e)
        return e
    }
    func removeJournal(_ id: UUID) { journal.removeAll { $0.id == id } }
    func setDone(_ index: Int, _ on: Bool, day: DayKey) {
        var s = done[day] ?? []
        if on { s.insert(index) } else { s.remove(index) }
        done[day] = s
    }
    func removeCheckIn(day: DayKey) { checkIns.removeAll { $0.day == day } }

    // MARK: Persistence

    struct Data: Codable {
        var goals: [Goal]? = nil
        var goalValues: [GoalValueCheck]? = nil
        var commandments: [String]
        var planItemIDs: [String?]? = nil
        var done: [DayKey: Set<Int>]
        var supplements: [Supplement]
        var doses: [SupplementDose]
        var peptides: [PeptidePlan]? = nil
        var peptideDoses: [PeptideDose]? = nil
        var vials: [PeptideVial]? = nil
        var checkIns: [CheckIn]
        var draft: CheckIn?
        var journal: [JournalEntry]
    }
    var data: Data { Data(goals: goals, goalValues: goalValues, commandments: commandments, planItemIDs: planItemIDs, done: done, supplements: supplements, doses: doses, peptides: peptides, peptideDoses: peptideDoses, vials: vials, checkIns: checkIns, draft: draft, journal: journal) }
    func load(_ d: Data) {
        goals = d.goals ?? []; goalValues = d.goalValues ?? []
        planItemIDs = d.planItemIDs ?? Array(repeating: nil, count: d.commandments.count)
        commandments = d.commandments; done = d.done; supplements = d.supplements; doses = d.doses
        peptides = d.peptides ?? []; peptideDoses = d.peptideDoses ?? []; vials = d.vials ?? []
        checkIns = d.checkIns; draft = d.draft; journal = d.journal
    }
}

// MARK: Seed

extension CareModel {
    static let seedSupplements: [Supplement] = [
        Supplement(id: "creatine", name: "Creatine", dose: "5 g", timing: "Morning", aliases: ["creatine", "creatine monohydrate"]),
        Supplement(id: "vitamind", name: "Vitamin D3", dose: "2,000 IU", timing: "Morning", aliases: ["vitamin d", "vitamin d3", "d3", "vit d"]),
        Supplement(id: "fishoil", name: "Fish oil", dose: "2 g", timing: "With lunch", aliases: ["fish oil", "omega 3", "omega 3s", "omega"]),
        Supplement(id: "magnesium", name: "Magnesium glycinate", dose: "400 mg", timing: "With dinner", aliases: ["magnesium", "magnesium glycinate", "mag"]),
        Supplement(id: "multi", name: "Multivitamin", dose: "1 tablet", timing: "Morning", aliases: ["multivitamin", "multi", "vitamins"]),
    ]

    func seed(clock: Clock) {
        goals = []; goalValues = []
        commandments = Sample.commandments
        planItemIDs = Array(repeating: nil, count: commandments.count)
        peptides = []; peptideDoses = []; vials = []
        supplements = Self.seedSupplements
        var done: [DayKey: Set<Int>] = [:]
        var doses: [SupplementDose] = []
        var checkIns: [CheckIn] = []
        let hours: [String: (Int, Int)] = ["creatine": (8, 2), "vitamind": (8, 2), "multi": (8, 3), "fishoil": (12, 45), "magnesium": (19, 40)]
        for offset in -20...0 {
            let d = clock.day(offset)
            let key = Clock.key(d)
            let i = Noise.dayIndex(d)
            // Commandments: most days most of them, a few misses.
            var s = Set<Int>()
            for c in 0..<Sample.commandments.count where Noise.rand(i * 11 + c, 4.4) > -0.55 { s.insert(c) }
            if offset < 0 { done[key] = s }
            for sup in Self.seedSupplements {
                let (h, m) = hours[sup.id]!
                let t = clock.calendar.date(bySettingHour: h, minute: m, second: 0, of: d)!
                if offset == 0 && t > clock.real { continue }
                if Noise.rand(i * 7 + sup.id.count, 9.1) < -0.75 { continue }   // occasionally missed
                doses.append(SupplementDose(supplementID: sup.id, day: key, time: t, dose: sup.dose))
            }
            if offset < 0 && offset >= -6 {
                let sleep = 3 + Int((Noise.rand(i, 1.2) * 1.6).rounded())
                let energy = 3 + Int((Noise.rand(i, 2.4) * 1.6).rounded())
                let sore = 3 + Int((Noise.rand(i, 3.6) * 1.4).rounded())
                let quotes: [Int: String] = [1: "awful", 2: "not great", 3: "okay", 4: "good", 5: "great"]
                checkIns.append(CheckIn(day: key, time: clock.calendar.date(bySettingHour: 21, minute: 10, second: 0, of: d)!, scores: [
                    CheckScore(kind: .sleep, value: max(1, min(5, sleep)), quote: "slept \(quotes[max(1, min(5, sleep))]!)"),
                    CheckScore(kind: .energy, value: max(1, min(5, energy)), quote: "energy \(quotes[max(1, min(5, energy))]!)"),
                    CheckScore(kind: .soreness, value: max(1, min(5, sore)), quote: CheckKind.soreness.word(sore).lowercased()),
                ], note: nil))
            }
        }
        self.done = done
        self.doses = doses
        self.checkIns = checkIns
        draft = nil
        journal = [
            JournalEntry(date: clock.at(hour: 21, minute: 20, dayOffset: -1), text: "Long day at work. Ate dinner late but stuck to the plan. Coffee after 2 PM again; going to stop that."),
            JournalEntry(date: clock.at(hour: 21, minute: 5, dayOffset: -3), text: "Squats felt heavy. Slept badly the night before, which probably explains it."),
            JournalEntry(date: clock.at(hour: 20, minute: 50, dayOffset: -6), text: "Good week. Weekly average is moving. Meal prep on Sunday made the week easy."),
        ]
    }
}
