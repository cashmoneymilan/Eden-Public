import SwiftUI

// Pushed Care pages. They work inside any NavigationStack (Life A Care tab, Life B Understand).

struct CareJournalPage: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let entries = store.care.journal.sorted { $0.date > $1.date }
        Page {
            DetailHeader(title: "Journal", subtitle: "\(entries.count) entries · private to this phone").appear()
            JournalList(entries: entries)
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct JournalEntryPage: View {
    var entryID: UUID
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Page {
            if let e = store.care.journal.first(where: { $0.id == entryID }) {
                DetailHeader(title: Clock.format(e.date, "EEEE"), subtitle: "\(Clock.format(e.date, "MMMM d")) · \(Clock.time(e.date))").appear()
                Text(e.text).font(.system(size: 21, design: .serif)).foregroundStyle(look.ink).lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true).appear(0.03)
                if let c = store.care.checkIn(on: Clock.key(e.date)), !c.scores.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeader(title: "That evening's check-in")
                        VStack(spacing: 0) {
                            ForEach(Array(c.scores.enumerated()), id: \.offset) { i, s in
                                ScoreRow(score: s)
                                if i < c.scores.count - 1 { Rule() }
                            }
                        }
                        .padding(.horizontal, 16).relaySurface(radius: 18)
                    }
                }
            } else {
                DetailHeader(title: "Journal", subtitle: "This entry was removed.")
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CheckInHistoryPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let list = store.care.checkIns.sorted { $0.time > $1.time }
        Page {
            DetailHeader(title: "Check-ins", subtitle: "\(list.count) saved · scores quote your words").appear()
            Panel(padding: 16) { CheckInGrid(days: 14) }.appear(0.03)
            ForEach(list) { c in
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: store.clock.relativeDay(c.time), detail: Clock.time(c.time))
                    VStack(spacing: 0) {
                        ForEach(Array(c.scores.enumerated()), id: \.offset) { i, s in
                            ScoreRow(score: s)
                            if i < c.scores.count - 1 { Rule() }
                        }
                        if c.scores.isEmpty {
                            Text("No scores, only a journal entry.").font(TypeScale.label).foregroundStyle(look.mute)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                        }
                    }
                    .padding(.horizontal, 16).relaySurface(radius: 18)
                }
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CareSupplementsPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let care = store.care
        Page {
            DetailHeader(title: "Supplements", subtitle: store.clock.dayTitle).appear()
            SupplementChecklistPanel().appear(0.03)
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Last 30 days")
                Panel {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(care.supplements) { s in
                            let marks: [DayMark] = (0..<30).map { i in
                                let key = store.clock.key(i - 29)
                                if care.taken(s.id, on: key) != nil { return .hit }
                                return i == 29 ? .none : .miss
                            }
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(s.name).font(TypeScale.secondary).foregroundStyle(look.ink)
                                    Spacer()
                                    Text("\(marks.filter { $0 == .hit }.count) of 30").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute)
                                }
                                RoutineBars(marks: marks, height: 14)
                            }
                        }
                    }
                }
                if !store.usesLiveData {
                    Text("The sample history starts 21 days ago, so earlier days are empty.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                }
            }
            .id("supplement-history")
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SupplementChecklistPanel: View {
    var body: some View {
        Panel(padding: 16) { SupplementChecklist() }
    }
}

struct CarePeptidesPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var editingSupplements = false

    var body: some View {
        let supplements = store.care.supplements
        let taken = supplements.filter { store.care.taken($0.id, on: store.todayKey) != nil }.count
        Page(spacing: 22) {
            PeptideSection()

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    SectionHeader(title: "Supplements", detail: "\(taken) of \(supplements.count) today")
                    Button("Edit") { editingSupplements = true }
                        .font(TypeScale.body).foregroundStyle(look.accentInk).buttonStyle(.plain)
                        .padding(.trailing, 4)
                        .accessibilityLabel("Edit supplements")
                }
                SupplementChecklistPanel()
            }
        }
        .sheet(isPresented: $editingSupplements) {
            LBSheet {
                Page(spacing: 18) {
                    DetailHeader(title: "Edit supplements")
                    OBSupplementsStep()
                }
            }
            .protoSheet(look, store: store).presentationDetents([.large])
        }
    }
}
