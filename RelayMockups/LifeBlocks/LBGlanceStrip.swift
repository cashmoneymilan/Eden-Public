import SwiftUI

/// The always-on glance: food so far against target, recovery, plan, the next thing. Tap opens the Today sheet
/// (the shell decides how). While a workout runs it becomes the workout capsule.
///
/// With `onCell` (Life Next) each cell is its own button (food, recovery, plan, the next thing; the chevron opens
/// Today), and with `onStart` a lift that's due today turns the last cell into a Start button.
enum LBGlanceCell { case food, recovery, plan, next, today }

struct LBGlanceStrip: View {
    var onTap: () -> Void = {}
    var onCell: ((LBGlanceCell) -> Void)? = nil
    var onStart: ((Routine) -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if store.training.active != nil {
            Button(action: onTap) {
                LiveWorkoutCapsule().frame(height: 54).frame(maxWidth: .infinity)
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
        } else if let onCell {
            cells(onCell)
        } else {
            Button(action: onTap) { glance }.buttonStyle(.plain)
        }
    }

    /// The routine the Start cell starts: today's lift, when one is due and nothing is running.
    var startable: Routine? {
        guard onStart != nil, store.training.active == nil, store.trainingDue else { return nil }
        return store.training.nextRoutine
    }

    var glance: some View {
        let t = store.totalsSoFar(store.todayKey)
        let targets = store.todayTargets
        let rec = store.lbBodyToday?.recovery
        let done = store.lbPlanDone, total = store.lbPlanTotal
        let next = store.lbNext
        return HStack(spacing: 0) {
            foodCell
            divider
            recoveryCell
            divider
            planCell
            if let next {
                divider
                cell {
                    value(next.value)
                    label(next.label)
                }
            }
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
                .padding(.leading, 4)
        }
        .padding(.leading, 14).padding(.trailing, 12).frame(height: 54)
        .relaySurface(radius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibility(t, targets: targets, rec: rec, done: done, total: total, next: next))
        .accessibilityHint("Opens Today")
    }

    /// Life Next's strip (matches the phone, Nov 2026): FOOD / RECOVERY / PLAN columns, each a small caps label, the
    /// value, a thin progress bar and one line under it; a round accent play button when a lift is due; and a centred
    /// "Today ⌄" button under the card that opens the Today sheet.
    func cells(_ open: @escaping (LBGlanceCell) -> Void) -> some View {
        let t = store.totalsSoFar(store.todayKey)
        let targets = store.todayTargets
        let rec = store.lbBodyToday?.recovery
        let done = store.lbPlanDone, total = store.lbPlanTotal
        let start = startable
        let nextLine: String = {
            if let r = store.training.nextRoutine, store.training.active == nil { return "\(r.name) next" }
            return store.lbNext?.label ?? "Plan"
        }()
        let bodyTag = store.lbBodyDayTag.replacingOccurrences(of: " · ", with: "")
        return VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                stripTap("Food so far", { open(.food) }) {
                    column("Food", value: Fmt.n(t.kcal), unit: "kcal",
                           progress: targets.kcal > 0 ? t.kcal / targets.kcal : 0, tint: Domain.protein(look),
                           line: targets.protein > 0 ? "\(Fmt.n(t.protein)) / \(Fmt.n(targets.protein)) g" : "\(Fmt.n(t.protein)) g protein",
                           lineTint: Domain.protein(look))
                }
                stripTap("Recovery", { open(.recovery) }) {
                    column("Recovery", value: rec.map { Fmt.n($0) } ?? "–", unit: rec == nil ? "" : "%",
                           dot: rec.map { Domain.recovery($0, look) },
                           progress: (rec ?? 0) / 100, tint: rec.map { Domain.recovery($0, look) } ?? look.faint,
                           line: rec == nil ? "No data" : (bodyTag.isEmpty ? "today" : "from \(bodyTag)"), lineTint: look.mute)
                }
                stripTap("Plan", { open(.plan) }) {
                    column("Plan", value: total == 0 ? "None" : "\(done)", unit: total == 0 ? "" : "of \(total)",
                           progress: total == 0 ? 0 : Double(done) / Double(total), tint: look.accent,
                           line: nextLine, lineTint: look.mute)
                }
                if let start, let onStart {
                    Button { onStart(start) } label: {
                        Image(systemName: "play.fill").font(.system(size: 18, weight: .bold))
                            .foregroundStyle(look.onAccent)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(look.accent))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Start \(start.name)")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .fixedSize(horizontal: false, vertical: true)
            .relaySurface(radius: 20)
            Button { open(.today) } label: {
                HStack(spacing: 4) {
                    Text("Today").font(TypeScale.micro)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(look.mute)
                .frame(minWidth: 88, minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Today")
        }
    }

    func stripTap<C: View>(_ a11y: String, _ action: @escaping () -> Void, @ViewBuilder _ c: () -> C) -> some View {
        Button(action: action) { c().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(a11y)
    }

    func column(_ title: String, value: String, unit: String, dot: Color? = nil, progress: Double, tint: Color,
                line: String, lineTint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(TypeScale.micro.weight(.medium)).tracking(0.6).foregroundStyle(look.mute).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 } }
                Text(value).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(look.ink)
                if !unit.isEmpty { Text(unit).font(TypeScale.micro).foregroundStyle(look.mute) }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(look.rule)
                    Capsule().fill(tint).frame(width: max(0, min(1, progress)) * g.size.width)
                }
            }
            .frame(height: 3)
            Text(line).font(TypeScale.micro.monospacedDigit()).foregroundStyle(lineTint).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func tap<C: View>(_ a11y: String, _ action: @escaping () -> Void, @ViewBuilder _ c: () -> C) -> some View {
        Button(action: action) { c().frame(maxHeight: .infinity).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(a11y)
    }

    var foodCell: some View {
        let t = store.totalsSoFar(store.todayKey)
        let targets = store.todayTargets
        return cell {
            value("\(Fmt.n(t.kcal)) kcal")
            Text(targets.protein > 0 ? "\(Fmt.n(t.protein)) / \(Fmt.n(targets.protein)) g" : "\(Fmt.n(t.protein)) g protein")
                .font(TypeScale.micro.monospacedDigit()).foregroundStyle(Domain.protein(look)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    var recoveryCell: some View {
        let rec = store.lbBodyToday?.recovery
        return cell {
            if let rec {
                HStack(spacing: 5) {
                    Circle().fill(Domain.recovery(rec, look)).frame(width: 7, height: 7)
                    value("\(Fmt.n(rec))%")
                }
            } else {
                Text("No data").font(.system(size: 15, weight: .medium)).foregroundStyle(look.mute).lineLimit(1)
            }
            label("Recovery" + store.lbBodyDayTag)
        }
    }

    var planCell: some View {
        let done = store.lbPlanDone, total = store.lbPlanTotal
        return cell {
            value(total == 0 ? "None" : "\(done) of \(total)")
            label("Plan")
        }
    }

    func value(_ s: String) -> some View {
        Text(s).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
            .lineLimit(1).minimumScaleFactor(0.75)
    }
    func label(_ s: String) -> some View {
        Text(s).font(TypeScale.micro.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1).minimumScaleFactor(0.7)
    }
    func cell<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) { c() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var divider: some View { Rectangle().fill(look.rule).frame(width: 0.75, height: 28).padding(.horizontal, 8) }

    func accessibility(_ t: Macros, targets: FoodModel.Targets, rec: Double?, done: Int, total: Int,
                       next: (value: String, label: String)?) -> String {
        var parts: [String] = []
        parts.append(targets.kcal > 0 ? "\(Fmt.n(t.kcal)) of \(Fmt.n(targets.kcal)) calories" : "\(Fmt.n(t.kcal)) calories")
        parts.append(targets.protein > 0 ? "\(Fmt.n(t.protein)) of \(Fmt.n(targets.protein)) grams protein" : "\(Fmt.n(t.protein)) grams protein")
        parts.append(rec.map { "recovery \(Fmt.n($0)) percent" } ?? "no recovery data")
        parts.append("plan \(done) of \(total)")
        if let next { parts.append("next \(next.value), \(next.label)") }
        return parts.joined(separator: ", ")
    }
}
