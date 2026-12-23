import SwiftUI

// Shared pieces for the Level 3 frames: the glance strip, the composer / command bar, stamps, compact log cards,
// the Pages menu and the brief as a Coach message. Everything reads the store; nothing here writes it.

// MARK: Top bar

/// "Today" with the date, plus History (search) and Settings. Thin, so the conversation gets the height.
struct L3TopBar: View {
    var title = "Today"
    var subtitle: String
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 26, design: .serif)).foregroundStyle(look.ink)
                Text(subtitle).font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Spacer()
            L3Circle(symbol: "magnifyingglass", label: "Search history")
            L3Circle(symbol: "gearshape", label: "Settings")
        }
    }
}

struct L3Circle: View {
    var symbol: String
    var label: String
    var size: CGFloat = 40
    @Environment(\.look) var look
    var body: some View {
        Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(look.mute)
            .frame(width: size, height: size)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(label)
    }
}

// MARK: Glance strip

/// The always-on glance: food so far, recovery, plan, the next thing. Tap expands it into the full Today sheet.
struct L3GlanceStrip: View {
    var next: (value: String, label: String)
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let t = store.totalsSoFar(store.todayKey)
        let rec = store.body.today?.recovery
        HStack(spacing: 0) {
            cell {
                Text("\(Fmt.n(t.kcal)) kcal").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text("\(Fmt.n(t.protein)) g protein").font(TypeScale.micro.monospacedDigit()).foregroundStyle(Domain.protein(look))
            }
            divider
            cell {
                HStack(spacing: 5) {
                    Circle().fill(Domain.recovery(rec ?? 0, look)).frame(width: 7, height: 7)
                    Text(rec.map { "\(Fmt.n($0))%" } ?? "–").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                }
                Text("Recovery").font(TypeScale.micro).foregroundStyle(look.mute)
            }
            divider
            cell {
                Text("\(store.r2PlanDone) of \(store.care.commandments.count)").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                Text("Plan").font(TypeScale.micro).foregroundStyle(look.mute)
            }
            divider
            cell {
                Text(next.value).font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.8)
                Text(next.label).font(TypeScale.micro.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
            }
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
                .padding(.leading, 4)
        }
        .padding(.leading, 14).padding(.trailing, 12).frame(height: 54)
        .relaySurface(radius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Today")
    }

    func cell<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) { c() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var divider: some View { Rectangle().fill(look.rule).frame(width: 0.75, height: 28).padding(.horizontal, 8) }
}

/// While a workout runs the strip becomes the workout capsule (Today's workout mode, in one line).
struct L3WorkoutStrip: View {
    var body: some View {
        LiveWorkoutCapsule().frame(height: 54).glassEffect(.regular.interactive(), in: .capsule)
    }
}

extension AppStore {
    /// The strip's "next thing" at a scene time.
    @MainActor func l3Next(_ scene: L3Scene) -> (value: String, label: String) {
        if scene.hour < 10 { return ("Breakfast", "logging now") }
        if scene.hour < 17, let r = training.routines.first(where: { $0.name == "Upper B" }) {
            return (r.name, usualTrainingStart.map { Clock.time($0) } ?? "5:30 PM")
        }
        if scene.hour < 20 { return ("Dinner", "usually 7:30 PM") }
        return ("Check-in", "tonight")
    }
}

// MARK: Composer (F) and command bar (G)

struct L3Composer: View {
    var placeholder = "Ask or tell Life…"
    var pages = true
    var pagesOn = false
    /// A one-tap reply the composer offers (a set during a workout).
    var suggestion: (String, String)? = nil
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let suggestion {
                HStack(spacing: 7) {
                    Image(systemName: "plus.circle.fill").font(.system(size: 14)).foregroundStyle(look.accentInk)
                    Text(suggestion.0).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                    Text(suggestion.1).font(TypeScale.label).foregroundStyle(look.mute)
                }
                .padding(.horizontal, 13).frame(height: 36)
                .background(Capsule().fill(look.accentSoft))
                .overlay(Capsule().strokeBorder(look.accent.opacity(0.35), lineWidth: 0.75))
                .padding(.leading, pages ? 60 : 4)
            }
            HStack(spacing: 10) {
                if pages {
                    Image(systemName: "square.grid.2x2").font(.system(size: 17)).foregroundStyle(pagesOn ? look.accentInk : look.ink)
                        .frame(width: 50, height: 50)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Pages")
                }
                HStack(spacing: 10) {
                    Text(placeholder).font(TypeScale.body).foregroundStyle(look.faint).lineLimit(1)
                    Spacer(minLength: 4)
                    OrbView(state: .idle, size: 30).frame(width: 40, height: 40)
                        .accessibilityLabel("Hold to talk")
                }
                .padding(.leading, 18).padding(.trailing, 6).frame(height: 52)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
    }
}

// MARK: Stream pieces

struct L3Stamp: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        Text(text).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint).frame(maxWidth: .infinity)
    }
}

/// A logged meal, compact: what, when, kcal and protein, how it was read, Undo.
struct L3LogChip: View {
    var entry: FoodEntry
    var how: String
    var undo = true
    /// One row: how it was read joins the time line, no footer.
    var compact = false
    @Environment(\.look) var look
    var body: some View {
        let m = entry.macros
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "fork.knife").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
                    .frame(width: 32, height: 32).background(Circle().fill(look.raise))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.meal.title) · \(Clock.time(entry.time))\(compact ? " · " + how : "")").lineLimit(1).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute)
                    Text(entry.displayTitle).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Fmt.n(m.kcal)).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                        Text("kcal").font(TypeScale.caption).foregroundStyle(look.mute)
                    }
                    Text("\(Fmt.n(m.protein)) g protein").font(TypeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
                }
            }
            if !compact {
            Rule().padding(.top, 10)
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(look.good)
                Text(how).font(TypeScale.caption).foregroundStyle(look.mute).lineLimit(1)
                Spacer()
                if undo { Text("Undo").font(.system(size: 13, weight: .medium)).foregroundStyle(look.accentInk) }
            }
            .padding(.top, 8)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .relaySurface(radius: 16)
    }
}

/// Quiet action row under a block (Pin to Today, the full numbers).
struct L3BlockActions: View {
    var items: [(String, String)]
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 18) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Image(systemName: items[i].0).font(.system(size: 12, weight: .medium))
                    Text(items[i].1).font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(i == 0 ? look.accentInk : look.mute)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}

// MARK: Morning brief

/// The morning brief in words: one serif line from last night, then the two things that matter today.
struct L3BriefWords {
    var line: String
    var today: String
    @MainActor init(_ store: AppStore) {
        if let d = store.body.today {
            let h = store.normal { $0.hrv }
            let hrv = d.hrv < h.lo ? "HRV below your normal" : (d.hrv > h.hi ? "HRV above your normal" : "HRV in your normal")
            line = "\(Fmt.hm(d.sleepHours)) asleep, recovery \(Fmt.n(d.recovery))%, \(hrv)."
        } else {
            line = "No sleep data for last night."
        }
        let ps = store.brief.priorities.map { p -> String in
            let t = p.title
            return t.prefix(1).lowercased() + t.dropFirst()
        }
        today = ps.isEmpty ? "Nothing pressing today." : "Today: " + ps.joined(separator: ", and ") + "."
    }
}

/// The adjustment the brief carries, if the data calls for one (consequential: Not now / approve).
struct L3BriefAdjustment: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if let adj = store.brief.adjustment {
            AdjustmentCard(adjustment: adj, onDecline: {}, onApprove: {})
        }
    }
}

// MARK: Pages menu (F)

struct L3PagesMenu: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let key = store.todayKey
        let t = store.totalsSoFar(key)
        let taken = store.dosesSoFar(key).count
        let sups = store.care.supplements.count
        let avg = store.weightAverage()
        VStack(alignment: .leading, spacing: 0) {
            Text("Open a page").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
            row("fork.knife", "Food", "\(Fmt.n(t.kcal)) of \(Fmt.n(store.food.targets.kcal)) kcal · diary and search")
            Rule(inset: 52)
            row("dumbbell", "Training", "\(store.sessionsThisWeek) of \(PlanTargets.sessionsPerWeek) this week · routines, history")
            Rule(inset: 52)
            row("heart.text.square", "Care", "Plan \(store.r2PlanDone) of \(store.care.commandments.count) · \(taken) of \(sups) supplements")
            Rule(inset: 52)
            row("scalemass", "Body", avg.map { "7-day average \(Fmt.one($0)) lb · sleep, heart" } ?? "Sleep, heart, weight")
        }
        .padding(.bottom, 6)
        .frame(width: 330)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    func row(_ s: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: s).font(.system(size: 15)).foregroundStyle(look.ink).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 19, design: .serif)).foregroundStyle(look.ink)
                Text(detail).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
    }
}

// MARK: Search highlight

/// Marks every case-insensitive match of `query` in `text`.
func l3Highlight(_ text: String, _ query: String, look: Look) -> AttributedString {
    var a = AttributedString(text)
    guard !query.isEmpty else { return a }
    var start = a.startIndex
    while let r = a[start...].range(of: query, options: .caseInsensitive) {
        a[r].backgroundColor = look.accent.opacity(look.isGlass ? 0.22 : 0.32)
        a[r].foregroundColor = look.ink
        start = r.upperBound
    }
    return a
}

/// A trusted meal that saves itself, compact: what, kcal and protein, and the countdown with Stop / Save now.
struct L3CountdownChip: View {
    var meal: String
    var title: String
    var items: [FoodItem]
    var left = 3
    var progress = 0.62
    @Environment(\.look) var look
    var body: some View {
        let m = items.macros
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "fork.knife").font(.system(size: 13, weight: .medium)).foregroundStyle(look.mute)
                    .frame(width: 32, height: 32).background(Circle().fill(look.raise))
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal).font(TypeScale.caption).foregroundStyle(look.mute)
                    Text(title).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Fmt.n(m.kcal)).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                        Text("kcal").font(TypeScale.caption).foregroundStyle(look.mute)
                    }
                    Text("\(Fmt.n(m.protein)) g protein").font(TypeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
                }
            }
            Text(items.map { "\($0.name) \($0.amount)" }.joined(separator: " · "))
                .font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(1).padding(.top, 8).padding(.leading, 44)
            Rule().padding(.top, 10)
            HStack(spacing: 10) {
                CountdownRing(remaining: progress, label: "\(left)", size: 28)
                Text("Saving in \(left)…").font(.system(size: 15)).foregroundStyle(look.ink).fixedSize()
                Spacer(minLength: 4)
                pill("Stop", filled: false)
                pill("Save now", filled: true)
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .relaySurface(radius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(look.accent.opacity(0.4), lineWidth: 1))
    }
    func pill(_ t: String, filled: Bool) -> some View {
        Text(t).font(.system(size: 14, weight: .medium)).foregroundStyle(filled ? look.onPrimary : look.ink)
            .padding(.horizontal, 13).frame(height: 32)
            .background {
                if filled { Capsule().fill(look.primaryFill) }
                else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
            }
    }
}
