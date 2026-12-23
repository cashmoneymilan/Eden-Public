import SwiftUI

// Life Canvas · the canvas-only blocks. Shared blocks live in LifeBlocks/ and Blocks/; these are the few pieces the
// canvas arranges itself. Everything reads the store; missing data reads as missing; no "/ target" when there's no
// target.

/// The brief as a canvas block: orb, one serif line from last night, then today's two things.
struct LCBriefBlock: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            OrbView(state: .idle, size: 22).padding(.top, 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.line(store)).font(.system(size: 22, design: .serif)).foregroundStyle(look.ink).lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
                if let t = Self.today(store) {
                    Text(t).font(.system(size: 16)).foregroundStyle(look.ink.opacity(0.78)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
        .plusGated("Daybreak", store: store)
    }

    /// "7h 27m asleep, recovery 62%, HRV in your normal." Missing pieces are said, never zero.
    static func line(_ store: AppStore) -> String {
        guard let d = store.lbBodyToday else { return "No sleep data for last night." }
        var parts: [String] = []
        parts.append(d.sleepHours > 0 ? "\(Fmt.hm(d.sleepHours)) asleep" : "no sleep recorded")
        parts.append("recovery \(Fmt.n(d.recovery))%")
        if d.hrv > 0, store.body.days.count >= 7 {
            let h = store.normal { $0.hrv }
            parts.append(d.hrv < h.lo ? "HRV below your normal" : (d.hrv > h.hi ? "HRV above your normal" : "HRV in your normal"))
        }
        let s = parts.joined(separator: ", ")
        return s.prefix(1).uppercased() + s.dropFirst() + "."
    }

    /// "Today: get protein to 180 g, and lift Upper B." nil when the brief has nothing.
    static func today(_ store: AppStore) -> String? {
        let ps = store.brief.priorities.prefix(2).map { p -> String in p.title.prefix(1).lowercased() + p.title.dropFirst() }
        return ps.isEmpty ? nil : "Today: " + ps.joined(separator: ", and ") + "."
    }
}

/// Recovery and strain, equal size.
struct LCBodyPair: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if let d = store.lbBodyToday {
            HStack(alignment: .top, spacing: 12) { LiveRecoveryCard(day: d); LiveStrainCard(day: d) }
        }
    }
}

/// Meals logged so far today, as compact cards. Tap opens Food.
struct LCMealsBlock: View {
    var openFood: () -> Void
    @Environment(AppStore.self) private var store
    var body: some View {
        let entries = store.food.entries(on: store.todayKey).sorted { $0.time < $1.time }
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Meals so far", detail: "\(entries.count) logged")
            ForEach(entries) { e in LBMealChip(entry: e, onTap: { _ in openFood() }) }
        }
    }
}

/// kcal and macros so far. Targets show only when they exist.
struct LCNutritionBlock: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let day = store.todayKey
        let t = store.totalsSoFar(day)
        let g = store.todayTargets
        let meals = Set(store.food.entries(on: day).map(\.meal)).count
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "Nutrition", detail: meals == 0 ? "nothing logged yet" : "\(meals) of 4 meals")
                Button { store.ui.openCapture() } label: {
                    Text("Log food").font(.system(size: 15)).foregroundStyle(look.accentInk)
                }
                .buttonStyle(.plain).padding(.trailing, 4)
            }
            Panel {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.n(t.kcal)).font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text(g.kcal > 0 ? "of \(Fmt.n(g.kcal)) kcal" : "kcal").font(TypeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    if g.kcal > 0 {
                        Text(t.kcal <= g.kcal ? "\(Fmt.n(g.kcal - t.kcal)) left" : "\(Fmt.n(t.kcal - g.kcal)) over")
                            .font(.system(size: 14, weight: .medium).monospacedDigit())
                            .foregroundStyle(t.kcal <= g.kcal ? Domain.calories(look) : look.amber)
                    }
                }
                if g.kcal > 0 {
                    Ticks(value: t.kcal, target: g.kcal, color: Domain.calories(look), count: 48, height: 22, arch: true).padding(.top, 10)
                }
                VStack(spacing: 16) {
                    macro(g.proteinFloor > 0 ? "Protein · floor \(Fmt.n(g.proteinFloor))" : "Protein", t.protein, g.protein, Domain.protein(look))
                    macro("Carbs", t.carbs, g.carbs, Domain.carbs(look))
                    macro("Fat", t.fat, g.fat, Domain.fat(look))
                }
                .padding(.top, 22)
            }
        }
    }

    func macro(_ name: String, _ v: Double, _ target: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(c).frame(width: 7, height: 7).offset(y: -1)
                Text(name).font(TypeScale.secondary).foregroundStyle(look.ink)
                Spacer()
                Text(Fmt.n(v)).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                + Text(target > 0 ? " / \(Fmt.n(target)) g" : " g").font(.system(size: 13).monospacedDigit()).foregroundStyle(look.mute)
            }
            if target > 0 { Ticks(value: v, target: target, color: c, count: 44, height: 10) }
        }
    }
}

/// Evening: today in numbers, as lines. Each line says when there's no data.
struct LCSummaryBlock: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let t = store.totalsSoFar(store.todayKey)
        let g = store.todayTargets
        let d = store.lbBodyToday
        let lines: [(String, String, String?, Color?)] = [
            ("Calories", Fmt.n(t.kcal), g.kcal > 0 ? "/ \(Fmt.n(g.kcal)) kcal" : "kcal", Domain.calories(look)),
            ("Protein", Fmt.n(t.protein), g.protein > 0 ? "/ \(Fmt.n(g.protein)) g" : "g", Domain.protein(look)),
            ("Steps", d.map { Fmt.n($0.steps) } ?? "No data", d == nil ? nil : "/ \(Fmt.n(PlanTargets.steps))", nil),
            ("Strain", d.map { Fmt.one($0.strain) } ?? "No data", nil, Domain.strain(look)),
            ("Workout", store.workoutsSoFar(store.todayKey).last.map { "\($0.name) · \($0.minutes) min" } ?? "None today", nil, nil),
        ]
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Today in numbers")
            Panel(padding: 16) {
                ForEach(lines.indices, id: \.self) { i in
                    let l = lines[i]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let c = l.3 { Circle().fill(c).frame(width: 7, height: 7).offset(y: -1) }
                        Text(l.0).font(.system(size: 15)).foregroundStyle(look.ink)
                        Spacer()
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(l.1).font(.system(size: 15, weight: .medium).monospacedDigit())
                                .foregroundStyle(l.1 == "No data" || l.1 == "None today" ? look.mute : look.ink)
                            if let u = l.2 { Text(u).font(.system(size: 13).monospacedDigit()).foregroundStyle(look.mute) }
                        }
                    }
                    .padding(.vertical, 9)
                    if i < lines.count - 1 { Rule() }
                }
            }
        }
    }
}

/// The workout on top: "Now" with the live card (or ready to start at the usual time).
struct LCWorkoutBlock: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Now", detail: store.training.active != nil ? "moved up when you started" : "your usual time to lift")
            WorkoutCardBlock(spec: WorkoutCardSpec(routine: ""))
        }
    }
}

// MARK: Inserted answers

/// Where an answer came from, with Pin and Remove; the answer's text as one quiet line; then its blocks.
struct LCInsertedGroup: View {
    var group: LCAnswerGroup
    var onPin: () -> Void
    var onRemove: () -> Void
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            label
            if group.working {
                LCWorkingBlock()
            } else {
                ForEach(group.blocks) { b in
                    if let spec = b.spec {
                        BlockView(block: spec)
                            .overlay {
                                if spec.proposal == nil {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(look.accent.opacity(group.pinned ? 0 : 0.45), lineWidth: 1)
                                }
                            }
                    }
                }
            }
        }
    }

    var label: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: group.pinned ? "pin.fill" : "sparkle").font(.system(size: 11, weight: .medium)).foregroundStyle(look.accentInk)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.pinned ? "Pinned · \(group.origin.lowercased())" : group.origin).font(TypeScale.caption).foregroundStyle(look.mute)
                Text("“\(group.question)”").font(.system(size: 14)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.8)
                if let line = group.line, !group.working {
                    Text(line).font(TypeScale.label).foregroundStyle(look.mute)
                        .lineLimit(group.blocks.first?.spec == nil ? 4 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 6)
            if !group.working {
                circle(group.pinned ? "pin.slash" : "pin", label: group.pinned ? "Unpin" : "Keep on Today", action: onPin)
                circle("xmark", label: "Remove", action: onRemove)
            }
        }
        .padding(.leading, 2)
    }

    func circle(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                .frame(width: 34, height: 34).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }
}

/// Where the answer will land while Coach works.
struct LCWorkingBlock: View {
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            BrailleSpinner(size: 13)
            Text("Eden is working on it…").font(TypeScale.secondary).foregroundStyle(look.mute)
            Spacer()
        }
        .padding(.horizontal, 18).frame(height: 64)
        .relaySurface(radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.accent.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
        .accessibilityLabel("Eden is working on it")
    }
}

/// "Asked today": every question today, quietly. Tap scrolls to its block, or says it was removed.
struct LCAskedToday: View {
    var items: [LCAskedItem]
    var onTap: (LCAskedItem) -> Void
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Asked today").font(TypeScale.label).foregroundStyle(look.faint).padding(.horizontal, 4).padding(.bottom, 4)
            ForEach(items) { item in
                Button { onTap(item) } label: {
                    HStack(spacing: 10) {
                        Text(Clock.time(item.date)).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                            .frame(width: 58, alignment: .leading)
                        Text(item.question).font(TypeScale.secondary).foregroundStyle(item.status == .removed ? look.faint : look.mute)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        switch item.status {
                        case .removed: Text("Removed").font(TypeScale.caption).foregroundStyle(look.faint)
                        case .working: BrailleSpinner(size: 10)
                        case .shown: Image(systemName: "arrow.up").font(.system(size: 10, weight: .semibold)).foregroundStyle(look.faint)
                        }
                    }
                    .padding(.horizontal, 4).padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(item.status == .removed ? "Removed from Today" : "Shows its answer")
            }
            GRActivityLink(quiet: true)
        }
    }
}

// MARK: Motion

extension AnyTransition {
    /// STYLE.md: appear at 96% scale, fading in with a 6pt drop; leave by fading and settling back to 96%.
    static var lcBlock: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: LCAppearModifier(on: false), identity: LCAppearModifier(on: true)),
            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
    }
}

struct LCAppearModifier: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content.scaleEffect(on ? 1 : 0.96, anchor: .top).opacity(on ? 1 : 0).offset(y: on ? 0 : -6)
    }
}
