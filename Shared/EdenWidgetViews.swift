import AppIntents
import SwiftUI
import WidgetKit

// Widget views, shared so the app can render them in a DEBUG gallery (--widget-gallery). The extension owns the
// Widget configurations in EdenWidgets/EdenWidgets.swift.

// MARK: Palette (STYLE.md, black surface)

enum EW {
    static let panel = Color(red: 0.055, green: 0.055, blue: 0.063)
    static let ink = Color(red: 0.93, green: 0.93, blue: 0.93)
    static let mute = Color(red: 0.60, green: 0.60, blue: 0.63)
    static let faint = Color(red: 0.37, green: 0.37, blue: 0.40)
    static let accent = Color(red: 0.247, green: 0.62, blue: 0.42)
    static let accentInk = Color(red: 0.36, green: 0.76, blue: 0.54)
    static let kcal = Color(red: 0.94, green: 0.52, blue: 0.37)
    static let protein = Color(red: 0.88, green: 0.48, blue: 0.71)
    static let carbs = Color(red: 0.37, green: 0.74, blue: 0.91)
    static let fat = Color(red: 0.86, green: 0.76, blue: 0.37)
    static let amber = Color(red: 0.91, green: 0.60, blue: 0.30)
    static let track = Color.white.opacity(0.08)

    static func recovery(_ v: Double) -> Color {
        v >= 67 ? Color(red: 0.25, green: 0.75, blue: 0.44) : v >= 34 ? Color(red: 0.91, green: 0.77, blue: 0.28) : Color(red: 0.89, green: 0.33, blue: 0.30)
    }
    static func g(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0))) }
    static func hours(_ h: Double) -> String { "\(Int(h)) h \(String(format: "%02d", Int((h - Double(Int(h))) * 60)))" }
    static func url(_ path: String) -> URL { URL(string: "\(EdenShared.urlScheme)://\(path)")! }
}

struct Orb: View {
    var size: CGFloat = 14
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(red: 0.75, green: 0.94, blue: 0.83), EW.accentInk, Color(red: 0.14, green: 0.47, blue: 0.29), Color(red: 0.07, green: 0.24, blue: 0.15)],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.7))
            .frame(width: size, height: size)
            .shadow(color: EW.accentInk.opacity(0.45), radius: size * 0.3)
    }
}

struct Label2: View {
    @EdenTypography private var fontScale
    var text: String
    var orb = false
    var body: some View {
        HStack(spacing: 5) {
            if orb { Orb(size: 13) }
            Text(text.uppercased()).font(.system(size: 11 * fontScale, weight: .semibold)).tracking(0.3).foregroundStyle(EW.mute)
        }
    }
}

/// Signed out, or nothing synced yet.
struct EmptyStateView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Orb(size: 18)
            Spacer(minLength: 0)
            Text(snapshot == nil ? "Open Eden to set up" : "Open \(snapshot?.appName ?? "Eden") to sign in")
                .font(.system(size: 14 * fontScale, weight: .semibold)).foregroundStyle(EW.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StaleNote: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot
    var body: some View {
        if snapshot.isStale {
            Text("as of \(snapshot.updatedAt.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 10 * fontScale)).foregroundStyle(EW.faint)
        }
    }
}

struct Ring: View {
    var value: Double
    var color: Color
    var width: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(EW.track, lineWidth: width)
            Circle().trim(from: 0, to: min(1, max(0, value)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

extension View {
    func edenBackground() -> some View { containerBackground(EW.panel, for: .widget) }
}



struct RecoveryView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            VStack(alignment: .leading, spacing: 0) {
                if let r = s.recovery {
                    Label2(text: "Recovery · \(s.recoverySource ?? "WHOOP")")
                    HStack(alignment: .center) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(EW.g(r)).font(.system(size: 34 * fontScale, weight: .semibold, design: .rounded)).foregroundStyle(EW.recovery(r))
                            Text("%").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(EW.mute)
                        }
                        Spacer(minLength: 0)
                        Ring(value: r / 100, color: EW.recovery(r), width: 6).frame(width: 46, height: 46)
                    }
                    .padding(.top, 12)
                } else {
                    Label2(text: "Sleep")
                    Text(s.sleepHours.map(EW.hours) ?? "—").font(.system(size: 28 * fontScale, weight: .semibold, design: .rounded))
                        .foregroundStyle(EW.ink).padding(.top, 12)
                }
                Spacer(minLength: 6)
                if let h = s.sleepHours, s.recovery != nil {
                    (Text(EW.hours(h)).foregroundStyle(EW.ink) + Text(" sleep").foregroundStyle(EW.mute)).font(.system(size: 12 * fontScale))
                }
                if let hrv = s.hrv {
                    (Text("HRV \(EW.g(hrv))").foregroundStyle(EW.ink) + Text(s.hrvNote.map { " · \($0)" } ?? "").foregroundStyle(EW.mute))
                        .font(.system(size: 12 * fontScale))
                }
                StaleNote(snapshot: s)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct TodayRingsView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            VStack(alignment: .leading, spacing: 0) {
                Label2(text: "Today")
                ZStack {
                    Ring(value: s.kcalTarget > 0 ? s.kcal / s.kcalTarget : 0, color: EW.kcal, width: 7).frame(width: 60, height: 60)
                    Ring(value: s.proteinTarget > 0 ? s.protein / s.proteinTarget : 0, color: EW.protein, width: 7).frame(width: 38, height: 38)
                }
                .padding(.top, 10)
                Spacer(minLength: 6)
                (Text("\(EW.g(s.proteinLeft)) g").foregroundStyle(EW.protein).fontWeight(.semibold) + Text(" protein left").foregroundStyle(EW.mute))
                    .font(.system(size: 13 * fontScale))
                (Text(EW.g(s.kcalLeft)).foregroundStyle(EW.kcal).fontWeight(.semibold) + Text(" kcal left").foregroundStyle(EW.mute))
                    .font(.system(size: 13 * fontScale))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct QuickLogView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            VStack(alignment: .leading, spacing: 10) {
                Label2(text: s.appName, orb: true)
                HStack(spacing: 8) {
                    if let meal = s.usualMealName {
                        Button(intent: LogUsualMealIntent()) { tile("fork.knife", s.usualMealLabel ?? "Usual meal", meal) }
                    } else {
                        Link(destination: EW.url("food")) { tile("fork.knife", "Log food", "opens Eden") }
                    }
                    Button(intent: TickSupplementsIntent()) {
                        tile("pills", s.supplementsLabel ?? "Supplements", s.supplementsDue > 0 ? "\(s.supplementsDue) to tick" : "all ticked",
                             tint: s.supplementsDue > 0 ? EW.amber : nil)
                    }
                    .disabled(s.supplementsDue == 0)
                    Button(intent: WeighInIntent()) { tile("scalemass", "Weigh in", s.lastWeight.map { "last \(s.weightText($0))" } ?? "opens Eden") }
                    Button(intent: TalkToEdenIntent()) { tile(nil, "Talk to \(s.coachName)", "opens Eden", highlight: true) }
                }
                .buttonStyle(.plain)
            }
        } else { EmptyStateView(snapshot: snapshot) }
    }

    func tile(_ symbol: String?, _ title: String, _ detail: String, tint: Color? = nil, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let symbol { Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(tint ?? EW.mute) } else { Orb(size: 20) }
            Spacer(minLength: 4)
            Text(title).font(.system(size: 11.5 * fontScale, weight: .semibold)).foregroundStyle(EW.ink).lineLimit(2).minimumScaleFactor(0.85)
            Text(detail).font(.system(size: 11 * fontScale)).foregroundStyle(EW.mute).lineLimit(2)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(highlight ? EW.accent.opacity(0.22) : Color.white.opacity(0.07), in: .rect(cornerRadius: 14))
        .overlay { if let tint { RoundedRectangle(cornerRadius: 14).stroke(tint.opacity(0.5), lineWidth: 1) } }
    }
}

struct DayView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            VStack(alignment: .leading, spacing: 12) {
                Label2(text: "\(Date.now.formatted(.dateTime.weekday(.wide))) · \(s.appName)", orb: true)
                if !s.daybreakLocked(at: .now), let line = s.briefLine {
                    Text(line).font(.system(size: 16 * fontScale, design: .serif)).foregroundStyle(EW.ink).lineLimit(3)
                }
                HStack(spacing: 10) {
                    macro("Protein", s.protein, s.proteinTarget, EW.protein)
                    macro("Kcal", s.kcal, s.kcalTarget, EW.kcal)
                    macro("Carbs", s.carbs, s.carbsTarget, EW.carbs)
                    macro("Fat", s.fat, s.fatTarget, EW.fat)
                }
                VStack(spacing: 8) {
                    ForEach(Array(s.next.prefix(4).enumerated()), id: \.element.id) { i, item in
                        if i > 0 { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.75) }
                        HStack(spacing: 10) {
                            Circle().stroke(Color.white.opacity(0.28), lineWidth: 1.6).frame(width: 20, height: 20)
                            Text(item.title).font(.system(size: 13.5 * fontScale)).foregroundStyle(EW.ink).lineLimit(1)
                            Spacer(minLength: 4)
                            if let t = item.time { Text(t).font(.system(size: 12 * fontScale)).foregroundStyle(item.overdue ? EW.amber : EW.mute) }
                        }
                    }
                }
                Spacer(minLength: 0)
                StaleNote(snapshot: s)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }

    func macro(_ name: String, _ v: Double, _ target: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.system(size: 11 * fontScale)).foregroundStyle(EW.mute)
            (Text(EW.g(v)).foregroundStyle(EW.ink).fontWeight(.semibold) + Text("/\(EW.g(target))").foregroundStyle(EW.mute))
                .font(.system(size: 13 * fontScale)).lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(EW.track)
                    Capsule().fill(color).frame(width: g.size.width * min(1, target > 0 ? v / target : 0))
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity)
    }
}

struct LockView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    /// The DEBUG gallery sets this; widgets read the real family from the environment.
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var environmentFamily

    var body: some View {
        let s = snapshot
        switch familyOverride ?? environmentFamily {
        case .accessoryInline:
            if let s, s.signedIn {
                Text([s.recovery.map { "Recovery \(EW.g($0))%" }, "\(EW.g(s.proteinLeft)) g protein left"].compactMap { $0 }.joined(separator: " · "))
            } else { Text("Open Eden") }
        case .accessoryCircular:
            if let s, s.signedIn, let r = s.recovery {
                Gauge(value: r, in: 0...100) { Text("REC") } currentValueLabel: { Text(EW.g(r)) }
                    .gaugeStyle(.accessoryCircular)
            } else if let s, s.signedIn {
                Gauge(value: min(s.protein, s.proteinTarget), in: 0...max(1, s.proteinTarget)) { Text("PROT") } currentValueLabel: { Text(EW.g(s.protein)) }
                    .gaugeStyle(.accessoryCircular)
            } else { Image(systemName: "leaf") }
        default:
            if let s, s.signedIn, let first = s.next.first {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Next · \(first.title)").font(.system(size: 13 * fontScale, weight: .semibold)).lineLimit(1)
                    if let t = first.time { Text(t).font(.system(size: 13 * fontScale)) }
                    if s.next.count > 1 { Text("Then \(s.next[1].title)\(s.next[1].time.map { " at \($0)" } ?? "")").font(.system(size: 12 * fontScale)).opacity(0.75).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let s, s.signedIn {
                VStack(alignment: .leading) {
                    Text("Nothing left today").font(.system(size: 13 * fontScale, weight: .semibold))
                    Text("\(EW.g(s.proteinLeft)) g protein to go").font(.system(size: 12 * fontScale)).opacity(0.75)
                }
            } else { Text("Open Eden to sign in").font(.system(size: 13 * fontScale)) }
        }
    }
}


// MARK: Live workout (shared so the DEBUG gallery can render it)

#if canImport(ActivityKit)
struct RestText: View {
    @EdenTypography private var fontScale
    var state: WorkoutActivityAttributes.ContentState
    var size: CGFloat
    var alignment: TextAlignment = .trailing
    var body: some View {
        if let end = state.restEndsAt, end > .now {
            Text(timerInterval: Date.now...end, countsDown: true)
                .font(.system(size: size * fontScale, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(EW.accentInk).multilineTextAlignment(alignment)
        } else {
            Text(state.startedAt, style: .timer)
                .font(.system(size: size * fontScale, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(EW.ink).multilineTextAlignment(alignment)
        }
    }
}

struct ActivityButtons: View {
    @EdenTypography private var fontScale
    var body: some View {
        HStack(spacing: 8) {
            Button(intent: LogSetIntent()) {
                Text("Log set").font(.system(size: 14 * fontScale, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(EW.accent, in: .rect(cornerRadius: 14)).foregroundStyle(.white)
            }
            .layoutPriority(1)
            Button(intent: ShortenRestIntent()) { small("\(WorkoutRestAdjustment.shorten.label) s") }
            Button(intent: ExtendRestIntent()) { small("\(WorkoutRestAdjustment.extend.label) s") }
        }
        .buttonStyle(.plain)
    }

    func small(_ t: String) -> some View {
        Text(t).font(.system(size: 14 * fontScale, weight: .semibold).monospacedDigit()).frame(width: 74).padding(.vertical, 9)
            .background(Color.white.opacity(0.12), in: .rect(cornerRadius: 14)).foregroundStyle(EW.ink)
    }
}

struct LockActivityView: View {
    @EdenTypography private var fontScale
    var attributes: WorkoutActivityAttributes
    var state: WorkoutActivityAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Orb(size: 18)
                Text(attributes.routine).font(.system(size: 15 * fontScale, weight: .semibold)).foregroundStyle(EW.ink)
                Text(state.startedAt, style: .relative).font(.system(size: 12 * fontScale)).foregroundStyle(EW.mute).lineLimit(1)
                Spacer()
                Text(state.setLabel).font(.system(size: 12 * fontScale)).foregroundStyle(EW.mute)
            }
            HStack(alignment: .center, spacing: 12) {
                RestText(state: state, size: 34, alignment: .leading)
                    .frame(width: 104, alignment: .leading)
                VStack(alignment: .center, spacing: 2) {
                    Text(state.exercise).font(.system(size: 16 * fontScale, weight: .semibold)).foregroundStyle(EW.ink)
                        .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85)
                    if let n = state.nextLine { Text(n).font(.system(size: 12 * fontScale)).foregroundStyle(EW.mute).lineLimit(1).minimumScaleFactor(0.85) }
                }
                .frame(maxWidth: .infinity)
            }
            ActivityButtons()
        }
        .padding(16)
    }
}
#endif

// MARK: Second set — Supplements, Rhythm, Metric, Weight, Daybreak, Next dose, Recovery (medium)

nonisolated enum EdenMetric: String, CaseIterable, Sendable {
    case protein, calories, steps, sleep, weight, recovery
    var title: String {
        switch self {
        case .protein: "Protein"; case .calories: "Calories"; case .steps: "Steps"
        case .sleep: "Sleep"; case .weight: "Weight"; case .recovery: "Recovery"
        }
    }
}

struct WidgetTick: View {
    var on: Bool
    var body: some View {
        ZStack {
            Circle().stroke(on ? EW.accent : Color.white.opacity(0.28), lineWidth: 1.6)
            if on { Circle().fill(EW.accent); Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
        }
        .frame(width: 20, height: 20)
    }
}

struct SupplementsWidgetView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var medium = false
    var body: some View {
        if let s = snapshot, s.signedIn, let list = s.supplements {
            let left = list.filter { !$0.taken }.count
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label2(text: "Supplements")
                    Spacer()
                    Text(left == 0 ? "All done" : "\(left) left").font(.system(size: 11 * fontScale, weight: .semibold))
                        .foregroundStyle(left == 0 ? EW.accentInk : EW.amber)
                }
                if list.isEmpty {
                    Spacer()
                    Text("No supplements in your plan").font(.system(size: 13 * fontScale)).foregroundStyle(EW.mute)
                } else {
                    let shown = Array(list.prefix(medium ? 6 : 3))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: medium ? 2 : 1),
                              alignment: .leading, spacing: 7) {
                        ForEach(shown) { item in
                            Button(intent: TickOneSupplementIntent(item.id)) {
                                HStack(spacing: 8) {
                                    WidgetTick(on: item.taken)
                                    Text(item.name).font(.system(size: 13 * fontScale, weight: .medium)).foregroundStyle(item.taken ? EW.mute : EW.ink).lineLimit(1)
                                    if let t = item.time, medium {
                                        Text(t.replacingOccurrences(of: ":00", with: "")).font(.system(size: 10.5 * fontScale)).foregroundStyle(EW.faint).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(item.taken)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct RhythmWidgetView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var medium = false
    var body: some View {
        if let s = snapshot, s.signedIn {
            let done = s.weekSessions ?? 0, target = max(1, s.weekTarget ?? 4)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Label2(text: "Rhythm")
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(done)").font(.system(size: 34 * fontScale, weight: .semibold, design: .rounded)).foregroundStyle(done >= target ? EW.accentInk : EW.ink)
                        Text("/\(target)").font(.system(size: 17 * fontScale, weight: .medium, design: .rounded)).foregroundStyle(EW.mute)
                    }
                    .padding(.top, 8)
                    Text("sessions this week").font(.system(size: 11.5 * fontScale)).foregroundStyle(EW.mute)
                    Spacer(minLength: 6)
                    HStack(spacing: 5) {
                        ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { i, d in
                            VStack(spacing: 3) {
                                Capsule().fill((s.weekDays ?? []).indices.contains(i) && s.weekDays![i] ? EW.accentInk : EW.track)
                                    .frame(width: 11, height: 22)
                                Text(d).font(.system(size: 9 * fontScale, weight: .medium)).foregroundStyle(EW.faint)
                            }
                        }
                    }
                    if let w = s.streakWeeks, w > 0 {
                        Text("\(w)-week rhythm").font(.system(size: 11 * fontScale)).foregroundStyle(EW.mute).padding(.top, 5)
                    }
                }
                if medium {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Next").font(.system(size: 11 * fontScale)).foregroundStyle(EW.mute)
                        Text(s.nextRoutine ?? "No routine set").font(.system(size: 18 * fontScale, weight: .semibold)).foregroundStyle(EW.ink).lineLimit(2)
                        Spacer(minLength: 0)
                        if s.nextRoutine != nil {
                            Button(intent: StartWorkoutIntent()) {
                                Label(s.workoutActive == true ? "Open workout" : "Start", systemImage: "play.fill")
                                    .font(.system(size: 14 * fontScale, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(EW.accent, in: .rect(cornerRadius: 14)).foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct MetricWidgetView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var metric: EdenMetric
    var body: some View {
        if let s = snapshot, s.signedIn {
            let (value, unit, detail, progress, color) = numbers(s)
            VStack(alignment: .leading, spacing: 0) {
                Label2(text: metric.title)
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(value).font(.system(size: 34 * fontScale, weight: .semibold, design: .rounded)).foregroundStyle(EW.ink).minimumScaleFactor(0.6).lineLimit(1)
                    Text(unit).font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(EW.mute)
                }
                Text(detail).font(.system(size: 11.5 * fontScale)).foregroundStyle(EW.mute).lineLimit(1)
                if let progress {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(EW.track)
                            Capsule().fill(color).frame(width: g.size.width * min(1, max(0, progress)))
                        }
                    }
                    .frame(height: 6).padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }

    func numbers(_ s: EdenSnapshot) -> (String, String, String, Double?, Color) {
        switch metric {
        case .protein: return (EW.g(s.protein), "g", "\(EW.g(s.proteinLeft)) g left of \(EW.g(s.proteinTarget))", s.proteinTarget > 0 ? s.protein / s.proteinTarget : nil, EW.protein)
        case .calories: return (EW.g(s.kcal), "kcal", "\(EW.g(s.kcalLeft)) left of \(EW.g(s.kcalTarget))", s.kcalTarget > 0 ? s.kcal / s.kcalTarget : nil, EW.kcal)
        case .steps:
            let st = s.steps ?? 0, t = s.stepsTarget ?? 8000
            return (st.formatted(.number.precision(.fractionLength(0))), "", "of \(t.formatted(.number.precision(.fractionLength(0)))) today", t > 0 ? st / t : nil, EW.accentInk)
        case .sleep: return (s.sleepHours.map(EW.hours) ?? "—", "", "last night", s.sleepHours.map { $0 / 8 }, Color(red: 0.65, green: 0.61, blue: 0.95))
        case .weight:
            let trend = s.weightTrendPerWeek.map { s.weightTrendText($0) } ?? "no trend yet"
            return (s.lastWeight.map { String(format: "%.1f", s.weightValue($0)) } ?? "—", s.weightSymbol, trend, nil, EW.accentInk)
        case .recovery: return (s.recovery.map(EW.g) ?? "—", "%", s.recoverySource.map { "from \($0)" } ?? "no recovery today", s.recovery.map { $0 / 100 }, EW.recovery(s.recovery ?? 0))
        }
    }
}

struct WeightWidgetView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            let w = (s.weights ?? []).map { s.weightValue($0) }
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Label2(text: "Weight · 30 days")
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(s.lastWeight.map { String(format: "%.1f", s.weightValue($0)) } ?? "—").font(.system(size: 30 * fontScale, weight: .semibold, design: .rounded)).foregroundStyle(EW.ink)
                        Text(s.weightSymbol).font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(EW.mute)
                    }
                    .padding(.top, 8)
                    if let t = s.weightTrendPerWeek {
                        Text(s.weightTrendText(t)).font(.system(size: 12 * fontScale, weight: .medium)).foregroundStyle(EW.mute)
                    }
                    Spacer(minLength: 0)
                    Text("Trend from your daily weigh-ins").font(.system(size: 10.5 * fontScale)).foregroundStyle(EW.faint)
                }
                Sparkline(values: w).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct Sparkline: View {
    @EdenTypography private var fontScale
    var values: [Double]
    var body: some View {
        GeometryReader { g in
            if values.count >= 2, let lo = values.min(), let hi = values.max() {
                let span = max(0.5, hi - lo)
                let pts = values.enumerated().map { i, v in
                    CGPoint(x: g.size.width * CGFloat(i) / CGFloat(values.count - 1), y: g.size.height * (1 - CGFloat((v - lo) / span)) * 0.9 + g.size.height * 0.05)
                }
                ZStack {
                    Path { p in p.addLines(pts) }.stroke(EW.accentInk, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if let last = pts.last { Circle().fill(EW.accentInk).frame(width: 7, height: 7).position(last) }
                }
            } else {
                Text("Weigh in a few times to see a trend").font(.system(size: 11 * fontScale)).foregroundStyle(EW.faint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct DaybreakWidgetView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var at: Date = .now
    var body: some View {
        if let s = snapshot, s.signedIn, s.daybreakLocked(at: at) {
            Label("Daybreak · Eden Plus", systemImage: "lock.fill").foregroundStyle(EW.ink)
        } else if let s = snapshot, s.signedIn {
            VStack(alignment: .leading, spacing: 6) {
                Label2(text: "Daybreak", orb: true)
                Text(s.verdict ?? "Good morning").font(.system(size: 21 * fontScale, weight: .regular, design: .serif)).foregroundStyle(EW.ink).lineLimit(1)
                if let line = s.briefLine {
                    Text(line.replacingOccurrences(of: (s.verdict ?? "") + ". ", with: "")).font(.system(size: 12 * fontScale)).foregroundStyle(EW.mute).lineLimit(1)
                }
                Spacer(minLength: 2)
                ForEach(Array((s.priorities ?? []).prefix(2).enumerated()), id: \.offset) { _, p in
                    HStack(spacing: 7) {
                        Circle().fill(EW.accentInk).frame(width: 5, height: 5)
                        Text(p).font(.system(size: 12.5 * fontScale)).foregroundStyle(EW.ink).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct NextDoseWidgetView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            VStack(alignment: .leading, spacing: 4) {
                Label2(text: "Next dose")
                if let name = s.nextDoseName {
                    Spacer(minLength: 2)
                    Text(name).font(.system(size: 17 * fontScale, weight: .semibold)).foregroundStyle(EW.ink).lineLimit(1).minimumScaleFactor(0.8)
                    Text(s.nextDoseWhen ?? "No schedule").font(.system(size: 13 * fontScale)).foregroundStyle((s.nextDoseWhen ?? "").contains("overdue") ? EW.amber : EW.mute)
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    if let site = s.lastSite { Text("Last: \(site)").font(.system(size: 11 * fontScale)).foregroundStyle(EW.faint).lineLimit(1) }
                } else {
                    Spacer()
                    Text("No medication or peptide plan").font(.system(size: 13 * fontScale)).foregroundStyle(EW.mute)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct RecoveryMediumView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot?
    var body: some View {
        if let s = snapshot, s.signedIn {
            HStack(spacing: 16) {
                ZStack {
                    Ring(value: (s.recovery ?? 0) / 100, color: EW.recovery(s.recovery ?? 0), width: 9)
                    VStack(spacing: 0) {
                        Text(s.recovery.map(EW.g) ?? "—").font(.system(size: 26 * fontScale, weight: .semibold, design: .rounded)).foregroundStyle(EW.ink)
                        Text("recovery").font(.system(size: 10 * fontScale)).foregroundStyle(EW.mute)
                    }
                }
                .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 9) {
                    Label2(text: "Recovery · \(s.recoverySource ?? "WHOOP")")
                    row("Sleep", s.sleepHours.map(EW.hours) ?? "—")
                    row("HRV", s.hrv.map { "\(EW.g($0)) ms" + (s.hrvNote.map { " · \($0)" } ?? "") } ?? "—")
                    row("Strain", s.strain.map { String(format: "%.1f", s.weightValue($0)) } ?? "—")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { EmptyStateView(snapshot: snapshot) }
    }
    func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(EW.mute); Spacer(); Text(v).foregroundStyle(EW.ink) }.font(.system(size: 13 * fontScale))
    }
}

// MARK: Now (changes itself through the day; EdenMoments.swift)

struct NowWidgetView: View {
    var snapshot: EdenSnapshot?
    var at: Date
    var medium = false

    var body: some View {
        if let s = snapshot, s.signedIn {
            switch EdenMoments.moment(s, at: at) {
            case .workout: WorkoutNowView(snapshot: s)
            case .dose: NextDoseWidgetView(snapshot: s)
            case .train: TrainNowView(snapshot: s, medium: medium)
            case .supplements: SupplementsWidgetView(snapshot: s, medium: medium)
            case .daybreak: if medium || s.daybreakLocked(at: at) { DaybreakWidgetView(snapshot: s, at: at) } else { RecoveryView(snapshot: s) }
            case .windDown: WindDownView(snapshot: s, medium: medium)
            case .fuel: if medium { FuelMediumView(snapshot: s) } else { TodayRingsView(snapshot: s) }
            }
        } else { EmptyStateView(snapshot: snapshot) }
    }
}

struct WorkoutNowView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label2(text: "Workout", orb: true)
            Spacer(minLength: 2)
            Text(snapshot.nextRoutine ?? "In progress").font(.system(size: 19 * fontScale, weight: .semibold)).foregroundStyle(EW.ink).lineLimit(2)
            Text("In progress").font(.system(size: 12.5 * fontScale)).foregroundStyle(EW.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TrainNowView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot
    var medium = false
    var body: some View {
        let s = snapshot
        let when = s.trainingAt.map { "around " + $0.formatted(date: .omitted, time: .shortened) } ?? "today"
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label2(text: "Up next")
                Text(s.nextRoutine ?? "Workout").font(.system(size: (medium ? 22 : 19) * fontScale, weight: .semibold)).foregroundStyle(EW.ink)
                    .lineLimit(2).minimumScaleFactor(0.85).padding(.top, 4)
                Text(when).font(.system(size: 12.5 * fontScale)).foregroundStyle(EW.mute)
                Spacer(minLength: 6)
                if !medium { start }
            }
            if medium {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(s.weekSessions ?? 0) of \(s.weekTarget ?? 4) this week").font(.system(size: 12.5 * fontScale)).foregroundStyle(EW.mute)
                    if let r = s.recovery {
                        (Text("Recovery ").foregroundStyle(EW.mute) + Text("\(EW.g(r))%").foregroundStyle(EW.recovery(r)).fontWeight(.semibold))
                            .font(.system(size: 12.5 * fontScale))
                    }
                    Spacer(minLength: 0)
                    start
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var start: some View {
        Button(intent: StartWorkoutIntent()) {
            Label("Start", systemImage: "play.fill")
                .font(.system(size: 14 * fontScale, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(EW.accent, in: .rect(cornerRadius: 14)).foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

struct WindDownView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot
    var medium = false
    var body: some View {
        let s = snapshot
        let left = (s.supplements ?? []).filter { !$0.taken }
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label2(text: "Wind-down")
                Image(systemName: "moon.stars").font(.system(size: 20)).foregroundStyle(EW.accentInk).padding(.top, 6)
                Spacer(minLength: 4)
                Text(s.lightsOutAt.map { "Lights out " + $0.formatted(date: .omitted, time: .shortened) } ?? "Time to wind down")
                    .font(.system(size: 15 * fontScale, weight: .semibold)).foregroundStyle(EW.ink).lineLimit(2).minimumScaleFactor(0.85)
                if !medium {
                    Text(left.isEmpty ? "Supplements done" : "\(left.count) supplement\(left.count == 1 ? "" : "s") left")
                        .font(.system(size: 12 * fontScale)).foregroundStyle(left.isEmpty ? EW.mute : EW.amber)
                }
            }
            if medium {
                VStack(alignment: .leading, spacing: 7) {
                    Text(left.isEmpty ? "Supplements done" : "Before bed").font(.system(size: 11 * fontScale)).foregroundStyle(EW.mute)
                    ForEach(left.prefix(3)) { item in
                        Button(intent: TickOneSupplementIntent(item.id)) {
                            HStack(spacing: 8) {
                                WidgetTick(on: false)
                                Text(item.name).font(.system(size: 13 * fontScale, weight: .medium)).foregroundStyle(EW.ink).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    if s.proteinLeft > 0 {
                        Text("\(EW.g(s.proteinLeft)) g protein left today").font(.system(size: 11.5 * fontScale)).foregroundStyle(EW.faint).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FuelMediumView: View {
    @EdenTypography private var fontScale
    var snapshot: EdenSnapshot
    var body: some View {
        let s = snapshot
        HStack(spacing: 16) {
            TodayRingsView(snapshot: s)
            VStack(alignment: .leading, spacing: 8) {
                Text("Carbs \(EW.g(s.carbs)) / \(EW.g(s.carbsTarget)) g").font(.system(size: 12.5 * fontScale)).foregroundStyle(EW.mute)
                Text("Fat \(EW.g(s.fat)) / \(EW.g(s.fatTarget)) g").font(.system(size: 12.5 * fontScale)).foregroundStyle(EW.mute)
                Spacer(minLength: 0)
                if let meal = s.usualMealName {
                    Button(intent: LogUsualMealIntent()) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.usualMealLabel ?? "Usual meal").font(.system(size: 11 * fontScale)).foregroundStyle(EW.mute)
                            Text("Log \(meal)").font(.system(size: 13.5 * fontScale, weight: .semibold)).foregroundStyle(EW.ink).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
                        .background(EW.track, in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
