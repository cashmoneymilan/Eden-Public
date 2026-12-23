import SwiftUI
import Observation

// What Today shows, in his order (the user, 2026-10-12: "Edit Today should be capable of having any piece of
// information on it"). One persistent layout on this iPhone: Life's own cards, anything he added from the catalog,
// and his pins (which now stay until he unpins them). Two orders, daytime and evening, switching at the evening start
// he sets. Hide is today only; − in Edit Today is for good. Coach may suggest a change, always as a card he approves.

enum TodayMoment: String, Codable, CaseIterable, Identifiable {
    case day, evening
    var id: String { rawValue }
    var title: String { self == .day ? "Daytime" : "Evening" }
}

struct TodayCard: Codable, Hashable, Identifiable {
    enum Kind: Codable, Hashable {
        case brief, checkIns, plan, bodyPair, nutrition, sleep, heart, weight, tonight, eveningCheckIn, pattern, tomorrow
        case supplements, peptide, groceries, goals, recoveryDrivers
        case goal(String)
        case metric(Metric, style: MetricStyle, days: Int)
        /// A pinned Coach answer, by its block name in `LNRecipeStore`.
        case pin(String)
    }
    enum MetricStyle: String, Codable, CaseIterable, Identifiable {
        case number, chart, both
        var id: String { rawValue }
        var title: String { self == .number ? "Number" : self == .chart ? "Chart" : "Both" }
    }
    enum Source: String, Codable { case life, you, pinned }

    var id: String
    var kind: Kind
    var title: String
    var source: Source
    /// Shows only when today's value is outside his normal (body metrics).
    var onlyWhenUnusual = false

    var metric: Metric? { if case .metric(let m, _, _) = kind { return m }; return nil }
}

struct TodayLayoutState: Codable, Equatable {
    var cards: [TodayCard]
    var day: [String]
    var evening: [String]
    /// Minutes after midnight when Today switches to the evening order.
    var eveningStart = 20 * 60
    var coachSuggests = true
    /// Cards hidden for one day ("Hide"); also what Coach's "you keep hiding this" suggestion reads.
    var hidden: [DayKey: [String]] = [:]
    var dismissedSuggestions: [String: Date] = [:]

    static let life: [TodayCard] = [
        .init(id: "brief", kind: .brief, title: "Morning brief", source: .life),
        .init(id: "checkins", kind: .checkIns, title: "Check-ins", source: .life),
        .init(id: "plan", kind: .plan, title: "Plan", source: .life),
        .init(id: "body", kind: .bodyPair, title: "Recovery and strain", source: .life),
        .init(id: "evening-checkin", kind: .eveningCheckIn, title: "Evening check-in", source: .life),
        .init(id: "tonight", kind: .tonight, title: "Tonight", source: .life),
        .init(id: "tomorrow", kind: .tomorrow, title: "Tomorrow", source: .life),
    ]
    static let standard = TodayLayoutState(cards: life, day: ["brief", "checkins", "plan", "body"],
                                           evening: ["checkins", "evening-checkin", "plan", "tonight", "tomorrow"])

    func order(_ m: TodayMoment) -> [String] { m == .day ? day : evening }
    mutating func setOrder(_ m: TodayMoment, _ ids: [String]) { if m == .day { day = ids } else { evening = ids } }
    func card(_ id: String) -> TodayCard? { cards.first { $0.id == id } }
}

@MainActor @Observable
final class TodayLayout {
    private(set) var state: TodayLayoutState
    @ObservationIgnored private let defaults: UserDefaults?
    static let key = "today.layout.v1"

    init(defaults: UserDefaults? = LaunchArgs.has("--engine-demo") ? nil : .standard) {
        self.defaults = defaults
        state = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(TodayLayoutState.self, from: $0) } ?? .standard
    }

    private func save(_ s: TodayLayoutState) {
        state = s
        if let data = try? JSONEncoder().encode(s) { defaults?.set(data, forKey: Self.key) }
    }
    func restore(_ s: TodayLayoutState) { save(s) }

    // MARK: Reading

    func moment(at now: Date, calendar: Calendar) -> TodayMoment {
        let m = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        return m >= state.eveningStart ? .evening : .day
    }
    /// The cards Today shows now, in order, without the ones hidden today.
    func visible(_ m: TodayMoment, day: DayKey) -> [TodayCard] {
        let hidden = Set(state.hidden[day] ?? [])
        return state.order(m).compactMap { state.card($0) }.filter { !hidden.contains($0.id) }
    }
    func hiddenCards(day: DayKey) -> [TodayCard] { (state.hidden[day] ?? []).compactMap { state.card($0) } }
    func contains(_ kind: TodayCard.Kind) -> Bool { state.cards.contains { $0.kind == kind } }
    func isOn(_ id: String, _ m: TodayMoment) -> Bool { state.order(m).contains(id) }

    // MARK: Editing

    /// Adds a card (or updates one with the same id) to the given moments, at the end.
    func add(_ card: TodayCard, to moments: Set<TodayMoment>) {
        var s = state
        if let i = s.cards.firstIndex(where: { $0.id == card.id }) { s.cards[i] = card } else { s.cards.append(card) }
        for m in TodayMoment.allCases {
            var o = s.order(m)
            if moments.contains(m) { if !o.contains(card.id) { o.append(card.id) } } else { o.removeAll { $0 == card.id } }
            s.setOrder(m, o)
        }
        save(s)
    }

    /// Takes a card off one moment's Today for good. A card in neither order is forgotten (Life's own cards stay
    /// known, so Reset and the catalog can bring them back).
    func remove(_ id: String, from m: TodayMoment) {
        var s = state
        s.setOrder(m, s.order(m).filter { $0 != id })
        if !s.day.contains(id), !s.evening.contains(id), s.card(id)?.source != .life { s.cards.removeAll { $0.id == id } }
        save(s)
    }

    func move(_ m: TodayMoment, from: IndexSet, to: Int) {
        var s = state
        var o = s.order(m)
        o.move(fromOffsets: from, toOffset: to)
        s.setOrder(m, o)
        save(s)
    }

    func hide(_ id: String, day: DayKey) {
        var s = state
        var h = s.hidden[day] ?? []
        if !h.contains(id) { h.append(id) }
        s.hidden[day] = h
        // Keep two weeks: enough for the "you keep hiding this" suggestion.
        let keep = s.hidden.keys.sorted().suffix(14)
        s.hidden = s.hidden.filter { keep.contains($0.key) }
        save(s)
    }
    func showHidden(day: DayKey) { var s = state; s.hidden[day] = nil; save(s) }

    func setEveningStart(_ minutes: Int) { var s = state; s.eveningStart = max(12 * 60, min(23 * 60 + 30, minutes)); save(s) }
    func setCoachSuggests(_ on: Bool) { var s = state; s.coachSuggests = on; save(s) }
    func dismissSuggestion(_ id: String, now: Date) { var s = state; s.dismissedSuggestions[id] = now; save(s) }

    /// Life's layout again. Pins and cards he added stay known but go back to the end of the lists.
    func reset() {
        var s = TodayLayoutState.standard
        s.eveningStart = state.eveningStart; s.coachSuggests = state.coachSuggests
        s.dismissedSuggestions = state.dismissedSuggestions
        for c in state.cards where c.source != .life {
            s.cards.append(c); s.day.append(c.id); s.evening.append(c.id)
        }
        save(s)
    }

    /// Keeps a card per pinned answer: new pins go on both orders, unpinned ones leave.
    func syncPins(_ pins: [(name: String, label: String)]) {
        var s = state
        let ids = Set(pins.map { "pin:" + $0.name })
        var changed = false
        for p in pins {
            let id = "pin:" + p.name
            if let i = s.cards.firstIndex(where: { $0.id == id }) {
                if s.cards[i].title != p.label { s.cards[i].title = p.label; changed = true }
                continue
            }
            s.cards.append(.init(id: id, kind: .pin(p.name), title: p.label, source: .pinned))
            s.day.append(id); s.evening.append(id)
            changed = true
        }
        let gone = s.cards.filter { $0.source == .pinned && !ids.contains($0.id) }.map(\.id)
        if !gone.isEmpty {
            s.cards.removeAll { gone.contains($0.id) }
            s.day.removeAll { gone.contains($0) }; s.evening.removeAll { gone.contains($0) }
            changed = true
        }
        if changed { save(s) }
    }
}

// MARK: Coach suggestions

struct TodaySuggestion: Identifiable, Equatable {
    enum Change: Equatable { case remove(String, TodayMoment), add(TodayCard) }
    var id: String
    var text: String
    var row: String
    var old: String
    var new: String
    var change: Change
}

enum TodaySuggestions {
    static let hideDays = 4, askDays = 3, window = 7, quietFor: TimeInterval = 30 * 86_400

    /// At most one suggestion: a card he keeps hiding, or a number he keeps asking Coach about.
    static func next(_ s: TodayLayoutState, moment: TodayMoment, recentDays: [DayKey],
                     askedMetrics: [Metric: Set<DayKey>], now: Date) -> TodaySuggestion? {
        guard s.coachSuggests else { return nil }
        let days = Set(recentDays)
        func quiet(_ id: String) -> Bool { s.dismissedSuggestions[id].map { now.timeIntervalSince($0) < quietFor } ?? false }
        for id in s.order(moment) {
            guard let card = s.card(id) else { continue }
            let n = s.hidden.filter { days.contains($0.key) && $0.value.contains(id) }.count
            let sid = "hide.\(id).\(moment.rawValue)"
            if n >= hideDays, !quiet(sid) {
                let when = moment == .day ? "daytime" : "evening"
                return .init(id: sid, text: "You've hidden \(card.title) on \(n) of the last \(window) days. Take it off your \(when) Today?",
                             row: "\(card.title) · \(when)", old: "On", new: "Off", change: .remove(id, moment))
            }
        }
        for (metric, asked) in askedMetrics.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let n = asked.intersection(days).count
            let sid = "ask.\(metric.rawValue)"
            guard n >= askDays, !quiet(sid), !s.cards.contains(where: { $0.metric == metric }) else { continue }
            let card = TodayCard(id: "metric:\(metric.rawValue)", kind: .metric(metric, style: .chart, days: 30),
                                 title: metric.title, source: .you)
            return .init(id: sid, text: "You've asked about \(metric.title.lowercased()) on \(n) days this week. Keep it on Today?",
                         row: "\(metric.title) · 30-day chart", old: "Off", new: "On", change: .add(card))
        }
        return nil
    }
}

extension AppStore {
    func isEvening(at date: Date) -> Bool { todayLayout.moment(at: date, calendar: clock.calendar) == .evening }

    /// The last `n` days including today, newest first.
    func recentDays(_ n: Int) -> [DayKey] { (0..<n).map { clock.key(-$0) } }

    /// Which metrics Coach charted or listed for him, by day (last week).
    func askedMetrics(days: [DayKey]) -> [Metric: Set<DayKey>] {
        var out: [Metric: Set<DayKey>] = [:]
        for day in days {
            for m in chat.ltMessages(on: day) where m.role == .assistant {
                for b in m.blocks {
                    let ms: [Metric]
                    switch b {
                    case .chart(let c): ms = [c.metric]
                    case .table(let t): ms = t.metrics
                    case .metricRow(let r): ms = r.metrics
                    default: ms = []
                    }
                    for metric in ms { out[metric, default: []].insert(day) }
                }
            }
        }
        return out
    }

    /// Today's value sits outside his normal (mean ± 1 sd of the 30 days before). nil when there isn't enough data.
    func isUnusual(_ m: Metric) -> Bool? {
        guard let v = metricValue(m, on: todayKey)?.value ?? (m.isFood ? nil : lbBodyToday.flatMap { metricValue(m, on: $0.day)?.value }) else { return nil }
        let range: BodyNormal?
        switch m {
        case .hrv: range = normalRange { $0.hrv }
        case .rhr: range = normalRange { $0.rhr }
        default: range = BodyNormal(values: (1...30).compactMap { metricValue(m, on: clock.key(-$0))?.value })
        }
        return range.map { $0.note(v) != "usual" }
    }
}

// MARK: Catalog

/// Everything Life can put on Today, grouped for Add to Today.
struct TodayCatalogItem: Identifiable {
    var group: String
    var card: TodayCard
    var detail: String
    var symbol: String
    var id: String { card.id }
    var isMetric: Bool { card.metric != nil }
}

enum TodayCatalog {
    static let groups = ["Today", "Body", "Food", "Training and care", "Goals"]

    @MainActor static func items(_ store: AppStore) -> [TodayCatalogItem] {
        func life(_ id: String) -> TodayCard { TodayLayoutState.life.first { $0.id == id }! }
        func card(_ id: String, _ kind: TodayCard.Kind, _ title: String) -> TodayCard { .init(id: id, kind: kind, title: title, source: .you) }
        func metric(_ m: Metric, _ style: TodayCard.MetricStyle = .chart) -> TodayCatalogItem {
            .init(group: m.isFood ? "Food" : "Body", card: card("metric:\(m.rawValue)", .metric(m, style: style, days: 30), m.title),
                  detail: m.isFood ? "Today against your target, or a chart" : "Today vs your normal, or a chart", symbol: m.symbol)
        }
        var out: [TodayCatalogItem] = [
            .init(group: "Today", card: life("brief"), detail: "Last night and today's priorities", symbol: "sun.max"),
            .init(group: "Today", card: life("checkins"), detail: "Only when something's open", symbol: "bubble.left"),
            .init(group: "Today", card: life("plan"), detail: "Ticks itself from your data", symbol: "checklist"),
            .init(group: "Today", card: life("body"), detail: "WHOOP, side by side", symbol: "bolt.heart"),
            .init(group: "Today", card: card("nutrition", .nutrition, "Nutrition"), detail: "Calories and macros against your targets", symbol: "fork.knife"),
            .init(group: "Today", card: life("evening-checkin"), detail: "Sleep, energy, soreness, mood, stress", symbol: "moon.stars"),
            .init(group: "Today", card: life("tonight"), detail: "Wind down and lights out", symbol: "bed.double"),
            .init(group: "Today", card: life("tomorrow"), detail: "Tomorrow's lift with last time's numbers", symbol: "calendar"),
            .init(group: "Body", card: card("sleep", .sleep, "Sleep"), detail: "Last night, stages and your normal", symbol: "moon"),
            .init(group: "Body", card: card("heart", .heart, "Heart"), detail: "HRV and resting heart rate", symbol: "waveform.path.ecg"),
            .init(group: "Body", card: card("weight", .weight, "Weight"), detail: "7-day average and this week", symbol: "scalemass"),
            .init(group: "Body", card: card("recovery-drivers", .recoveryDrivers, "Roots"), detail: "What moves your recovery. Habits alongside next-morning WHOOP recovery", symbol: "chart.bar.xaxis"),
            .init(group: "Body", card: card("pattern", .pattern, "Bedtime pattern"), detail: "When there's a pattern in your nights", symbol: "chart.dots.scatter"),
        ]
        out += [Metric.hrv, .rhr, .recovery, .sleep, .strain, .steps, .burned, .weight, .spo2, .respRate, .skinTemp].map { metric($0) }
        out += [Metric.calories, .protein, .carbs, .fat].map { metric($0, .number) }
        out += [
            .init(group: "Food", card: card("groceries", .groceries, "Groceries to buy"), detail: "\(store.groceries.needed.count) on the list", symbol: "basket"),
            .init(group: "Training and care", card: card("supplements", .supplements, "Supplements"), detail: "Tick them as you take them", symbol: "pills"),
            .init(group: "Training and care", card: card("peptide", .peptide, "Peptides"), detail: "Next dose and what's left in the vial", symbol: "syringe"),
            .init(group: "Goals", card: card("goals", .goals, "Your goals"), detail: "\(store.care.goals.count) goals", symbol: "target"),
        ]
        out += store.care.goals.map { g in
            .init(group: "Goals", card: card("goal:\(g.id)", .goal(g.id), g.title), detail: "Progress today", symbol: "target")
        }
        return out
    }

    static func matches(_ item: TodayCatalogItem, _ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        let words = [item.card.title, item.detail, item.group, item.card.metric?.rawValue ?? ""].joined(separator: " ").lowercased()
        return q.split(separator: " ").allSatisfy { words.contains($0) }
    }
}
