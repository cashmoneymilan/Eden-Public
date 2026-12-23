import SwiftUI

/// Life A · Care: the plan as a checklist (E1: commandments in serif, tap to tick, 30-day bars), the evening
/// check-in from 8 PM (E2), supplements, check-in scores and the journal.
struct CareTab: View {
    var scrollTarget: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let care = store.care
        let today = store.clock.todayKey
        let ticked = care.done[today]?.count ?? 0
        Page(scrollTarget: scrollTarget) {
            PageHeader(title: "Care", subtitle: "\(store.clock.dayTitle) · \(ticked) of \(care.commandments.count) ticked", source: .checkIn).askContext(store.careAskContext).appear()

            if care.eveningCheckInDue {
                EveningCheckInCard().appear(0.02)
            } else if let c = care.checkIn(on: today) {
                TonightSaved(checkIn: c).appear(0.02)
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "My plan", detail: "today · tap to tick")
                Panel(padding: 16) { CarePlanChecklist() }
            }
            .appear(0.03)

            PeptideSection().id("peptides")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "Supplements", detail: "today")
                    NavigationLink { CareSupplementsPage() } label: { Text("30 days").font(.system(size: 15)).foregroundStyle(look.accentInk) }
                        .padding(.trailing, 4)
                }
                Panel(padding: 16) { SupplementChecklist() }
            }
            .id("supplements")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "Check-ins", detail: "last 7 days")
                    NavigationLink { CheckInHistoryPage() } label: { Text("See all").font(.system(size: 15)).foregroundStyle(look.accentInk) }
                        .padding(.trailing, 4)
                }
                Panel(padding: 16) { CheckInGrid(days: 7) }
            }
            .id("checkins")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "Journal", detail: "\(care.journal.count) entries")
                    NavigationLink { CareJournalPage() } label: { Text("See all").font(.system(size: 15)).foregroundStyle(look.accentInk) }
                        .padding(.trailing, 4)
                }
                JournalList(entries: Array(care.journal.sorted { $0.date > $1.date }.prefix(2)))
            }
            .id("journal")
        }
        .navigationDestination(isPresented: $demoPush) { demoPage }
        .task {
            if let v = LaunchArgs.value("--push"), ["journal", "entry", "checkins", "supplements"].contains(v), !demoPushed { demoPushed = true; try? await Task.sleep(for: .milliseconds(600)); demoPush = true }
        }
    }

    @State private var demoPush = false
    @State private var demoPushed = false

    /// `--push journal|entry|checkins|supplements` opens a page (screenshots).
    @ViewBuilder var demoPage: some View {
        let v = LaunchArgs.value("--push") ?? ""
        if v == "journal" { CareJournalPage() }
        else if v == "entry", let e = store.care.journal.max(by: { $0.date < $1.date }) { JournalEntryPage(entryID: e.id) }
        else if v == "checkins" { CheckInHistoryPage() }
        else if v == "supplements" { CareSupplementsPage() }
        else { EmptyView() }
    }
}

/// After tonight's check-in is saved.
struct TonightSaved: View {
    var checkIn: CheckIn
    @Environment(\.look) var look
    var body: some View {
        Panel(padding: 16) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
                Text("Tonight's check-in is saved").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text(Clock.time(checkIn.time)).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
            }
            if !checkIn.scores.isEmpty {
                Text(checkIn.scores.map { "\($0.kind.title) \($0.kind.word($0.value).lowercased())" }.joined(separator: " · "))
                    .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 6)
            }
        }
    }
}

// MARK: Plan checklist (E1)

struct CarePlanChecklist: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let care = store.care
        let today = store.clock.todayKey
        VStack(alignment: .leading, spacing: 0) {
            ForEach(care.commandments.indices, id: \.self) { i in
                let done = care.isDone(i, on: today)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { store.chat.perform(.tickPlan(index: i, on: !done)) }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(roman(i + 1)).font(.system(size: 13, design: .serif)).foregroundStyle(look.faint)
                                .frame(width: 26, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(care.commandments[i]).font(TypeScale.serifBody).foregroundStyle(look.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let hint = hint(i) { Text(hint).font(TypeScale.caption).foregroundStyle(look.mute) }
                            }
                            Spacer(minLength: 8)
                            TickCircle(on: done).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                        }
                        HStack(spacing: 8) {
                            RoutineBars(marks: care.marks(i, clock: store.clock), height: 12)
                            Text("\(care.count(i, clock: store.clock))/30").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                                .fixedSize()
                        }
                        .padding(.leading, 38)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: done)
                .accessibilityLabel(care.commandments[i])
                .accessibilityValue(done ? "Ticked" : "Not ticked")
                if i < care.commandments.count - 1 { Rule(inset: 38) }
            }
        }
    }

    /// Today's numbers from the store, where one exists. Information only; ticking stays his call.
    func hint(_ i: Int) -> String? {
        let day = store.clock.todayKey
        switch i {
        case 0: return "\(Int(store.food.totals(on: day).protein.rounded())) / \(Int(store.targets(for: day).proteinFloor)) g logged today"
        case 1: return store.body.today.map { String(format: "Last night %.1f h", $0.sleepHours) }
        case 2: return store.body.today.map { "\(Fmt.int(Double($0.steps))) steps so far" }
        case 3: return "\(store.training.sessions(inWeekEnding: store.clock.today)) sessions in the last 7 days"
        case 4: return store.body.weighIns.first { $0.day == day }.map { "Weighed in at \(Clock.time($0.time))" }
        default: return nil
        }
    }

    func roman(_ n: Int) -> String { ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"][min(11, n - 1)] }
}

struct TickCircle: View {
    var on: Bool
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            Circle().strokeBorder(on ? .clear : look.faint, lineWidth: 1.5)
            if on {
                Circle().fill(look.accent)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent)
            }
        }
        .frame(width: 24, height: 24)
    }
}

// MARK: Supplements

struct SupplementChecklist: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let care = store.care
        let day = store.clock.todayKey
        VStack(spacing: 0) {
            ForEach(Array(care.supplements.enumerated()), id: \.element.id) { i, s in
                let taken = care.taken(s.id, on: day)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        if let taken { store.chat.perform(.removeDose(taken.id)) } else { store.chat.perform(.logDose(supplementID: s.id, dose: nil)) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        TickCircle(on: taken != nil)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(TypeScale.body).foregroundStyle(look.ink)
                            Text("\(taken?.dose ?? s.dose) · \(s.timing.lowercased())").font(TypeScale.label).foregroundStyle(look.mute)
                        }
                        Spacer()
                        Text(taken.map { Clock.time($0.time) } ?? "Not yet").font(TypeScale.label.monospacedDigit())
                            .foregroundStyle(taken == nil ? look.faint : look.ink)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: taken != nil)
                if i < care.supplements.count - 1 { Rule(inset: 36) }
            }
            Text("Only what you tick counts. Scheduled isn't the same as taken.")
                .font(TypeScale.caption).foregroundStyle(look.faint).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        }
    }
}

// MARK: Check-in scores

/// Days × scores. Blank where nothing was said.
struct CheckInGrid: View {
    var days: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    let kinds: [CheckKind] = [.sleep, .energy, .soreness, .mood, .stress]

    var body: some View {
        let rows = (0..<days).map { store.clock.day(-$0) }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(kinds, id: \.self) { k in
                    Text(k == .soreness ? "Sore" : k.title).font(TypeScale.caption).foregroundStyle(look.faint).frame(width: 46)
                }
            }
            .padding(.bottom, 6)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, d in
                let c = store.care.checkIn(on: Clock.key(d))
                HStack(spacing: 0) {
                    Text(store.clock.relativeDay(d)).font(TypeScale.label).foregroundStyle(c == nil ? look.faint : look.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(kinds, id: \.self) { k in
                        Group {
                            if let s = c?.score(k) {
                                Text("\(s.value)").font(.system(size: 16, design: .serif).monospacedDigit())
                                    .foregroundStyle(s.value <= 2 ? look.amber : look.ink)
                            } else {
                                Text("–").font(TypeScale.label).foregroundStyle(look.faint)
                            }
                        }
                        .frame(width: 46)
                    }
                }
                .padding(.vertical, 8)
                if i < rows.count - 1 { Rule() }
            }
            Text("1 is worst, 5 is best for each. Soreness 5 means not sore.")
                .font(TypeScale.caption).foregroundStyle(look.faint).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        }
    }
}

// MARK: Journal

struct JournalList: View {
    var entries: [JournalEntry]
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                NavigationLink { JournalEntryPage(entryID: e.id) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(Clock.format(e.date, "EEEE, MMMM d")) · \(Clock.time(e.date))").font(TypeScale.caption).foregroundStyle(look.faint)
                        Text(e.text).font(TypeScale.serifBody).foregroundStyle(look.ink).lineSpacing(3).lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < entries.count - 1 { Rule() }
            }
            if entries.isEmpty {
                Text("Nothing yet. Wind-down adds an entry in your words.")
                    .font(TypeScale.secondary).foregroundStyle(look.mute).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 4)
    }
}
