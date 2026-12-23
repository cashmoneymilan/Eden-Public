import SwiftUI

// Concept F · "One conversation". The home screen is today's conversation: a glance strip on top, the day's
// messages and cards in one stream, a composer with the orb and a Pages button at the bottom.

struct L3ConceptF: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.l3Scene) var scene
    @State private var sheet = false

    var body: some View {
        Group {
            switch step {
            case 1: home { morning }
            case 3: home(workout: true, suggestion: suggestion) { workout }
            case 6: L3HistoryPage()
            default: home(pagesOn: step == 4) { midday }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if step == 4 {
                ZStack(alignment: .bottomLeading) {
                    Color.black.opacity(look.isGlass ? 0.12 : 0.45).ignoresSafeArea()
                    L3PagesMenu().padding(.leading, 14).padding(.bottom, 70)
                }
            }
        }
        .sheet(isPresented: $sheet) {
            L3TodaySheet().environment(store).environment(\.look, look).environment(\.l3Scene, scene)
                .presentationDetents([.fraction(0.9)])
                .presentationBackground { SheetBackground().environment(\.look, look) }
                .presentationCornerRadius(28)
        }
        .task { if step == 5 { try? await Task.sleep(for: .milliseconds(400)); sheet = true } }
    }

    // MARK: Scaffold

    func home<C: View>(workout: Bool = false, pagesOn: Bool = false, suggestion: (String, String)? = nil,
                       @ViewBuilder _ stream: () -> C) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                L3TopBar(subtitle: store.clock.dayTitle)
                if workout { L3WorkoutStrip() } else { L3GlanceStrip(next: store.l3Next(scene)) }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { stream() }
                    .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 14)
            }
            .defaultScrollAnchor(.bottom)
            .scrollIndicators(.hidden)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            L3Composer(pagesOn: pagesOn, suggestion: suggestion).padding(.horizontal, 14).padding(.bottom, 6)
        }
        .background(PageBackground())
    }

    // MARK: F-1 · morning

    @ViewBuilder var morning: some View {
        let b = L3BriefWords(store)
        let items = FoodModel.usualBreakfast
        R2EarlierRule(text: "Yesterday · in History")
        L3Stamp(text: "7:10 AM")
        R2CoachTurn(provenance: "Morning brief · from last night's sleep", verdict: b.line, bodyText: b.today) {
            L3BriefAdjustment()
        }
        L3Stamp(text: "7:38 AM")
        R2UserBubble(text: "the usual", voice: true)
        VStack(alignment: .leading, spacing: 10) {
            R2Provenance(text: "Matched on this phone · no model needed")
            L3CountdownChip(meal: "Breakfast · approved \(store.food.approvals(items.trustKey)) times", title: "The usual eggs and toast", items: items)
        }
    }

    // MARK: F-2 · midday

    @ViewBuilder var midday: some View {
        let today = store.food.entries(on: store.todayKey).sorted { $0.time < $1.time }
        R2EarlierRule(text: "Morning brief · 7:10 AM")
        ForEach(today) { e in
            L3LogChip(entry: e, how: e.title != nil ? "saved itself" : "approved", compact: true)
        }
        L3Stamp(text: scene.time(store, plus: -3))
        R2UserBubble(text: "How's my protein been this week?")
        let p = L3ProteinWeek(store)
        R2CoachTurn(provenance: "Worked for 2s · looked at your food diary", verdict: p.verdict, bodyText: p.detail) {
            ChartBlock(spec: ChartSpec(metric: .protein, days: 7, compare: .target))
            L3BlockActions(items: [("pin", "Pin to Today"), ("tablecells", "All the numbers")])
        }
    }

    // MARK: F-3 · workout in the thread

    var suggestion: (String, String)? {
        guard let w = store.training.active, let ei = w.currentExerciseIndex, let ci = w.exercises[ei].currentSetIndex else { return nil }
        let ex = w.exercises[ei], s = ex.sets[ci]
        let n = ex.sets[..<ci].filter { !$0.warmup }.count + 1
        return ("\(Fmt.load(s.weight)) for \(s.reps)", "set \(n) · tap or say it")
    }

    @ViewBuilder var workout: some View {
        R2EarlierRule(text: "Earlier today · brief, 3 meals")
        L3Stamp(text: scene.time(store, plus: -24))
        R2UserBubble(text: "Start Upper B")
        R2CoachTurn(provenance: "Worked for 1s · looked at your routines, last Upper B",
                    verdict: "Upper B, six exercises.",
                    bodyText: "Weights are from last time. The card stays live here and in the strip above; say each set or tap it.") {
            R2WorkoutChatCard(phase: .rest)
        }
    }
}

/// Protein over the last 7 days against the floor, worded for the answer.
struct L3ProteinWeek {
    var verdict = ""
    var detail = ""
    @MainActor init(_ s: AppStore) {
        let floor = s.food.targets.proteinFloor
        let pts = s.metricSeries(.protein, days: 7).filter { !$0.partial }.compactMap(\.value)
        let met = pts.filter { $0 >= floor }.count
        let avg = pts.isEmpty ? 0 : pts.reduce(0, +) / Double(pts.count)
        verdict = pts.isEmpty ? "No full days logged this week." : "Floor met on \(met) of the last \(pts.count) days."
        let today = s.totalsSoFar(s.todayKey).protein
        detail = "Average \(Fmt.n(avg)) g against your \(Fmt.n(floor)) g floor. Today is at \(Fmt.n(today)) g so far."
    }
}

// MARK: F-5 · the glance strip, expanded

struct L3TodaySheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.l3Scene) var scene
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Today").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                        Text("\(store.clock.dayTitle) · \(scene.time(store))").font(TypeScale.subtitle).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(look.mute)
                        .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: .circle)
                }
                if let d = store.body.today {
                    HStack(spacing: 12) { LiveRecoveryCard(day: d); LiveStrainCard(day: d) }
                }
                NutritionPanel()
                R2PlanChecklist()
                SleepPanel()
            }
            .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: F-6 · yesterday's thread, searched

struct L3HistoryPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    let query = "protein"

    var body: some View {
        let key = store.clock.key(-1)
        let day = store.body.day(key)
        let meals = store.food.entries(on: key).sorted { $0.time < $1.time }
        let tot = store.food.totals(on: key)
        let floor = store.food.targets.proteinFloor
        let check = store.care.checkIn(on: key)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                        Text("Today").font(.system(size: 15, weight: .medium))
                    }
                    .foregroundStyle(look.ink).padding(.horizontal, 14).frame(height: 40)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    Spacer()
                    L3Circle(symbol: "calendar", label: "Pick a day")
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(look.mute)
                    Text(query).font(TypeScale.body).foregroundStyle(look.ink)
                    Rectangle().fill(look.accentInk).frame(width: 2, height: 20)
                    Spacer()
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(look.faint)
                }
                .padding(.horizontal, 16).frame(height: 46)
                .glassEffect(.regular.interactive(), in: .capsule)
                HStack(spacing: 8) {
                    ForEach(["Yesterday", Clock.format(store.clock.day(-2), "EEE"), Clock.format(store.clock.day(-3), "EEE"), Clock.format(store.clock.day(-4), "EEE")], id: \.self) { d in
                        Text(d).font(.system(size: 13, weight: .medium)).foregroundStyle(d == "Yesterday" ? look.onPrimary : look.ink)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background { if d == "Yesterday" { Capsule().fill(look.primaryFill) } else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.12) : Color.white.opacity(0.15)) } }
                    }
                    Spacer()
                }
                Text("Days that mention “\(query)”, newest first")
                    .font(TypeScale.caption).foregroundStyle(look.faint)
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Yesterday").font(.system(size: 26, design: .serif)).foregroundStyle(look.ink)
                        Text(Clock.format(store.clock.day(-1), "EEEE, MMMM d")).font(TypeScale.caption).foregroundStyle(look.mute)
                    }
                    L3Stamp(text: "7:10 AM")
                    if let day {
                        R2CoachTurn(provenance: "Morning brief", verdict: "\(Fmt.hm(day.sleepHours)) asleep, recovery \(Fmt.n(day.recovery))%.",
                                    bodyText: nil) {
                            Text(l3Highlight("Priority: get protein to \(Fmt.n(floor)) g.", query, look: look))
                                .font(.system(size: 15)).foregroundStyle(look.ink.opacity(0.78))
                        }
                    }
                    ForEach(meals) { e in L3LogChip(entry: e, how: "saved", undo: false, compact: true) }
                    if let check {
                        L3Stamp(text: Clock.time(check.time))
                        Panel(padding: 14, radius: 16) {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(look.good)
                                Text("Evening check-in · saved").font(TypeScale.label).foregroundStyle(look.mute)
                            }
                            Text(check.scores.compactMap { s in s.quote.map { "“\($0)”" } }.joined(separator: " · "))
                                .font(.system(size: 17, design: .serif)).foregroundStyle(look.ink).padding(.top, 6)
                        }
                    }
                    R2CoachTurn(provenance: "Day summary", verdict: nil,
                                bodyText: nil) {
                        Text(l3Highlight(tot.protein >= floor
                                         ? "\(Fmt.n(tot.kcal)) kcal and \(Fmt.n(tot.protein)) g protein, floor met."
                                         : "\(Fmt.n(tot.kcal)) kcal and \(Fmt.n(tot.protein)) g protein, \(Fmt.n(floor - tot.protein)) g under the floor.",
                                         query, look: look))
                            .font(.system(size: 21, design: .serif)).foregroundStyle(look.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.96), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
        .background(PageBackground())
    }
}
