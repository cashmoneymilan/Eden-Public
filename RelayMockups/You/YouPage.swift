import SwiftUI

/// You (docs/design/merged-pages/you-hybrid.html): Body + Care + Goals in one page. Goals at a glance on top (tap one
/// for everything behind it), one Today list tagged by the goal each item serves, then dose, supplements, check-ins,
/// body and journal.
struct YouPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var scrollTarget: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var openGoal: Goal?
    @State private var drill: PageLinkSpec?
    @State private var editingTargets = false
    @State private var addingGoal = false

    var body: some View {
        let tiles = YouTiles(store: store)
        let tracked = store.lbTrackedPlan
        let done = tracked.filter { store.lbPlanStatus($0).met }.count
        Page(spacing: 22, scrollTarget: scrollTarget) {
            Text(subtitle(tiles: tiles, done: done, total: tracked.count))
                .font(typeScale.subtitle)
                .foregroundStyle(look.mute)
                .appear()

            YouGoalGrid(tiles: tiles) { tile in open(tile) }.appear(0.02)

            if store.care.eveningCheckInDue { EveningCheckInCard().appear(0.03) }
            else if let c = store.care.checkIn(on: store.todayKey) { TonightSaved(checkIn: c) }

            LBPlanBlock(title: "Today", goalTags: true).appear(0.04)

            otherGoals

            PeptideSection().id("peptides")

            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "More")
                Panel(padding: 0) {
                    VStack(spacing: 0) {
                        NavigationLink { CareSupplementsPage() } label: {
                            SettingRow(symbol: "pills", title: "Supplements", value: supplementsValue)
                        }.buttonStyle(.plain)
                        Rule(inset: 34)
                        NavigationLink { BodyView() } label: {
                            SettingRow(symbol: "scalemass", title: "Weight & measurements", value: store.lastWeightLabel ?? "No weigh-ins")
                        }.buttonStyle(.plain)
                        Rule(inset: 34)
                        NavigationLink { CheckInHistoryPage() } label: {
                            SettingRow(symbol: "checklist", title: "Check-ins", value: "\(store.care.checkIns.count)")
                        }.buttonStyle(.plain)
                        Rule(inset: 34)
                        NavigationLink { CareJournalPage() } label: {
                            SettingRow(symbol: "book", title: "Journal", value: "\(store.care.journal.count)")
                        }.buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 2)
                }
            }
            .id("supplements")

            HStack {
                Button("Edit targets") { editingTargets = true }
                Spacer()
                Button("Add goal") { addingGoal = true }
            }
            .buttonStyle(.plain).font(typeScale.body).foregroundStyle(look.accentInk).padding(.horizontal, 4)
            .frame(minHeight: 44)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("You")
                    .font(typeScale.pageTitle)
                    .foregroundStyle(look.ink)
                    .accessibilityAddTraits(.isHeader)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 10) {
                    SettingsButton { store.ui.showSettings = true }
                    OrbHoldButton(source: .checkIn)
                }
                .askContext(store.careAskContext)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: $openGoal) { goal in GoalSheet(goalID: goal.id).protoSheet(look, store: store).presentationDetents([.large]) }
        .sheet(item: $drill) { spec in DrillSheet(spec: spec).protoSheet(look, store: store).presentationDetents([.large]) }
        .sheet(isPresented: $editingTargets) {
            LBSheet { Page(spacing: 18) { DetailHeader(title: "Edit goals", subtitle: "Targets for your days"); GoalsEditorPanel() } }
                .protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $addingGoal) { AddGoalSheet().protoSheet(look, store: store).presentationDetents([.large]) }
    }

    /// Number and by-date goals that aren't already a card above.
    @ViewBuilder private var otherGoals: some View {
        let shown = Set(YouTiles(store: store).all.compactMap(\.goalID))
        let rest = store.care.goals.filter { $0.kind != .doIt && !shown.contains($0.id) }
        if !rest.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Other goals")
                Panel(padding: 14) {
                    ForEach(Array(rest.enumerated()), id: \.element.id) { i, goal in
                        GoalRow(goal: goal) { openGoal = goal }
                        if i < rest.count - 1 { Rule() }
                    }
                }
            }
        }
    }

    private func open(_ tile: YouTile) {
        if let id = tile.goalID, let goal = store.care.goal(id) { openGoal = goal; return }
        switch tile.kind {
        case .weight: drill = PageLinkSpec(page: .body)
        case .protein: drill = PageLinkSpec(page: .food_day, day: store.todayKey)
        case .sleep: drill = PageLinkSpec(page: .sleep)
        case .workouts: drill = PageLinkSpec(page: .training_history)
        }
    }

    private func subtitle(tiles: YouTiles, done: Int, total: Int) -> String {
        let goals = store.care.goals.filter { $0.kind != .doIt }.count
        var parts: [String] = []
        if goals > 0 { parts.append("\(goals) goal\(goals == 1 ? "" : "s")") }
        parts.append("\(tiles.all.filter { $0.onTrack == true }.count) on track")
        if total > 0 { parts.append("\(done) of \(total) done today") }
        return parts.joined(separator: " · ")
    }

    private var supplementsValue: String {
        let s = store.care.supplements, taken = s.filter { store.care.taken($0.id, on: store.todayKey) != nil }.count
        return s.isEmpty ? "None" : "\(taken) of \(s.count) today"
    }

}

// MARK: Goal cards

enum YouGoalKind { case weight, protein, sleep, workouts }

struct YouTile: Identifiable {
    var kind: YouGoalKind
    var title: String
    var value: String
    var unit: String
    var status: String
    var onTrack: Bool?
    var goalID: String?
    var spark: [Double] = []
    var id: String { "\(kind)" }
}

/// The four cards, from the person's goals where they set one, otherwise from their targets and data.
struct YouTiles {
    let weight: YouTile
    let protein: YouTile
    let sleep: YouTile
    let workouts: YouTile
    var all: [YouTile] { [weight, protein, sleep, workouts] }

    init(store: AppStore) {
        let unit = store.weightUnit
        let avg = store.weightAverage()
        let spark = store.body.weightAverage.suffix(30).map(\.value)
        if let goal = store.care.goals.first(where: { $0.kind == .byDate && $0.target?.metric == .weight_lb }), let t = goal.target {
            let p = GoalProgress.byDate(goal, store, GoalProgress.key(store.now))
            let deadline = goal.endsOn.flatMap(GoalProgress.date).map { Clock.format($0, "MMM d") } ?? ""
            weight = YouTile(kind: .weight, title: "\(GoalPresentation.n(t.displayValue(t.value, unit: unit))) \(t.displayUnit(unit)) by \(deadline)",
                             value: (p.current ?? avg).map { unit.number($0) } ?? "–", unit: unit.symbol,
                             status: GoalPresentation.pace(p, unit: t.unit, weightUnit: unit),
                             onTrack: p.status != .behind, goalID: goal.id, spark: spark)
        } else {
            let change = avg.flatMap { a in store.weightAverage(endingOffset: -28).map { a - $0 } }
            weight = YouTile(kind: .weight, title: "Weight", value: avg.map { unit.number($0) } ?? "–", unit: unit.symbol,
                             status: change.map { "\(unit.delta($0)) \(unit.symbol) in 4 weeks" } ?? "Weigh in to start a trend",
                             onTrack: nil, goalID: nil, spark: spark)
        }

        let target = store.todayTargets.protein, eaten = store.totalsSoFar(store.todayKey).protein
        let hit = (1...7).filter { o in target > 0 && store.food.totals(on: store.clock.key(-o)).protein >= target }.count
        let proteinGoal = store.care.goals.first { $0.target?.metric == .protein_g && $0.kind == .number }
        protein = YouTile(kind: .protein, title: target > 0 ? "Protein \(Fmt.n(target)) g" : "Protein",
                          value: Fmt.n(eaten), unit: "g today",
                          status: target <= 0 ? "No target set" : eaten >= target ? "Done · \(hit) of 7 days" : "\(Fmt.n(target - eaten)) g to go · \(hit) of 7 days",
                          onTrack: target > 0 ? hit >= 5 : nil, goalID: proteinGoal?.id)

        let nights = store.body.last(8).dropLast().filter { $0.sleepHours > 0 }
        let sleepAvg = nights.isEmpty ? nil : nights.map(\.sleepHours).reduce(0, +) / Double(nights.count)
        let sleepTarget = PlanTargets.sleepHours
        let short = sleepAvg.map { (sleepTarget - $0) * 60 } ?? 0
        sleep = YouTile(kind: .sleep, title: "Sleep \(Fmt.one(sleepTarget)) h", value: sleepAvg.map { Fmt.hm($0) } ?? "–", unit: "7-day avg",
                        status: sleepAvg == nil ? "No sleep data yet" : short > 5 ? "\(Int(short.rounded())) min short" : "On target",
                        onTrack: sleepAvg.map { _ in short <= 5 },
                        goalID: store.care.goals.first { $0.target?.metric == .sleep_h }?.id)

        let sessions = Streaks.sessionsThisWeek(store), goalSessions = PlanTargets.sessionsPerWeek
        workouts = YouTile(kind: .workouts, title: "Workouts", value: "\(sessions)", unit: "of \(goalSessions)",
                           status: store.training.nextRoutine.map { "\($0.name) next" } ?? "",
                           onTrack: nil, goalID: store.care.goals.first { $0.target?.metric == .workouts }?.id)
    }
}

struct YouGoalGrid: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var tiles: YouTiles
    var open: (YouTile) -> Void
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: 8) {
            Button { open(tiles.weight) } label: { weightCard }.buttonStyle(.plain)
            HStack(spacing: 8) {
                Button { open(tiles.protein) } label: { card(tiles.protein, color: Domain.protein(look)) }.buttonStyle(.plain)
                Button { open(tiles.sleep) } label: { card(tiles.sleep, color: Domain.sleep(look)) }.buttonStyle(.plain)
            }
            Button { open(tiles.workouts) } label: { workoutsCard }.buttonStyle(.plain)
        }
    }

    private func head(_ t: YouTile, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(t.title).font(typeScale.label).foregroundStyle(look.mute).lineLimit(1)
        }
    }

    private func statusColor(_ t: YouTile) -> Color {
        t.onTrack == false ? look.amber : t.onTrack == true ? look.accentInk : look.mute
    }

    private var weightCard: some View {
        let t = tiles.weight
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                head(t, color: look.ink)
                Spacer()
                if let ok = t.onTrack { Text(ok ? "On pace" : "Behind").font(typeScale.label).foregroundStyle(ok ? look.accentInk : look.amber) }
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    (Text(t.value).font(.system(size: 26 * fontScale, design: .serif)) + Text(" \(t.unit)").font(typeScale.label).foregroundStyle(look.mute))
                        .foregroundStyle(look.ink).monospacedDigit()
                    Text(t.status).font(typeScale.caption).foregroundStyle(look.mute).lineLimit(1)
                }
                if t.spark.count > 2 { YouSparkline(values: t.spark).frame(height: 30) }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .relaySurface(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private func card(_ t: YouTile, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            head(t, color: color)
            (Text(t.value).font(.system(size: 24 * fontScale, design: .serif)) + Text(" \(t.unit)").font(typeScale.label).foregroundStyle(look.mute))
                .foregroundStyle(look.ink).monospacedDigit()
            Spacer(minLength: 0)
            Text(t.status).font(typeScale.caption).foregroundStyle(statusColor(t)).lineLimit(2)
        }
        .padding(12).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .relaySurface(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private var workoutsCard: some View {
        let t = tiles.workouts
        let done = Int(t.value) ?? 0, goal = max(1, PlanTargets.sessionsPerWeek)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                head(t, color: Domain.strain(look))
                if !t.status.isEmpty { Text(t.status).font(typeScale.caption).foregroundStyle(look.mute).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Text("\(done) of \(goal)").font(typeScale.label.monospacedDigit()).foregroundStyle(look.ink)
            HStack(spacing: 4) {
                ForEach(0..<goal, id: \.self) { i in Capsule().fill(i < done ? look.accentInk : look.track).frame(width: 16, height: 8) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .relaySurface(radius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(t.title): \(done) of \(goal) this week. \(t.status)")
    }
}

struct YouSparkline: View {
    var values: [Double]
    @Environment(\.look) private var look
    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1, span = max(hi - lo, 0.1)
            Path { p in
                for (i, v) in values.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(max(values.count - 1, 1))
                    let y = geo.size.height * (1 - CGFloat((v - lo) / span))
                    if i == 0 { p.move(to: .init(x: x, y: y)) } else { p.addLine(to: .init(x: x, y: y)) }
                }
            }
            .stroke(look.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The goal a plan item serves, by what ticks it: shown as a coloured tag on You's Today list.
enum YouGoalTag {
    static func tag(_ backing: PlanBacking, _ look: Look) -> (String, Color)? {
        switch backing {
        case .protein: ("Protein", Domain.protein(look))
        case .sleep: ("Sleep", Domain.sleep(look))
        case .training: ("Workouts", Domain.strain(look))
        case .steps, .weigh_in: ("Weight", look.ink)
        case .manual: nil
        }
    }
}
