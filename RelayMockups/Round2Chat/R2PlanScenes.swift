import SwiftUI

// Storyboards 5 (plan-edit), 6 (voice-mode), 7 (ask-from-page) and 8 (plan-autotick).

// MARK: 5 · plan-edit

struct R2PlanEditScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    static let ask = "I'm adding magnesium glycinate, 400 mg before bed"

    var body: some View {
        R2AskScaffold {
            if step <= 2 {
                R2UserBubble(text: Self.ask)
                R2CoachTurn(provenance: "Worked for 2s · looked at supplements, evening list",
                          verdict: step == 1 ? "That's a new supplement. Here's the change." : "Added. It's on tonight's checklist.") {
                    if step == 1 {
                        R2ProposalCard(reason: "Needs your OK · plan change", title: "Add magnesium glycinate",
                                     rows: [("Dose", "400 mg"), ("When", "Before bed"), ("Checklist", "Adds to Evening"), ("Starts", "Tonight")],
                                     note: "Nothing changes until you approve.")
                    } else {
                        R2AppliedLine(text: "Magnesium glycinate added")
                            .padding(16).relaySurface(radius: 18)
                        R2ChatBlock(title: "Care · supplements today", actions: [("arrow.up.right.square", "Open Care")]) {
                            SupplementChecklist()
                        }
                    }
                }
            } else {
                R2EarlierRule(text: "Magnesium added · earlier")
                R2UserBubble(text: "Upping my creatine to 10 g")
                let c = store.care.supplement("creatine")
                let taken = store.care.taken("creatine", on: store.clock.todayKey)
                R2CoachTurn(provenance: "Worked for 1s · looked at your supplements",
                          verdict: "Creatine from \(c?.dose ?? "5 g") to 10 g a day?",
                          bodyText: "A dose change needs your OK.") {
                    ChangeCard(reason: "Needs your OK · dose change", title: c?.name ?? "Creatine",
                               rows: [("Dose", c?.dose ?? "5 g", "10 g")],
                               note: taken.map { "Today's \(Clock.time($0.time)) dose stays logged as \($0.dose). The change starts tomorrow." }
                                ?? "The change starts with your next dose.",
                               decline: "Decline")
                }
            }
        }
    }
}

/// A new thing for the plan: what it is, when, where it shows up. Decline / Approve. Never applies itself.
struct R2ProposalCard: View {
    var reason: String
    var title: String
    var rows: [(String, String)]
    var note: String
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(look.amber).frame(width: 7, height: 7)
                Text(reason).font(TypeScale.label).foregroundStyle(look.amber)
                Spacer()
                Badge(kind: .accent, text: "New")
            }
            Text(title).font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    HStack {
                        Text(rows[i].0).font(TypeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Text(rows[i].1).font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    }
                    .padding(.vertical, 9)
                    if i < rows.count - 1 { Rule() }
                }
            }
            .padding(.top, 8)
            Text(note).font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 10)
            HStack(spacing: 10) {
                Button("Decline") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Approve") {}.buttonStyle(RelayButton(kind: .primary, full: true))
            }
            .padding(.top, 16)
        }
        .padding(18)
        .relaySurface(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.amber.opacity(0.55), lineWidth: 1))
    }
}

// MARK: 6 · voice-mode

struct R2VoiceModeScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let shake = FoodLibrary.food("corepower")
        let item = shake.map { FoodItem($0, qty: 1) }
        let protein = store.food.totals(on: store.clock.todayKey).protein + (item?.protein ?? 0)
        let floor = store.food.targets.proteinFloor
        VStack(spacing: 0) {
            R2AskTopBar(mode: .voice).padding(.horizontal, 16).padding(.top, 4)
            HStack(spacing: 6) {
                Image(systemName: "text.alignleft").font(.system(size: 11, weight: .medium))
                Text("Transcript · \(step == 1 ? 2 : 4) lines").font(TypeScale.label)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(look.mute).padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.1) : Color.white.opacity(0.12)))
            .padding(.top, 14)
            Spacer(minLength: 10)
            ZStack {
                if step == 1 { HoldRings(size: 170, color: Look.listeningInk) }
                OrbView(state: step == 1 ? .listening : .speaking, size: 190)
            }
            .frame(height: 250)
            HStack(spacing: 7) {
                Circle().fill(step == 1 ? Look.listeningInk : look.palette(.speaking).0).frame(width: 7, height: 7)
                Text(step == 1 ? "Listening" : "Eden is speaking").font(TypeScale.label).foregroundStyle(look.mute)
            }
            .padding(.top, 6)
            Group {
                if step == 1 {
                    LiveWords(settled: "Just had a Core Power", live: "after the gym", size: 28, align: .center)
                } else {
                    (Text("Logged a Core Power. That's \(Fmt.n(item?.protein ?? 0)) g of protein, ").foregroundStyle(look.ink)
                     + Text(protein >= floor ? "so you're at \(Fmt.n(protein)) g today, past your \(Fmt.n(floor)) g floor." : "so you're at \(Fmt.n(protein)) of \(Fmt.n(floor)) g today.").foregroundStyle(look.faint))
                        .font(.system(size: 25, design: .serif)).lineSpacing(4).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 28).padding(.top, 16)
            Spacer(minLength: 10)
            if step >= 2, let item {
                LogCard(destination: "Food · \(Meal.at(store.clock.now).title)", title: "Core Power",
                        items: [LogItem(name: item.name, amount: item.amount, kcal: Int(item.kcal.rounded()), protein: Int(item.protein.rounded()))],
                        mode: .saved)
                    .padding(.horizontal, 18)
                    .scaleEffect(0.94, anchor: .bottom)
            }
            HStack(spacing: 22) {
                round("keyboard", "Type")
                Text(step == 1 ? "Tap to send" : "Tap to interrupt").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    .padding(.horizontal, 24).frame(height: 54).glassEffect(.regular.interactive(), in: .capsule)
                round("xmark", "End")
            }
            .padding(.top, 14).padding(.bottom, 10)
        }
        .background(PageBackground())
    }
    func round(_ s: String, _ l: String) -> some View {
        Image(systemName: s).font(.system(size: 17)).foregroundStyle(look.mute)
            .frame(width: 54, height: 54).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(l)
    }
}

// MARK: 7 · ask-from-page

struct R2AskFromPageScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var sheet = false
    var body: some View {
        NavigationStack {
            FoodTab().toolbar(.hidden, for: .navigationBar).safeAreaPadding(.bottom, 76)
        }
        .overlay(alignment: .bottom) { R2TabBar(selected: 1) }
        .sheet(isPresented: $sheet) {
            R2AskFromPageSheet(step: step).environment(store).environment(\.look, look)
                .presentationDetents(step == 1 ? [.medium] : [.fraction(0.86)])
                .presentationBackground { SheetBackground().environment(\.look, look) }
                .presentationCornerRadius(28)
        }
        .task { try? await Task.sleep(for: .milliseconds(400)); sheet = true }
    }
}

struct R2AskFromPageSheet: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let key = store.clock.todayKey
        let tot = store.food.totals(on: key)
        let meals = Set(store.food.entries(on: key).map(\.meal)).count
        let floor = store.food.targets.proteinFloor
        let about = "\(Fmt.n(tot.kcal)) kcal and \(Fmt.n(tot.protein)) g protein logged across \(meals) meal\(meals == 1 ? "" : "s") today."
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                OrbView(state: .idle, size: 30)
                Text("Eden").font(.system(size: 22, design: .serif)).foregroundStyle(look.ink)
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
                    .frame(width: 36, height: 36).glassEffect(.regular.interactive(), in: .circle)
            }
            .padding(.top, 18)
            if step == 1 {
                VStack(alignment: .leading, spacing: 8) {
                    R2ContextChip(text: "About: Today's food")
                    Text(about).font(TypeScale.label).foregroundStyle(look.mute)
                }
                .padding(.top, 16)
                VStack(spacing: 0) {
                    let qs = ["How do I hit protein tonight?", "What's left for today?", "What should dinner be?"]
                    ForEach(qs.indices, id: \.self) { i in
                        Line(symbol: "bubble.left", title: qs[i], chevron: true)
                        if i < qs.count - 1 { Rule(inset: 34) }
                    }
                }
                .padding(.top, 10)
                Spacer(minLength: 8)
                R2Composer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        R2ContextChip(text: "About: Today's food")
                        R2UserBubble(text: "How do I hit protein tonight?")
                        if let def = FoodLibrary.food("corepower") {
                            let item = FoodItem(def, qty: 1)
                            let gap = max(0, floor - tot.protein)
                            let left = store.food.targets.kcal - tot.kcal - item.kcal
                            let leftText = left >= 0 ? "leaving \(Fmt.n(left)) kcal for dinner" : "which puts you \(Fmt.n(-left)) kcal over"
                            R2CoachTurn(provenance: "Worked for 2s · looked at today's food, your targets",
                                      verdict: gap <= item.protein ? "A Core Power covers it." : "A Core Power gets you \(item.protein / gap >= 0.75 ? "most of the way" : (item.protein / gap >= 0.35 ? "about halfway" : "part of the way")); dinner does the rest.",
                                      bodyText: "You're at \(Fmt.n(tot.protein)) of \(Fmt.n(floor)) g, \(Fmt.n(gap)) to go. One Core Power Elite adds \(Fmt.n(item.protein)) g and \(Fmt.n(item.kcal)) kcal, \(leftText).") {
                                LogCard(destination: "Food", title: "Log a Core Power",
                                        detail: "\(Meal.at(store.clock.now).title) · \(Clock.time(store.clock.now))",
                                        items: [LogItem(name: item.name, amount: item.amount, kcal: Int(item.kcal.rounded()), protein: Int(item.protein.rounded()))],
                                        mode: .approve, approveLabel: "Approve", needsReason: "Needs your OK", secondaryLabel: "Decline")
                            }
                        }
                    }
                    .padding(.top, 16).padding(.bottom, 10)
                }
                .scrollIndicators(.hidden)
                R2Composer()
            }
        }
        .padding(.horizontal, 18).padding(.bottom, 8)
    }
}

// MARK: 8 · plan-autotick

/// One plan line: ticks itself from data (with its source), or waits for a tap.
struct R2PlanItem: Identifiable {
    var id: String { title }
    var title: String
    var auto: (source: String, symbol: String)?
    var met: Bool
    var detail: String?
    /// Settled for today without being met (last night's sleep), as opposed to "not yet".
    var missed = false
}

extension AppStore {
    @MainActor var r2PlanItems: [R2PlanItem] {
        let key = clock.todayKey
        let p = food.totals(on: key).protein, floor = food.targets.proteinFloor
        let sleep = body.today?.sleepHours ?? 0
        let steps = Double(body.today?.steps ?? 0)
        let sessions = training.sessions(inWeekEnding: clock.today)
        let weighed = weighedToday
        func notYet(_ s: String) -> String { "Not yet · " + s }
        return [
            R2PlanItem(title: "Protein floor: 180 g", auto: ("Food diary", "fork.knife"), met: p >= floor,
                     detail: p >= floor ? "\(Fmt.n(p)) g logged" : notYet("\(Fmt.n(p)) of \(Fmt.n(floor)) g")),
            R2PlanItem(title: "Sleep 7.5 hours or more", auto: ("Sleep", "moon"), met: sleep >= PlanTargets.sleepHours,
                     detail: sleep >= PlanTargets.sleepHours ? "\(Fmt.hm(sleep)) last night" : "Missed · \(Fmt.hm(sleep)) last night",
                     missed: sleep < PlanTargets.sleepHours),
            R2PlanItem(title: "Walk 8–10k steps", auto: ("Steps", "figure.walk"), met: steps >= PlanTargets.steps,
                     detail: steps >= PlanTargets.steps ? "\(Fmt.n(steps)) steps" : notYet("\(Fmt.n(steps)) of \(Fmt.n(PlanTargets.steps)) steps")),
            R2PlanItem(title: "Lift four times a week", auto: ("Training", "dumbbell"), met: sessions >= PlanTargets.sessionsPerWeek,
                     detail: sessions >= PlanTargets.sessionsPerWeek ? "\(sessions) in the last 7 days" : notYet("\(sessions) of \(PlanTargets.sessionsPerWeek) in 7 days")),
            R2PlanItem(title: "Weigh daily", auto: ("Weigh-in", "scalemass"), met: weighed,
                     detail: weighed ? todayWeight.map { "\(Fmt.one($0)) lb\(todayWeighInTime.map { " at " + Clock.time($0) } ?? "")" } : notYet("no weigh-in today")),
            R2PlanItem(title: "No liquid calories", auto: nil, met: care.isDone(5, on: key), detail: nil),
            R2PlanItem(title: "Pre-decide two meals", auto: nil, met: care.isDone(6, on: key), detail: nil),
        ]
    }
}

struct R2PlanAutoTickScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var sheet = false

    var body: some View {
        let items = store.r2PlanItems
        let auto = items.filter { $0.auto != nil }, manual = items.filter { $0.auto == nil }
        NavigationStack {
            Page(spacing: 22) {
                PageHeader(title: "Care", subtitle: "Your plan · \(store.clock.dayTitle)")
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: "Ticks itself", detail: "\(auto.filter(\.met).count) of \(auto.count) from your data")
                    Panel(padding: 14) {
                        ForEach(Array(auto.enumerated()), id: \.element.id) { i, it in
                            R2PlanRow(item: it)
                            if i < auto.count - 1 { Rule(inset: 36) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: "Needs a tap", detail: "nothing can see these")
                    Panel(padding: 14) {
                        ForEach(manual) { it in R2PlanRow(item: it); Rule(inset: 36) }
                        R2PlanRow(item: R2PlanItem(title: "Stretch 10 minutes", auto: nil, met: false, detail: "Evening"))
                        Rule(inset: 36)
                        SupplementChecklist()
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaPadding(.bottom, 76)
        }
        .overlay(alignment: .bottom) { R2TabBar(selected: 3) }
        .sheet(isPresented: $sheet) {
            R2StepsSourceSheet().environment(store).environment(\.look, look)
                .presentationDetents([.medium]).presentationBackground { SheetBackground().environment(\.look, look) }
                .presentationCornerRadius(28)
        }
        .task { if step == 2 { try? await Task.sleep(for: .milliseconds(400)); sheet = true } }
    }
}

struct R2PlanRow: View {
    var item: R2PlanItem
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            mark
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.system(size: 18, design: .serif)).foregroundStyle(look.ink)
                if let d = item.detail {
                    Text(d).font(TypeScale.label.monospacedDigit()).foregroundStyle(item.met ? look.mute : look.ink.opacity(0.85))
                }
            }
            Spacer(minLength: 6)
            if let a = item.auto {
                HStack(spacing: 4) {
                    Image(systemName: a.symbol).font(.system(size: 10, weight: .medium))
                    Text(a.source).font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(look.mute).padding(.horizontal, 7).frame(height: 22)
                .background(Capsule().fill(look.raise))
            } else {
                Text("Tap").font(.system(size: 12)).foregroundStyle(look.faint)
            }
        }
        .padding(.vertical, 10)
    }
    @ViewBuilder var mark: some View {
        if item.missed {
            ZStack {
                Circle().strokeBorder(look.faint, lineWidth: 1.5)
                Image(systemName: "minus").font(.system(size: 10, weight: .bold)).foregroundStyle(look.faint)
            }
            .frame(width: 24, height: 24)
        } else if item.auto != nil && !item.met {
            // Waiting on data: a dashed ring, not an empty checkbox.
            Circle().strokeBorder(look.faint, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 24, height: 24)
        } else {
            TickCircle(on: item.met)
        }
    }
}

/// Why a plan line is (not) ticked: the number, the threshold, the last 30 days.
struct R2StepsSourceSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let steps = Double(store.body.today?.steps ?? 0)
        let days = store.body.last(30)
        let marks: [DayMark] = days.enumerated().map { i, d in
            Double(d.steps) >= PlanTargets.steps ? .hit : (i == days.count - 1 ? .none : .miss)
        }
        let hits = marks.filter { $0 == .hit }.count
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Walk 8–10k steps").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                    Text("Ticks itself from your step count").font(TypeScale.subtitle).foregroundStyle(look.mute)
                }
                Spacer()
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(look.mute)
                    .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: .circle)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.n(steps)).font(TypeScale.serifBig).foregroundStyle(look.ink)
                Text("of \(Fmt.n(PlanTargets.steps)) so far").font(TypeScale.secondary).foregroundStyle(look.mute)
            }
            Ticks(value: steps, target: PlanTargets.steps, color: look.accent, count: 40, height: 12)
            Text(steps >= PlanTargets.steps ? "Ticked when you passed 8,000." : "It ticks itself at 8,000. \(Fmt.n(PlanTargets.steps - steps)) to go.")
                .font(TypeScale.secondary).foregroundStyle(look.ink)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Last 30 days").font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    Text("\(hits)/30").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                }
                RoutineBars(marks: marks, height: 16)
            }
            Rule()
            HStack {
                Text("Tick it myself").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                Spacer()
                Text("Source: Steps").font(TypeScale.label).foregroundStyle(look.faint)
            }
        }
        .padding(.horizontal, 20).padding(.top, 24)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
