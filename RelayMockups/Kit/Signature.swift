import SwiftUI

// MARK: Orb (ported from Relay's OrbCanvas, liquid sphere)

struct OrbView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var state: OrbState
    var size: CGFloat
    var animated = true
    /// Keep moving while idle. Only the composer's orb breathes at rest; every other orb (one beside each Coach turn,
    /// check-in cards, page headers) holds still until it's listening or working, because dozens of 30 fps canvases
    /// in the Today stream were a steady drain that made typing and scrolling lag (profiled 12 Oct).
    var breathesWhenIdle = false
    @Environment(\.look) var look

    var body: some View {
        core.accessibilityHidden(true).background {
            if let halo = look.orbHalo, state == .idle || state == .working {
                Circle().fill(RadialGradient(colors: [halo, halo.opacity(0)], center: .center, startRadius: size * 0.3, endRadius: size * 0.72))
                    .frame(width: size * 1.5, height: size * 1.5)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder var core: some View {
        if !reduceMotion && animated && (state != .idle || breathesWhenIdle) {
            TimelineView(.animation(minimumInterval: state == .idle ? 1 / 20 : 1 / 30)) { ctx in
                OrbCanvas(state: state, look: look, t: ctx.date.timeIntervalSinceReferenceDate)
            }
            .frame(width: size, height: size)
        } else {
            OrbCanvas(state: state, look: look, t: 2.4).frame(width: size, height: size)
        }
    }
}

struct OrbCanvas: View {
    var state: OrbState
    var look: Look
    var t: Double

    private var level: Double {
        switch state {
        case .listening: return 0.2 + 0.15 * abs(sin(t * 3.1))
        case .speaking: return 0.3 + 0.45 * abs(sin(t * 6) * sin(t * 1.3 + 1))
        case .working: return 0.25
        case .needs: return 0.15
        case .idle: return 0.06
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let w = min(size.width, size.height)
            let lv = level
            let (base, hi, shadow) = look.palette(state)
            let c = CGPoint(x: w / 2, y: w / 2)
            let r = w * 0.42 * (1 + lv * 0.08)
            var path = Path()
            var a = 0.0
            var first = true
            while a <= .pi * 2 + 0.01 {
                let wob = 1 + lv * 0.05 * sin(a * 3 + t * 2.4) + lv * 0.035 * sin(a * 5 - t * 3.3)
                let p = CGPoint(x: c.x + cos(a) * r * wob, y: c.y + sin(a) * r * wob)
                if first { path.move(to: p); first = false } else { path.addLine(to: p) }
                a += .pi / 40
            }
            path.closeSubpath()
            ctx.clip(to: path)
            ctx.fill(path, with: .radialGradient(Gradient(colors: [hi, base, shadow]),
                                                 center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.4), startRadius: 1, endRadius: r * 1.15))
            let spin = state == .working ? 1.6 : 0.6
            for i in 0..<3 {
                let ang = t * spin * (i % 2 == 0 ? 1 : -1) + Double(i) * 2.1
                let bc = CGPoint(x: c.x + cos(ang) * r * 0.45, y: c.y + sin(ang * 1.3) * r * 0.4)
                let br = r * (0.55 + lv * 0.25)
                ctx.fill(Path(ellipseIn: CGRect(x: bc.x - br, y: bc.y - br, width: br * 2, height: br * 2)),
                         with: .radialGradient(Gradient(colors: [(i == 1 ? shadow : hi).opacity(0.7), base.opacity(0)]),
                                               center: bc, startRadius: 0, endRadius: br))
            }
            let hc = CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.45)
            ctx.fill(path, with: .radialGradient(Gradient(colors: [.white.opacity(0.5), .white.opacity(0)]), center: hc, startRadius: 0, endRadius: r * 0.7))
        }
    }
}

/// Coach entry point: the orb in a native glass circle, top-right of every tab.
struct OrbButton: View {
    var state: OrbState = .idle
    @Environment(\.look) var look
    var body: some View {
        OrbView(state: state, size: 30)
            .frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Eden")
    }
}

// MARK: Braille spinner

struct BrailleSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var color: Color? = nil
    var size: CGFloat = 14
    @Environment(\.look) var look
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion)) { context in
            let frames = Array("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏")
            let i = reduceMotion ? 0 : Int(context.date.timeIntervalSinceReferenceDate * 10) % frames.count
            Text(String(frames[i])).font(.system(size: size * 1.35, weight: .bold, design: .monospaced))
                .foregroundStyle(color ?? look.accentInk)
                .frame(width: size * 1.3)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Usage ticks (macro / target progress)

/// A row of thin ticks instead of a bar. Ticks past the target turn amber. Optional gentle arch (Relay's original).
struct Ticks: View {
    var value: Double
    var target: Double
    var color: Color
    var count = 40
    var height: CGFloat = 14
    var arch = false
    @Environment(\.look) var look

    var body: some View {
        let scaleMax = max(target * 1.0, value)
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<count, id: \.self) { i in
                let pos = (Double(i) + 0.5) / Double(count) * scaleMax
                let on = pos <= value
                let over = on && pos > target
                Capsule(style: .continuous)
                    .fill(over ? look.amber : (on ? color : look.track))
                    .frame(height: arch ? height * (0.62 + 0.38 * sin(Double(i) / Double(count - 1) * .pi)) : height)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("\(Fmt.n(value)) of \(Fmt.n(target))")
    }
}

// MARK: Routine bars (30-day consistency)

enum DayMark { case hit, partial, miss, none }

struct RoutineBars: View {
    var marks: [DayMark]
    var height: CGFloat = 18
    var color: Color? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(fill(m))
            }
        }
        .frame(height: height)
    }
    func fill(_ m: DayMark) -> Color {
        switch m {
        case .hit: return color ?? look.accent
        case .partial: return (color ?? look.accent).opacity(0.38)
        case .miss: return look.track
        case .none: return look.track.opacity(0.5)
        }
    }
}

// MARK: Countdown approval ring

struct CountdownRing: View {
    var remaining: Double   // 0...1
    var label: String
    var size: CGFloat = 30
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            Circle().stroke(look.track, lineWidth: 2.5)
            Circle().trim(from: 0, to: remaining)
                .stroke(look.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(label).font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
        }
        .frame(width: size, height: size)
    }
}

// MARK: Thinking wheel (serif labels on a gentle curve)

struct ThinkingWheel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var options: [String]
    @Binding var selection: Int
    var width: CGFloat = 220
    @State private var dragStart: CGFloat?
    @Environment(\.look) var look

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(look.accent.opacity(0.6), lineWidth: 1)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(look.accentSoft.opacity(0.5)))
                .frame(width: width, height: 44)
            ForEach(options.indices, id: \.self) { i in
                let d = Double(i - selection)
                Text(options[i])
                    .font(.system(size: i == selection ? 22 : 17, weight: .regular, design: .serif))
                    .foregroundStyle(i == selection ? look.ink : look.mute)
                    .opacity(abs(d) > 2.5 ? 0 : (d == 0 ? 1 : (abs(d) > 1.5 ? 0.28 : 0.6)))
                    .scaleEffect(1 - min(abs(d), 2) * 0.06)
                    .rotationEffect(.degrees(d * 7))
                    .offset(x: abs(d) * abs(d) * 9 + abs(d) * 8, y: d * 38)
                    .onTapGesture { selection = i }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 170)
        .contentShape(Rectangle())
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22),
                                     .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .gesture(DragGesture(minimumDistance: 4).onChanged { value in
            if dragStart == nil { dragStart = value.location.y }
            let delta = value.location.y - (dragStart ?? 0)
            if abs(delta) > 30 { selection = max(0, min(options.count - 1, selection + (delta > 0 ? -1 : 1))); dragStart = value.location.y }
        }.onEnded { _ in dragStart = nil })
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: Capsule (active workout / rest timer)

struct WorkoutCapsule: View {
    var title: String
    var elapsed: String
    var rest: String?
    var restProgress: Double = 0.55
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            OrbView(state: .working, size: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                Text(elapsed).font(.system(size: 12).monospacedDigit()).foregroundStyle(look.mute)
            }
            Spacer(minLength: 8)
            if let rest {
                HStack(spacing: 6) {
                    CountdownRing(remaining: restProgress, label: "", size: 18)
                    Text(rest).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                }
            }
        }
        .padding(.horizontal, 14)
    }
}
