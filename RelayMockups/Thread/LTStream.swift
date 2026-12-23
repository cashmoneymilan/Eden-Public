import SwiftUI

// One day's conversation: the morning brief, meals, chat turns, the live workout, missed logs and the evening
// blocks, in time order. Today is live; past days (History) are read-only and can mark a search query.

struct LTItem: Identifiable {
    enum Kind {
        case brief(LTBrief)
        case meal(FoodEntry)
        case user(ChatMessage)
        case answer(ChatMessage)
        case workout
        case missed
        case evening
        case checkIn(slot: CheckInSlot)
        case savedCheckIn(CheckIn)
    }
    var id: String
    var date: Date
    var kind: Kind
    /// A centred time above the item.
    var stamp: String? = nil
}

extension AppStore {
    /// The day's stream, in time order, with stamps where time has moved on.
    /// `conversationOnly`: the Coach sheet's view: the brief, your messages and Coach's replies; the day's cards live
    /// on Today.
    @MainActor func ltItems(day: DayKey, live: Bool, conversationOnly: Bool = false) -> [LTItem] {
        let messages = chat.ltMessages(on: day).filter { !$0.hidden }
        let start = Clock.date(day) ?? clock.today
        var items: [LTItem] = []

        // Meals a chat log card already shows (same words, saved within minutes) aren't repeated as chips.
        let carded: [(String, Date)] = messages.compactMap { m in
            guard m.role == .assistant else { return nil }
            for b in m.blocks {
                if let p = b.proposal, p.status == .applied, case .log(let l) = p.payload, !l.foods.isEmpty { return (l.heard.lowercased(), m.date) }
            }
            return nil
        }
        for e in food.entries(on: day) where !conversationOnly {
            let shown = carded.contains { h, d in
                (e.heard ?? "").lowercased() == h && e.time >= d.addingTimeInterval(-60) && e.time <= d.addingTimeInterval(15 * 60)
            }
            if !shown { items.append(LTItem(id: "meal-\(e.id)", date: e.time, kind: .meal(e))) }
        }
        for m in messages {
            if m.role == .user { items.append(LTItem(id: "m-\(m.id)", date: m.date, kind: .user(m))) }
            else { items.append(LTItem(id: "m-\(m.id)", date: m.date.addingTimeInterval(0.001), kind: .answer(m))) }
        }
        if conversationOnly {
        } else if live && day == todayKey {
            let open = OpenItems.forDisplay(store: self, now: now).contains { !$0.backlog }
            for slot in CheckInSlot.allCases where settings.edenEnabled && settings.coachCheckIns && settings.checkInTiming.enabled(slot) && now >= slot.time(on: now, calendar: clock.calendar, timing: settings.checkInTiming) {
                if open || openItemPrefs.shown.contains(day + "." + slot.rawValue) {
                    items.append(LTItem(id: "ci-" + slot.rawValue, date: slot.time(on: now, calendar: clock.calendar, timing: settings.checkInTiming), kind: .checkIn(slot: slot)))
                }
            }
            if let w = training.active, !messages.contains(where: { $0.blocks.contains { if case .workout = $0 { return true }; return false } }) {
                // The running workout stays live at the latest point of the conversation.
                let latest = max(w.start, messages.last?.date ?? w.start, food.entries(on: day).map(\.time).max() ?? w.start)
                items.append(LTItem(id: "workout", date: latest.addingTimeInterval(1), kind: .workout))
            }
            if let m = LBMissedLogCard.missed(self, skipped: UserDefaults.standard.string(forKey: "lb.skippedMeals") ?? ""),
               let w = lbWindow(m) {
                items.append(LTItem(id: "missed", date: w.end, kind: .missed))
            }
            if isEvening(at: now) {
                items.append(LTItem(id: "evening", date: today(minutes: todayLayout.state.eveningStart), kind: .evening))
            }
        } else if let c = care.checkIn(on: day) {
            items.append(LTItem(id: "checkin-\(c.id)", date: c.time, kind: .savedCheckIn(c)))
        }
        items.sort { $0.date < $1.date }

        // The brief opens the day, whatever the clock says about the other items.
        let brief = LTBrief(self, day: day)
        items.insert(LTItem(id: "brief-\(day)", date: brief.time ?? start, kind: .brief(brief)), at: 0)

        // Stamps: before the brief, before your messages, and before an evening block, once time has moved 10 min.
        var last: Date?
        for i in items.indices {
            let stampable: Bool
            switch items[i].kind {
            case .brief: stampable = brief.time != nil
            case .user, .evening, .savedCheckIn: stampable = true
            default: stampable = false
            }
            if stampable, last.map({ items[i].date.timeIntervalSince($0) > 10 * 60 }) ?? true {
                items[i].stamp = Clock.time(items[i].date)
                last = items[i].date
            }
            if case .answer = items[i].kind { last = items[i].date }
            if case .meal = items[i].kind { last = items[i].date }
        }
        return items
    }
}

/// Renders one day. `query` marks matches (History).
struct LTDayStream: View {
    var day: DayKey
    var live: Bool
    var query: String = ""
    var conversationOnly = false
    var onMeal: ((FoodEntry) -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let items = store.ltItems(day: day, live: live, conversationOnly: conversationOnly)
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: 14) {
                if let s = item.stamp { L3Stamp(text: s) }
                row(item)
            }
            .id(item.id)
        }
    }

    @ViewBuilder func row(_ item: LTItem) -> some View {
        switch item.kind {
        case .brief(let b):
            LTCoachTurn(provenance: live ? "Daybreak · from last night's sleep" : "Daybreak", query: query,
                        verdict: b.line, detail: b.today)
                .plusGated("Daybreak", store: store)
        case .meal(let e):
            if query.isEmpty {
                LBMealChip(entry: e, onTap: live ? onMeal : nil)
            } else {
                LTMarkedMeal(entry: e, query: query)
            }
        case .user(let m):
            VStack(alignment: .trailing, spacing: 6) {
                if let data = m.photoThumb, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 132, height: 132)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityLabel("Photo you sent")
                }
                LTUserBubble(text: m.text, query: query)
            }
        case .answer(let m):
            LTAnswer(message: m, live: live, query: query)
        case .workout:
            VStack(alignment: .leading, spacing: 12) {
                if let w = store.training.active {
                    LBProvenance(text: "\(w.name) · started \(Clock.time(w.start)) · say each set or tap it")
                }
                WorkoutCardBlock(spec: WorkoutCardSpec(routine: store.training.active?.name ?? ""))
            }
        case .missed:
            LBMissedLogCard()
        case .checkIn(let slot):
            LTCheckInCard(slot: slot)
        case .evening:
            VStack(alignment: .leading, spacing: 22) {
                LBCheckInBlock()
                LBPatternCard()
                LBTomorrowPlan()
            }
        case .savedCheckIn(let c):
            LTSavedCheckIn(checkIn: LBCheckInBlock.unpacked(c), query: query)
        }
    }
}

// MARK: Turns

/// Your message: right-aligned capsule.
struct LTUserBubble: View {
    @EdenTypography private var fontScale
    var text: String
    var query = ""
    @Environment(\.look) var look
    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(l3Highlight(text, query, look: look)).font(.system(size: 17 * fontScale)).foregroundStyle(look.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(look.isGlass ? Color.white.opacity(0.7) : Color(hex: 0x1A1A1D)))
                .textSelection(.enabled)
        }
    }
}

/// Coach in the stream: orb + provenance, a serif verdict, then plain text. No bubble.
struct LTCoachTurn<Extra: View>: View {
    @EdenTypography private var fontScale
    var provenance: String
    var state: OrbState = .idle
    var query = ""
    var verdict: String?
    var detail: String?
    @ViewBuilder var extra: Extra
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LBProvenance(text: provenance, state: state)
            if let verdict, !verdict.isEmpty {
                Text(l3Highlight(verdict, query, look: look)).font(.system(size: 23 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            if let detail, !detail.isEmpty {
                Text(l3Highlight(detail, query, look: look)).font(.system(size: 16 * fontScale)).foregroundStyle(look.ink.opacity(0.8)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension LTCoachTurn where Extra == EmptyView {
    init(provenance: String, state: OrbState = .idle, query: String = "", verdict: String?, detail: String?) {
        self.init(provenance: provenance, state: state, query: query, verdict: verdict, detail: detail) { EmptyView() }
    }
}

/// A chat reply: "Worked for 2s · looked at …", the first sentence as the serif verdict, the rest as text, then
/// its blocks (charts carry Pin to Today / All the numbers). Proposals keep Approve / Undo while the day is live.
struct LTAnswer: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var message: ChatMessage
    var live: Bool
    var query = ""
    @Environment(\.ltKeepInView) private var keepInView
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.openDrill) var openDrill
    @Environment(LNRecipeStore.self) private var pins: LNRecipeStore?

    var body: some View {
        let split = Self.split(ChatAnswerView.rendered(message).plain)
        LTCoachTurn(provenance: provenance, state: message.status == .streaming ? .working : .idle, query: query,
                    verdict: split.0, detail: split.1) {
            let skeletons = store.chat.skeletons[message.id] ?? []
            if message.status == .streaming && message.text.isEmpty {
                HStack(spacing: 10) {
                    BrailleSpinner(size: 15)
                    Text(!skeletons.isEmpty ? BlockSkeleton.reading(skeletons) : (message.activity.isEmpty ? "Reading your data" : "Working it out"))
                        .font(typeScale.body).foregroundStyle(look.mute)
                }
            }
            ForEach(Array(message.blocks.enumerated()), id: \.offset) { _, b in
                VStack(alignment: .leading, spacing: 12) {
                    if let p = b.proposal, LTLogChip.fits(p) {
                        LTLogChip(proposal: p, live: live)
                    } else {
                        BlockView(block: b).allowsHitTesting(live || b.proposal == nil)
                    }
                    if case .chart(let c) = b, live, pins == nil { chartActions(c) }
                }
            }
            // Streaming skeletons: outlines of blocks Coach has asked for, until their specs land.
            ForEach(skeletons) { BlockSkeletonView(skeleton: $0) }
            if live, let pins { lnActions(pins); LNSavePageButton(message: message) }
            if !message.untraced.isEmpty {
                Text("Number check: \(message.untraced.joined(separator: ", ")) \(message.untraced.count == 1 ? "isn't" : "aren't") in the data Eden read.")
                    .font(typeScale.caption).foregroundStyle(look.amber).fixedSize(horizontal: false, vertical: true)
            }
            if message.status == .error {
                Button("Retry") { store.chat.retry(message.id) }
                    .buttonStyle(.plain).font(typeScale.secondary).foregroundStyle(look.accentInk)
                    .disabled(store.chat.busy)
            }
            if let e = message.error {
                Text(e).font(typeScale.secondary).foregroundStyle(message.status == .interrupted ? look.mute : look.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if message.mode == .scripted && message.status == .complete && live {
                Button { store.ui.showSettings = true } label: {
                    Text("Scripted answer · connect ChatGPT in Settings for real ones").font(typeScale.caption).foregroundStyle(look.accentInk)
                }
                .buttonStyle(.plain)
            }
        }
    }

    var provenance: String {
        if message.status == .streaming { return message.activity.last?.label ?? "Working" }
        if message.mode == .local { return "Matched on this phone · no model needed" }
        var parts: [String] = []
        if let label = message.transportLabel { parts.append(label) }
        else if message.mode == .apple { parts.append("Apple Intelligence") }
        if let s = message.ltWorkedSeconds { parts.append("Worked for \(s)s") }
        let looked = Self.looked(message)
        if !looked.isEmpty { parts.append("looked at " + looked) }
        // Show your work: say how fresh the data was when it wasn't just synced.
        if store.usesLiveData, !looked.isEmpty, let synced = store.liveSyncedAt,
           message.date.timeIntervalSince(synced) > 30 * 60 {
            parts.append("data from \(Clock.time(synced))")
        }
        if parts.isEmpty { return "Eden" }
        return parts.joined(separator: " · ")
    }

    /// "your food diary, sleep" from the tools and sources Coach used.
    static func looked(_ m: ChatMessage) -> String {
        var out: [String] = []
        for a in m.activity where a.ok {
            let l = a.label
            var t: String?
            if l.hasPrefix("Read the food diary") || l == "Read nutrition" { t = "your food diary" }
            else if l == "Read today" { t = "today" }
            else if l == "Read training history" || l == "Read the workout" { t = "your training" }
            else if l == "Read the plan" { t = "your plan" }
            else if l == "Compared trends" { t = "your trends" }
            else if l.hasPrefix("Read ") { t = String(l.dropFirst(5)).lowercased() }
            if let t, !out.contains(t) { out.append(t) }
        }
        for s in m.sources where !out.contains(s.text.lowercased()) { out.append(s.text.lowercased()) }
        return out.prefix(3).joined(separator: ", ")
    }

    /// First sentence (if short) as the verdict, the rest as plain text.
    static func split(_ text: String) -> (String?, String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return (nil, nil) }
        var end: String.Index?
        var i = t.startIndex
        while i < t.endIndex {
            let c = t[i]
            if c == "\n" { end = i; break }
            if ".?!".contains(c) {
                let n = t.index(after: i)
                if n == t.endIndex || t[n] == " " || t[n] == "\n" { end = n; break }
            }
            i = t.index(after: i)
        }
        // A long first sentence reads as plain text; only a short verdict gets the serif line.
        guard let end, t.distance(from: t.startIndex, to: end) <= 72 else {
            return t.count <= 72 ? (t, nil) : (nil, t)
        }
        let first = String(t[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        let rest = String(t[end...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (first, rest.isEmpty ? nil : rest)
    }

    /// Life Next: Pin to the top (Canvas naming, so the same chart asked again replaces the pin) and, for a chart,
    /// All the numbers.
    @ViewBuilder func lnActions(_ pins: LNRecipeStore) -> some View {
        let group = store.lnPinGroup(for: message, day: store.todayKey, pins: pins)
        let chart: ChartSpec? = message.blocks.lazy.compactMap { if case .chart(let c) = $0 { return c }; return nil }.first
        if group != nil || chart != nil {
            HStack(spacing: 20) {
                if let group { LNPinButton(group: group, keepInView: { keepInView(group.id) }) }
                if let c = chart {
                    Button { openDrill(PageLinkSpec(page: c.metric == .weight ? .body : .metric, metric: c.metric)) } label: {
                        Label("All the numbers", systemImage: "tablecells").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                    }
                    .buttonStyle(.plain)
                    .labelStyle(LTTightLabel())
                }
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    func chartActions(_ c: ChartSpec) -> some View {
        let pinned = store.chat.pinned.contains { $0.metric == c.metric }
        return HStack(spacing: 20) {
            Button { _ = store.chat.perform(pinned ? .unpinChart(c) : .pinChart(c)) } label: {
                Label(pinned ? "Pinned to Today" : "Pin to Today", systemImage: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
            }
            Button { openDrill(PageLinkSpec(page: c.metric == .weight ? .body : .metric, metric: c.metric)) } label: {
                Label("All the numbers", systemImage: "tablecells").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
            }
            Spacer()
        }
        .labelStyle(LTTightLabel())
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
    }
}

struct LTTightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) { configuration.icon.font(.system(size: 13, weight: .medium)); configuration.title }
    }
}

// MARK: Read-only pieces for History

/// A past meal with the query marked in its title.
struct LTMarkedMeal: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var entry: FoodEntry
    var query: String
    @Environment(\.look) var look
    var body: some View {
        let m = entry.macros
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "fork.knife").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
                .frame(width: 32, height: 32).background(Circle().fill(look.raise))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.meal.title) · \(Clock.time(entry.time)) · saved").font(typeScale.caption.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
                Text(l3Highlight(entry.displayTitle, query, look: look)).font(.system(size: 17 * fontScale, design: .serif)).foregroundStyle(look.ink).lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Fmt.n(m.kcal)).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                    Text("kcal").font(typeScale.caption).foregroundStyle(look.mute)
                }
                Text("\(Fmt.n(m.protein)) g protein").font(typeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
            }
            .fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .relaySurface(radius: 16)
    }
}

/// A saved evening check-in, read-only.
struct LTSavedCheckIn: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var checkIn: CheckIn
    var query: String
    @Environment(\.look) var look
    var body: some View {
        let quotes = checkIn.scores.compactMap { s in s.quote.map { "“\($0)”" } }
        Panel(padding: 14, radius: 16) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(look.good)
                Text("Evening check-in · saved").font(typeScale.label).foregroundStyle(look.mute)
            }
            let scores = checkIn.scores.map { "\($0.kind.title) \($0.value)" }.joined(separator: " · ")
            if !scores.isEmpty {
                Text(scores).font(typeScale.caption.monospacedDigit()).foregroundStyle(look.faint).padding(.top, 4)
            }
            let words = (quotes + [checkIn.note.map { "“\($0)”" }].compactMap { $0 }).joined(separator: " · ")
            if !words.isEmpty {
                Text(l3Highlight(words, query, look: look)).font(.system(size: 17 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }
        }
    }
}

// MARK: Compact log card

/// A food log in the stream, compact (F-1): meal · approvals, the title, kcal and protein, the items, then the
/// countdown with Stop / Save now for trusted meals, Not now / Approve otherwise, and Undo once saved.
struct LTLogChip: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var proposal: Proposal
    @State private var adjusting = false
    var live: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    /// Food-only logs get the compact card; sets, supplements and weigh-ins keep the full proposal card.
    static func fits(_ p: Proposal) -> Bool {
        guard case .log(let l) = p.payload else { return false }
        return !l.foods.isEmpty && l.sets.isEmpty && l.supplements.isEmpty && l.weight == nil && l.feelings.isEmpty
    }

    var log: LogPayload? { if case .log(let l) = proposal.payload { return l }; return nil }
    @Environment(\.ltOpenMeal) var openMeal

    /// The diary entry this card saved (same words, today), so the card opens it.
    var savedEntry: FoodEntry? {
        guard proposal.status == .applied, let l = log, live else { return nil }
        let heard = l.heard.lowercased()
        return store.food.entries(on: store.todayKey).last { ($0.heard ?? "").lowercased() == heard }
    }

    var body: some View {
        let foods = log?.foods ?? []
        let entry = savedEntry
        VStack(alignment: .leading, spacing: 0) {
            if let entry, let openMeal {
                Button { openMeal(entry.id) } label: { summary(foods, chevron: true).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the meal to change amounts or delete it")
            } else {
                summary(foods, chevron: false)
            }
            if live, proposal.status == .pending {
                Button("Adjust") {
                    store.chat.stopAutoSave(proposal.id)
                    adjusting = true
                }.buttonStyle(RelayButton(kind: .secondary)).frame(minHeight: 44).padding(.top, 8)
            }
            if !(proposal.adjustedFoodIndices ?? []).isEmpty {
                Text("You changed the amounts.").font(typeScale.caption).foregroundStyle(look.mute).padding(.top, 8)
            }
            Rule().padding(.top, 10)
            footer.padding(.top, 10)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .relaySurface(radius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(border, lineWidth: 1))
        .opacity(proposal.status == .declined || proposal.status == .undone ? 0.7 : 1)
        .animation(reduceMotion ? nil : .snappy, value: proposal.status)
        .sheet(isPresented: $adjusting) {
            NavigationStack {
                ScrollView { ProposalCardView(proposal: proposal).padding() }
                    .background(look.bg)
                    .navigationTitle("Adjust amounts")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { adjusting = false } }
                    }
            }.environment(\.look, look)
        }
    }

    func summary(_ foods: [FoodItem], chevron: Bool) -> some View {
        let m = foods.macros
        let n = store.food.approvals(foods.trustKey)
        let meal = log?.meal.title ?? "Meal"
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "fork.knife").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
                    .frame(width: 32, height: 32).background(Circle().fill(look.raise))
                VStack(alignment: .leading, spacing: 2) {
                    Text(n > 0 ? "\(meal) · approved \(n) \(n == 1 ? "time" : "times")" : meal)
                        .font(typeScale.caption).foregroundStyle(look.mute).lineLimit(1)
                    Text(proposal.title).font(.system(size: 17 * fontScale, design: .serif)).foregroundStyle(look.ink).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Fmt.n(m.kcal)).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                        Text("kcal").font(typeScale.caption).foregroundStyle(look.mute)
                    }
                    Text("\(Fmt.n(m.protein)) g protein").font(typeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
                }
                .fixedSize()
                if chevron {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                }
            }
            if foods.contains(where: { $0.source == .estimate || $0.source == .search }) {
                ForEach(foods) { item in
                    HStack(spacing: 6) {
                        Text("\(item.name) \(item.amount)").font(typeScale.caption).foregroundStyle(look.mute)
                        Badge(kind: item.source.badge.0, text: item.source.badge.1)
                    }.padding(.top, 8)
                }
            } else {
            Text(foods.map { "\($0.name) \($0.amount)" }.joined(separator: " · "))
                .font(typeScale.caption).foregroundStyle(look.faint).lineLimit(1).padding(.top, 8).padding(.leading, 44)
            }
        }
    }

    var border: Color {
        switch proposal.status {
        case .pending: return proposal.autoSave ? look.accent.opacity(0.4) : look.amber.opacity(0.5)
        case .failed: return look.red.opacity(0.4)
        default: return .clear
        }
    }

    @ViewBuilder var footer: some View {
        let chat = store.chat
        switch proposal.status {
        case .pending:
            if let deadline = chat.autoSaveDeadline[proposal.id], live {
                TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                    let total = Double(max(1, store.settings.countdown))
                    let left = max(0, deadline.timeIntervalSince(ctx.date))
                    HStack(spacing: 10) {
                        CountdownRing(remaining: left / total, label: "\(Int(left.rounded(.up)))", size: 28)
                        Text("Saving in \(Int(left.rounded(.up)))…").font(.system(size: 15 * fontScale)).foregroundStyle(look.ink).fixedSize()
                        Spacer(minLength: 4)
                        pill("Stop", filled: false) { chat.stopAutoSave(proposal.id) }
                        pill("Save now", filled: true) { chat.approve(proposal.id) }
                    }
                }
            } else if live {
                HStack(spacing: 10) {
                    Text("Needs your OK").font(typeScale.label).foregroundStyle(look.amber)
                    Spacer(minLength: 4)
                    pill("Not now", filled: false) { chat.decline(proposal.id) }
                    pill("Approve", filled: true) { chat.approve(proposal.id) }
                }
            } else {
                status("Not saved", symbol: nil, color: look.faint)
            }
        case .applied:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(look.good)
                Text(proposal.result ?? "Saved").font(typeScale.caption).foregroundStyle(look.mute).lineLimit(1)
                Spacer()
                if live, chat.canUndo(proposal.id) {
                    Button("Undo") { chat.undo(proposal.id) }.font(.system(size: 13 * fontScale, weight: .medium)).foregroundStyle(look.accentInk).buttonStyle(.plain)
                }
            }
        case .declined: status("Not saved", symbol: nil, color: look.faint)
        case .undone: status("Undone", symbol: nil, color: look.faint)
        case .failed: status(proposal.result ?? "Not saved", symbol: "exclamationmark.circle", color: look.red)
        }
    }

    func status(_ t: String, symbol: String?, color: Color) -> some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12)) }
            Text(t).font(typeScale.caption).lineLimit(1)
        }
        .foregroundStyle(color)
    }

    func pill(_ t: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(filled ? look.onPrimary : look.ink)
                .padding(.horizontal, 13).frame(height: 32)
                .background {
                    if filled { Capsule().fill(look.primaryFill) }
                    else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
                }
        }
        .buttonStyle(.plain)
    }
}
