import SwiftUI

// Life Next's home (the user, 2026-10-12): Today holds the day's cards in his order; the conversation lives in the
// Coach sheet. Design: docs/design/today-coach/today-coach-split.html (1, 4) and today-customize.html (4, 5).

/// The cards under the strip: Fresh start, a running workout, Coach's suggestion, then the layout for this moment.
struct TodayHome: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var layout: TodayLayout
    var askCoach: (String) -> Void
    var openPage: (LTPage) -> Void
    var openEdit: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins
    @Environment(\.look) var look
    @AppStorage("fs.done.v1") private var freshStartDone = false
    @State private var confirmResume = false

    var body: some View {
        let day = store.todayKey
        let moment = layout.moment(at: store.now, calendar: store.clock.calendar)
        let cards = layout.visible(moment, day: day).filter { TodayCardRules.shows($0, store: store, pins: pins) }
        VStack(alignment: .leading, spacing: 22) {
            if store.live?.queueUnreadable == true {
                // Saving paused for two days without anyone noticing (Oct 2026); say it where he looks.
                Panel(padding: 14) {
                    Label("Saving is paused on this iPhone", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.amber)
                    Text("Your changes are kept here but haven't reached Life's server. An old sync file couldn't be read, so Life stopped sending to be safe.")
                        .font(typeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    Button("Resume saving") { confirmResume = true }
                        .buttonStyle(.plain).font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk).padding(.top, 8)
                }
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.amber.opacity(0.5), lineWidth: 1))
            }
            if NDScheduler.enabled, let kind = NDScheduler.shared.learning.pauses.questions.first {
                Panel(padding: 16) {
                    Text("\(kind.title) paused").font(typeScale.body).foregroundStyle(look.ink)
                    Text("You haven’t used the last three reminders. Keep this one paused?")
                        .font(typeScale.secondary).foregroundStyle(look.mute).padding(.top, 4)
                    HStack(spacing: 10) {
                        Button("Keep paused") { NDScheduler.shared.decide(kind, resume: false, store: store) }
                            .buttonStyle(RelayButton(kind: .secondary, full: true))
                        Button("Turn back on") { NDScheduler.shared.decide(kind, resume: true, store: store) }
                            .buttonStyle(RelayButton(kind: .accent, full: true))
                    }.padding(.top, 12)
                }
            }
            if !freshStartDone && (store.hasRealRecords || LTShell.sampleReview) { FreshStartBanner() }
            if let w = store.training.active {
                VStack(alignment: .leading, spacing: 12) {
                    LBProvenance(text: "\(w.name) · started \(Clock.time(w.start)) · say each set or tap it")
                    WorkoutCardBlock(spec: WorkoutCardSpec(routine: w.name))
                }
            }
            if let s = suggestion(moment) { TodaySuggestionCard(suggestion: s, layout: layout) }
            ForEach(cards) { card in
                TodayCardFrame(card: card, moment: moment, layout: layout) {
                    TodayCardContent(card: card, askCoach: askCoach, openPage: openPage)
                }
                .id(card.id)
                .transition(.opacity)
            }
            if cards.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nothing on Today right now.").font(typeScale.body).foregroundStyle(look.mute)
                    Button("Edit Today", action: openEdit).buttonStyle(.plain).font(typeScale.secondary).foregroundStyle(look.accentInk)
                }
                .padding(.horizontal, 4)
            }
            let hidden = layout.hiddenCards(day: day)
            if !hidden.isEmpty {
                HStack(spacing: 6) {
                    Text("Hidden today: \(hidden.map(\.title).joined(separator: ", "))").font(typeScale.caption).foregroundStyle(look.faint)
                        .lineLimit(1)
                    Spacer()
                    Button("Show again") { withAnimation(reduceMotion ? nil : .snappy) { layout.showHidden(day: day) } }
                        .buttonStyle(.plain).font(typeScale.label).foregroundStyle(look.accentInk)
                }
                .padding(.horizontal, 4)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: cards.map(\.id))
        .confirmationDialog("Resume saving?", isPresented: $confirmResume, titleVisibility: .visible) {
            Button("Resume saving") {
                Task {
                    await store.live?.resetLocalCache(includingQueue: true)
                    store.liveWriter?.resume()
                }
            }
        } message: {
            Text("The unreadable sync file is discarded; anything only it held is lost. Everything you've changed since is kept and sent now.")
        }
    }

    func suggestion(_ moment: TodayMoment) -> TodaySuggestion? {
        let days = store.recentDays(TodaySuggestions.window)
        return TodaySuggestions.next(layout.state, moment: moment, recentDays: days,
                                     askedMetrics: store.askedMetrics(days: days), now: store.now)
    }
}

// MARK: Card chrome

/// "Plan · for this afternoon … Hide" over a card. Hide is today only; the menu also takes it off Today for good.
struct TodayCardFrame<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var card: TodayCard
    var moment: TodayMoment
    var layout: TodayLayout
    @ViewBuilder var content: Content
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EdenAdaptiveRow(alignment: .firstTextBaseline, spacing: 5) {
                Text(card.title).font(typeScale.label).foregroundStyle(look.mute).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                Text("· " + source).font(typeScale.caption).foregroundStyle(look.faint).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                Spacer(minLength: 8)
                Menu {
                    Button("Hide for today", systemImage: "eye.slash") { hide() }
                    if card.source == .pinned {
                        Button("Unpin", systemImage: "pin.slash", role: .destructive) { unpin() }
                    } else {
                        Button("Take off \(moment == .day ? "daytime" : "evening") Today", systemImage: "minus.circle", role: .destructive) {
                            withAnimation(reduceMotion ? nil : .snappy) { layout.remove(card.id, from: moment) }
                        }
                    }
                } label: {
                    Text(card.source == .pinned ? "Unpin" : "Hide").font(typeScale.label).foregroundStyle(look.accentInk)
                        .frame(minHeight: 28).edenTapTarget(height: 28)
                } primaryAction: {
                    card.source == .pinned ? unpin() : hide()
                }
                .accessibilityLabel(card.source == .pinned ? "Unpin \(card.title)" : "Hide \(card.title) for today")
                .accessibilityHint("Options are available in Actions")
                .accessibilityActions {
                    Button("Hide for today") { hide() }
                    if card.source == .pinned {
                        Button("Unpin") { unpin() }
                    } else {
                        Button("Remove from Today") {
                            withAnimation(reduceMotion ? nil : .snappy) { layout.remove(card.id, from: moment) }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            content
        }
    }

    var source: String {
        switch card.source {
        case .pinned: return "pinned by you"
        case .you: return "added by you"
        case .life:
            if moment == .evening { return "for tonight" }
            return store.clock.hour < 12 ? "for this morning" : "for this afternoon"
        }
    }
    func hide() { withAnimation(reduceMotion ? nil : .snappy) { layout.hide(card.id, day: store.todayKey) } }
    func unpin() {
        guard case .pin(let name) = card.kind else { return }
        withAnimation(reduceMotion ? nil : .snappy) {
            pins.apply(.remove(name), time: store.clock.now, why: "Unpinned \(card.title)")
            layout.syncPins(pins.pinnedBlocks.map { ($0.name, $0.label) })
        }
    }
}

/// Whether a card has anything to show now (a card with nothing to say isn't drawn, header included).
enum TodayCardRules {
    @MainActor static func shows(_ card: TodayCard, store: AppStore, pins: LNRecipeStore) -> Bool {
        if card.onlyWhenUnusual, let m = card.metric, store.isUnusual(m) != true { return false }
        switch card.kind {
        case .checkIns:
            let open = !OpenItems.forDisplay(store: store, now: store.now).filter { !$0.backlog }.isEmpty
            return open || CheckInSlot.allCases.contains { store.openItemPrefs.shown.contains(store.todayKey + "." + $0.rawValue) }
        case .pattern: return LBBedtimePattern.find(store) != nil
        case .pin(let name): return pins.current.blocks.contains { $0.name == name }
        case .goal(let id): return store.care.goal(id) != nil
        case .peptide: return !store.care.peptides.isEmpty
        case .supplements: return !store.care.supplements.isEmpty
        default: return true
        }
    }
}

// MARK: Card content

struct TodayCardContent: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var card: TodayCard
    var askCoach: (String) -> Void = { _ in }
    var openPage: (LTPage) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins
    @Environment(\.look) var look
    @Environment(\.openDrill) var openDrill
    @State private var goalSheet: String?

    var body: some View {
        content
            .sheet(item: Binding(get: { goalSheet.map(LBPlanGoalID.init) }, set: { goalSheet = $0?.id })) { g in
                GoalSheet(goalID: g.id).protoSheet(look, store: store).presentationDetents([.large])
            }
    }

    @ViewBuilder var content: some View {
        switch card.kind {
        case .brief: TodayBriefCard(askCoach: askCoach).plusGated("Daybreak", store: store)
        case .checkIns: LTCheckInCard(slot: store.clock.hour >= 17 ? .evening : .midday, title: "Eden").padding(14).relaySurface(radius: 20)
        case .plan: LBPlanBlock()
        case .bodyPair:
            VStack(alignment: .leading, spacing: 10) {
                if let last = store.whoopSilentSince {
                    Label("No WHOOP data since \(store.whoopSilenceLabel(last)). It may need charging or a sync.", systemImage: "battery.25")
                        .font(typeScale.label).foregroundStyle(look.amber)
                }
                LCBodyPair()
            }
        case .nutrition: LTNutritionPanel { openDrill(.init(page: .food_day, day: store.todayKey)) }
        case .sleep: SleepPanel()
        case .heart: HeartPanel()
        case .weight: BodyLine()
        case .tonight: TonightPanel()
        case .eveningCheckIn: LBCheckInBlock()
        case .pattern: LBPatternCard()
        case .recoveryDrivers: RecoveryDriversCard().plusGated("Roots", store: store)
        case .tomorrow: LBTomorrowPlan()
        case .supplements: TodaySupplementsCard()
        case .peptide: TodayPeptideCard { openPage(.peptides) }
        case .groceries: TodayGroceriesCard { openPage(.groceries) }
        case .goals: GoalsBlock()
        case .goal(let id): goalRow(id)
        case .metric(let m, let style, let days):
            VStack(alignment: .leading, spacing: 12) {
                if style != .chart { BlockView(block: .metricRow(MetricRowSpec(metrics: [m]))) }
                if style != .number { BlockView(block: .chart(ChartSpec(metric: m, days: days, compare: m.isFood ? .target : .normal))) }
            }
        case .pin(let name):
            if let block = pins.current.blocks.first(where: { $0.name == name }) {
                switch block.spec {
                case .answer(let spec): BlockView(block: spec)
                case .text(let text): Text(text).font(typeScale.body).foregroundStyle(look.ink)
                default: EmptyView()
                }
            }
        }
    }

    @ViewBuilder func goalRow(_ id: String) -> some View {
        if let goal = store.care.goal(id), let target = goal.target {
            let p = GoalProgress.today(goal, store)
            Button { goalSheet = id } label: {
                HStack(spacing: 12) {
                    LBTickRing(done: p.met, progress: target.value > 0 ? (p.current ?? 0) / target.value : nil, dataBacked: true)
                    Text(goal.title).font(.system(size: 15 * fontScale)).foregroundStyle(p.met ? look.mute : look.ink).lineLimit(2)
                    Spacer(minLength: 6)
                    LBSourceTag(symbol: "target", text: GoalPresentation.amount(p, target: target, weightUnit: store.weightUnit))
                }
                .padding(14).relaySurface(radius: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if let goal = store.care.goal(id) {
            Button { goalSheet = id } label: {
                Text(goal.title).font(.system(size: 15 * fontScale)).foregroundStyle(look.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).relaySurface(radius: 20)
            }
            .buttonStyle(.plain)
        }
    }
}

struct LBPlanGoalID: Identifiable { var id: String }

// MARK: Morning brief

/// The brief on Today (today-customize.html 4–5): the serif line from last night, up to three priorities with their
/// reason, and Ask Coach about it. After noon it folds to one line at the top; a tap opens it again.
struct TodayBriefCard: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var askCoach: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var opened = false

    var body: some View {
        let line = LTBrief(store, day: store.todayKey).line
        let priorities = Array(store.brief.priorities.prefix(3))
        if store.clock.hour >= 12 && !opened {
            // Folded Daybreak (phone, Nov 2026): the verdict in serif with "Daybreak" under it, then the priorities as chips.
            Button { withAnimation(reduceMotion ? nil : .snappy) { opened = true } } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        OrbView(state: .idle, size: 20).padding(.top, 3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line).font(.system(size: 20 * fontScale, design: .serif)).foregroundStyle(look.ink)
                                .lineSpacing(1).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Text("Daybreak").font(typeScale.caption).foregroundStyle(look.faint)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                            .padding(.top, 4)
                    }
                    if !priorities.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(priorities.enumerated()), id: \.offset) { _, p in
                                HStack(spacing: 6) {
                                    Image(systemName: Self.symbol(p.title)).font(.system(size: 11, weight: .medium))
                                    Text(p.title).font(.system(size: 13 * fontScale)).lineLimit(1)
                                }
                                .foregroundStyle(look.ink.opacity(0.85))
                                .padding(.horizontal, 10).frame(minHeight: 30)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.raise))
                            }
                        }
                        .padding(.leading, 30)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 14)
                .relaySurface(radius: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the morning brief")
        } else {
            Panel(padding: 16) {
                HStack(spacing: 8) {
                    OrbView(state: .idle, size: 20)
                    Text(LTBrief(store, day: store.todayKey).time.map { "Eden · \(Clock.time($0))" } ?? "Eden")
                        .font(typeScale.caption).foregroundStyle(look.faint)
                    Spacer()
                    if store.clock.hour >= 12 {
                        Button { withAnimation(reduceMotion ? nil : .snappy) { opened = false } } label: {
                            Image(systemName: "chevron.up").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                                .frame(width: 32, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Fold the brief")
                    }
                }
                Text(line).font(.system(size: 24 * fontScale, design: .serif)).foregroundStyle(look.ink).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                if !priorities.isEmpty {
                    Rule().padding(.top, 12)
                    ForEach(Array(priorities.enumerated()), id: \.offset) { i, p in
                        HStack(alignment: .top, spacing: 11) {
                            Image(systemName: Self.symbol(p.title)).font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                                .frame(width: 26, height: 26).background(Circle().fill(look.raise))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.system(size: 15 * fontScale)).foregroundStyle(look.ink)
                                Text(p.detail).font(typeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 10)
                        if i < priorities.count - 1 { Rule(inset: 37) }
                    }
                }
                Button { askCoach("Tell me more about today's brief.") } label: {
                    Text("Ask Eden about it").font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                        .padding(.horizontal, 13).frame(height: 34)
                        .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)))
                }
                .buttonStyle(.plain).padding(.top, 8)
            }
        }
    }

    static func symbol(_ title: String) -> String {
        let t = title.lowercased()
        if t.contains("protein") || t.contains("meal") || t.contains("eat") { return "fork.knife" }
        if t.contains("lights out") || t.contains("sleep") || t.contains("bed") { return "moon" }
        if t.contains("check-in") { return "bubble.left" }
        if t.contains("supplement") || t.contains("gummy") || t.contains("capsule") { return "pills" }
        if t.contains("walk") || t.contains("steps") { return "figure.walk" }
        return "dumbbell"
    }
}

// MARK: Coach suggestion

/// Coach suggests a layout change; nothing changes until Approve (today-coach-split.html 4).
struct TodaySuggestionCard: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var suggestion: TodaySuggestion
    var layout: TodayLayout
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Panel(padding: 16) {
            HStack(spacing: 9) {
                OrbView(state: .needs, size: 20)
                Text("Eden suggests").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                Spacer()
                Text("Needs your OK").font(typeScale.caption).foregroundStyle(look.amber)
            }
            Text(suggestion.text).font(.system(size: 15 * fontScale)).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Rule().padding(.top, 10)
            HStack {
                Text(suggestion.row).font(typeScale.secondary).foregroundStyle(look.ink)
                Spacer()
                Text(suggestion.old).font(typeScale.secondary).foregroundStyle(look.mute).strikethrough()
                Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(look.mute)
                Text(suggestion.new).font(typeScale.secondary).foregroundStyle(look.ink)
            }
            .padding(.vertical, 10)
            Rule().padding(.bottom, 12)
            HStack(spacing: 10) {
                Button("Not now") { withAnimation(reduceMotion ? nil : .snappy) { layout.dismissSuggestion(suggestion.id, now: store.now) } }
                    .buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Approve") { approve() }.buttonStyle(RelayButton(kind: .accent, full: true))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.amber.opacity(0.5), lineWidth: 1))
    }

    func approve() {
        let before = layout.state
        withAnimation(reduceMotion ? nil : .snappy) {
            switch suggestion.change {
            case .remove(let id, let m): layout.remove(id, from: m)
            case .add(let card): layout.add(card, to: Set(TodayMoment.allCases))
            }
            layout.dismissSuggestion(suggestion.id, now: store.now)
        }
        store.capture.showToast(Toast(title: "Today changed", detail: suggestion.row, undo: { [layout] in layout.restore(before) }))
    }
}

// MARK: Supplements, peptides, groceries

/// Today's supplements: tick as you take them (the same dose log as everywhere), with the time or the usual time.
struct TodaySupplementsCard: View {
    @EdenTypography private var fontScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let sc = store.supplementClock
        let sups = store.care.supplements.sorted { (store.plannedTime($0, clock: sc), $0.name) < (store.plannedTime($1, clock: sc), $1.name) }
        Panel(padding: 14) {
            ForEach(Array(sups.enumerated()), id: \.element.id) { i, s in
                let dose = store.care.taken(s.id, on: store.todayKey)
                HStack(spacing: 12) {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) {
                            if let dose {
                                if let a = store.chat.perform(.removeDose(dose.id)) {
                                    store.capture.showToast(Toast(title: "Removed today's \(s.name.lowercased())", detail: nil, undo: a.undo))
                                }
                            } else { store.logSupplements([s]) }
                        }
                    } label: {
                        LBTickRing(done: dose != nil, progress: nil, dataBacked: false).padding(8).contentShape(Circle())
                    }
                    .buttonStyle(.plain).padding(-8)
                    .accessibilityLabel(dose != nil ? "Untick \(s.name)" : "Took \(s.name)")
                    Text(s.name).font(.system(size: 15 * fontScale)).foregroundStyle(dose != nil ? look.mute : look.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    LBSourceTag(symbol: "pills", text: dose.map { "taken \(Clock.time($0.time))" }
                                ?? sc.usual(s, doses: store.care.doses, now: store.now).map { "usually \(Clock.time(store.today(minutes: $0)))" } ?? "anytime")
                }
                .padding(.vertical, 9)
                if i < sups.count - 1 { Rule(inset: 34) }
            }
        }
    }
}

struct TodayPeptideCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var open: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Button(action: open) {
            Panel(padding: 14) {
                ForEach(store.care.peptides, id: \.id) { plan in
                    let day = store.todayKey
                    let due = PeptideSchedule.isDue(plan, doses: store.care.peptideDoses, today: day)
                    let next = PeptideSchedule.nextDue(plan, doses: store.care.peptideDoses, today: day)
                    HStack(spacing: 12) {
                        Image(systemName: "syringe").font(.system(size: 14)).foregroundStyle(due ? look.accentInk : look.mute)
                            .frame(width: 30, height: 30).background(Circle().fill(look.raise))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(plan.product) \(FoodDef.fmt(plan.doseMg)) \(plan.unit)").font(.system(size: 15 * fontScale)).foregroundStyle(look.ink)
                            Text(due ? "Due today" : next.flatMap { Clock.date($0) }.map { "Next \(Clock.format($0, "EEEE"))" } ?? "Not scheduled")
                                .font(typeScale.label).foregroundStyle(due ? look.accentInk : look.mute)
                        }
                        Spacer()
                        if !store.settings.doseCalculator, let left = plan.remainingDoses(in: store.care.peptideDoses) {
                            LBSourceTag(symbol: "drop", text: "\(left) doses left")
                        }
                        if store.settings.doseCalculator, let vial = PeptideMath.activeVial(plan.product, vials: store.care.vials), plan.doseMg > 0 {
                            LBSourceTag(symbol: "drop", text: "\(PeptideMath.dosesLeft(vial, doses: store.care.peptideDoses, doseMg: plan.doseMg)) doses left")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens peptides")
    }
}

struct TodayGroceriesCard: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var open: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let needed = store.groceries.needed
        Button(action: open) {
            Panel(padding: 14) {
                HStack {
                    Text(needed.isEmpty ? "Nothing to buy" : "\(needed.count) to buy").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                }
                if !needed.isEmpty {
                    Text(needed.prefix(6).map(\.item.name).joined(separator: ", ") + (needed.count > 6 ? "…" : ""))
                        .font(typeScale.secondary).foregroundStyle(look.mute).lineLimit(2).padding(.top, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Groceries")
    }
}

// MARK: Past days

enum LNPastRoute: Hashable { case today(DayKey), chat(DayKey) }

extension View {
    /// Past days are linked both ways: a day on Today ↔ that day's conversation.
    func lnPastRoutes() -> some View {
        navigationDestination(for: LNPastRoute.self) { route in
            switch route {
            case .today(let key): TodayPastDay(day: key)
            case .chat(let key): LTPastDay(day: LTDay(key: key, date: Clock.date(key) ?? Date()))
            }
        }
    }
}

/// Past days on Today, newest first; each opens that day's Today.
struct TodayPastDays: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let days = LTDay.past(store)
        LBSheet {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    DetailHeader(title: "Past days", subtitle: days.isEmpty ? "Nothing before today yet" : "Tap a day to see it").appear()
                        .padding(.bottom, 12)
                    ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                        NavigationLink(value: LNPastRoute.today(d.key)) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(d.title(store)).font(.system(size: 18 * fontScale, design: .serif)).foregroundStyle(look.ink)
                                    Text(Clock.format(d.date, "MMM d") + " · " + d.summary(store)).font(typeScale.caption)
                                        .foregroundStyle(look.mute).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                            }
                            .padding(.vertical, 12).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if i < days.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(PageBackground())
            .lnPastRoutes()
        }
    }
}

/// One past day as Today saw it: the brief line, body numbers, food, the plan, lifts, supplements, the check-in,
/// and a link to that day's conversation.
struct TodayPastDay: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var day: DayKey
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let date = Clock.date(day) ?? store.clock.today
        let ltDay = LTDay(key: day, date: date)
        let hasChat = !store.chat.ltMessages(on: day).filter { !$0.hidden }.isEmpty
        let meals = store.food.entries(on: day)
        let t = store.food.totals(on: day)
        let lifts = store.training.workouts(on: day).filter { $0.end != nil }
        let doses = store.care.doses(on: day)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ltDay.title(store)).font(.system(size: 30 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    Text(Clock.format(date, "EEEE, MMMM d")).font(typeScale.subtitle).foregroundStyle(look.mute)
                }
                if hasChat {
                    NavigationLink(value: LNPastRoute.chat(day)) {
                        HStack(spacing: 10) {
                            OrbView(state: .idle, size: 20)
                            Text("Chat from this day").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12).relaySurface(radius: 16).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(LTBrief(store, day: day).line).font(.system(size: 22 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .plusGated("Daybreak", store: store)
                if store.body.day(day) != nil {
                    BlockView(block: .metricRow(MetricRowSpec(metrics: [.sleep, .recovery, .hrv, .strain], day: day)))
                }
                section("Food", meals.isEmpty ? "Nothing logged" : "\(Fmt.n(t.kcal)) kcal · \(Fmt.n(t.protein)) g protein") {
                    ForEach(meals) { LBMealChip(entry: $0) }
                }
                let plan = store.lbTrackedPlan
                if !plan.isEmpty {
                    let rows = plan.map { (store.lbPlanStatus($0).title, store.lbPlanDay($0, key: day)) }
                    section("Plan", "\(rows.filter { $0.1.met == true }.count) of \(rows.count)") {
                        Panel(padding: 14) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                                HStack(spacing: 12) {
                                    LBTickRing(done: r.1.met == true, progress: nil, dataBacked: r.1.met != nil, size: 18)
                                    Text(r.0).font(.system(size: 15 * fontScale)).foregroundStyle(look.ink).lineLimit(1)
                                    Spacer()
                                    Text(r.1.value).font(.system(size: 13 * fontScale).monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
                                }
                                .padding(.vertical, 8)
                                if i < rows.count - 1 { Rule(inset: 30) }
                            }
                        }
                    }
                    .plusGated("Plan", store: store)
                }
                if !lifts.isEmpty {
                    section("Training", nil) {
                        ForEach(lifts) { w in
                            Text("\(w.name) · \(w.minutes) min · \(Clock.time(w.start))").font(typeScale.secondary).foregroundStyle(look.ink)
                        }
                    }
                }
                if !doses.isEmpty {
                    section("Supplements", nil) {
                        Text(doses.sorted { $0.time < $1.time }.map { "\(store.care.supplement($0.supplementID)?.name ?? $0.supplementID) \(Clock.time($0.time))" }
                            .joined(separator: " · ")).font(typeScale.secondary).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let c = store.care.checkIn(on: day) { LTSavedCheckIn(checkIn: LBCheckInBlock.unpacked(c), query: "") }
            }
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationBarTitleDisplayMode(.inline)
    }

    func section<C: View>(_ title: String, _ detail: String?, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, detail: detail)
            c()
        }
    }
}
