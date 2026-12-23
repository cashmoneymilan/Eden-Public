import SwiftUI

// MARK: Interaction-concept kit
//
// Shared pieces for the behaviour concepts (shots/concepts). Each concept is a short storyboard rendered
// with `--concept <area>-<optionID> --step <n>`.

let standardTabs: [(String, String)] = [("Today", "sun.max"), ("Food", "fork.knife"), ("Training", "dumbbell"),
                                         ("Trends", "chart.xyaxis.line"), ("Care", "heart.text.square")]

/// The real native TabView with the given tabs; only the selected tab has content.
struct AppShell<Content: View>: View {
    var tabs: [(String, String)] = standardTabs
    var selected: Int
    var capsule: Bool = false
    var accessory: AnyView? = nil
    @ViewBuilder var content: Content
    @Environment(\.look) var look

    var body: some View {
        let base = TabView(selection: .constant(selected)) {
            ForEach(tabs.indices, id: \.self) { i in
                Tab(tabs[i].0, systemImage: tabs[i].1, value: i) {
                    if i == selected { content } else { PageBackground() }
                }
            }
        }
        if let accessory {
            base.tabViewBottomAccessory { accessory.environment(\.look, look) }
        } else if capsule {
            base.tabViewBottomAccessory {
                WorkoutCapsule(title: "Upper A", elapsed: "32:14 · 11 of 18 sets", rest: "1:24").environment(\.look, look)
            }
        } else {
            base
        }
    }
}

/// A hand-built Liquid Glass tab bar, for structures the native TabView can't show (2 tabs + orb, + button).
struct GlassTabBar: View {
    var items: [(String, String)]
    var selected: Int
    var trailing: Trailing = .none
    enum Trailing { case none, orb, plus }
    @Environment(\.look) var look

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    let sel = i == selected
                    VStack(spacing: 3) {
                        Image(systemName: items[i].1).font(.system(size: 21, weight: .regular))
                        Text(items[i].0).font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(sel ? look.accentInk : look.ink)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background { if sel { Capsule().fill(look.isGlass ? Color.black.opacity(0.06) : Color.white.opacity(0.1)).padding(.horizontal, 4) } }
                }
            }
            .padding(5)
            .glassEffect(.regular, in: .capsule)
            switch trailing {
            case .none: EmptyView()
            case .orb:
                OrbView(state: .idle, size: 40).frame(width: 64, height: 64).glassEffect(.regular.interactive(), in: .circle)
            case .plus:
                Image(systemName: "plus").font(.system(size: 24, weight: .medium)).foregroundStyle(look.ink)
                    .frame(width: 64, height: 64).glassEffect(.regular.interactive(), in: .circle)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 2)
    }
}

// MARK: Voice

/// Live waveform. Bars follow a speech-like envelope so a still frame looks like someone mid-sentence.
struct VoiceWave: View {
    var color: Color
    var bars = 36
    var height: CGFloat = 54
    var barWidth: CGFloat = 3.5
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: barWidth * 0.9) {
                ForEach(0..<bars, id: \.self) { i in
                    let x = Double(i) / Double(bars - 1)
                    let env = 0.25 + 0.75 * pow(sin(x * .pi), 1.3)
                    let a = abs(sin(t * 5.1 + Double(i) * 0.55) * 0.6 + sin(t * 2.3 + Double(i) * 1.7) * 0.4)
                    let speech = 0.5 + 0.5 * abs(sin(Double(i) * 2.17 + 0.9))
                    Capsule().fill(color.opacity(0.55 + 0.45 * env))
                        .frame(width: barWidth, height: max(barWidth, height * env * (0.25 + 0.75 * a * speech)))
                }
            }
            .frame(height: height)
        }
    }
}

/// Live transcript: settled words in ink, the word being recognised in faint, and a caret.
struct LiveWords: View {
    var settled: String
    var live: String
    var size: CGFloat = 28
    var align: TextAlignment = .leading
    @Environment(\.look) var look
    var body: some View {
        (Text(settled).foregroundStyle(look.ink)
         + Text(live.isEmpty ? "" : " " + live).foregroundStyle(look.faint)
         + Text(" |").foregroundStyle(Look.listeningInk))
            .font(.system(size: size, weight: .regular, design: .serif))
            .lineSpacing(4)
            .multilineTextAlignment(align)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Look {
    static let listeningInk = Color(hex: 0xF09A72)
}

/// Concentric rings around a held control: shows a press-and-hold in a still.
struct HoldRings: View {
    var size: CGFloat
    var color: Color = Look.listeningInk
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let p = (t * 0.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Circle().stroke(color.opacity(0.45 * (1 - p)), lineWidth: 1.5)
                        .frame(width: size * (1 + p * 0.7), height: size * (1 + p * 0.7))
                }
            }
        }
        .frame(width: size * 1.7, height: size * 1.7)
        .allowsHitTesting(false)
    }
}

/// Listening state shared by every voice concept: orb, waveform, live words, timer.
struct ListeningPanel: View {
    var prompt: String
    var settled: String
    var live: String
    var elapsed: String = "0:06"
    var hint: String = "Release to send · drag down to cancel"
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                Circle().fill(Look.listeningInk).frame(width: 7, height: 7)
                Text(prompt).font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                Text(elapsed).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
            }
            LiveWords(settled: settled, live: live, size: 26)
            VoiceWave(color: Look.listeningInk, bars: 44, height: 46, barWidth: 3)
                .frame(maxWidth: .infinity)
            Text(hint).font(TypeScale.caption).foregroundStyle(look.faint).frame(maxWidth: .infinity)
        }
        .padding(20)
        .relaySurface(radius: 24)
    }
}

// MARK: Proposal / log card

struct LogItem {
    var name: String
    var amount: String
    var kcal: Int
    var protein: Int
    var badge: (BadgeKind, String)? = nil
    var flag: String? = nil
    /// Replaces the kcal / protein column (sets, supplements, check-in scores).
    var trailing: String? = nil
    var trailingDetail: String? = nil
}

struct LogCard: View {
    enum Mode { case countdown(Int, Double), approve, saved }
    var destination: String
    var symbol: String = "fork.knife"
    var title: String
    var detail: String? = nil
    var items: [LogItem] = []
    var nutrients: (String, String, String, String)? = nil
    var badge: (BadgeKind, String)? = nil
    var trust: String? = nil
    var mode: Mode
    var approveLabel = "Log it"
    var needsReason = "New meal · needs your OK"
    // Actions. Defaults are no-ops so the static concept frames keep compiling.
    var onStop: () -> Void = {}
    var onSaveNow: () -> Void = {}
    var onEdit: () -> Void = {}
    var onApprove: () -> Void = {}
    var onUndo: () -> Void = {}
    /// When set, the approve row also offers Discard.
    var onDiscard: (() -> Void)? = nil
    /// Replaces the Edit button (e.g. "Log on its own" for a set with no workout running).
    var secondaryLabel = "Edit"
    @Environment(\.look) var look

    var isApprove: Bool { if case .approve = mode { return true }; return false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if isApprove {
                    Circle().fill(look.amber).frame(width: 7, height: 7)
                    Text(needsReason).font(TypeScale.label).foregroundStyle(look.amber)
                } else {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                    Text(destination).font(TypeScale.label).foregroundStyle(look.mute)
                }
                Spacer()
                if let badge { Badge(kind: badge.0, text: badge.1) }
            }
            Text(title).font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            if let detail { Text(detail).font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 2) }
            if !items.isEmpty {
                VStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        let it = items[i]
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(it.name).font(TypeScale.body).foregroundStyle(look.ink)
                                HStack(spacing: 6) {
                                    Text(it.amount).font(TypeScale.label).foregroundStyle(look.mute)
                                    if let b = it.badge { Badge(kind: b.0, text: b.1).scaleEffect(0.9, anchor: .leading) }
                                }
                                if let f = it.flag {
                                    HStack(spacing: 5) {
                                        Image(systemName: "questionmark.circle").font(.system(size: 11, weight: .medium))
                                        Text(f).font(TypeScale.caption)
                                    }
                                    .foregroundStyle(look.amber).padding(.top, 2)
                                }
                            }
                            Spacer()
                            if let t = it.trailing {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(t).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                                    if let d = it.trailingDetail { Text(d).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute) }
                                }
                            } else {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(it.kcal)").font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                                    + Text(" kcal").font(TypeScale.caption).foregroundStyle(look.mute)
                                    Text("\(it.protein) g protein").font(TypeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
                                }
                            }
                        }
                        .padding(.vertical, 10)
                        if i < items.count - 1 { Rule() }
                    }
                }
                .padding(.top, 8)
            }
            if let n = nutrients {
                NutrientGrid(kcal: n.0, p: n.1, c: n.2, f: n.3).padding(.top, items.isEmpty ? 16 : 10)
            }
            if let trust {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield").font(.system(size: 11, weight: .medium))
                    Text(trust).font(TypeScale.caption)
                }
                .foregroundStyle(look.mute).padding(.top, 14)
            }
            Rule().padding(.vertical, 16)
            switch mode {
            case .countdown(let n, let r):
                HStack(spacing: 12) {
                    CountdownRing(remaining: r, label: "\(n)", size: 34)
                    Text("Saving in \(n)…").font(.system(size: 15)).foregroundStyle(look.ink)
                    Spacer()
                    Button(action: onStop) { pill("Stop", filled: false) }.buttonStyle(.plain)
                    Button(action: onSaveNow) { pill("Save now", filled: true) }.buttonStyle(.plain)
                }
            case .approve:
                HStack(spacing: 10) {
                    if let onDiscard {
                        Button("Discard", action: onDiscard).buttonStyle(RelayButton(kind: .ghost))
                            .fixedSize()
                    }
                    Button(secondaryLabel, action: onEdit).buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button(approveLabel, action: onApprove).buttonStyle(RelayButton(kind: .primary, full: true))
                }
            case .saved:
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
                    Text("Saved").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    Spacer()
                    Button("Undo", action: onUndo).font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                }
            }
        }
        .padding(18)
        .relaySurface(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(isApprove ? look.amber.opacity(0.55) : look.accent.opacity(0.45), lineWidth: 1))
    }

    func pill(_ t: String, filled: Bool) -> some View {
        Text(t).font(.system(size: 15, weight: .medium)).foregroundStyle(filled ? look.onPrimary : look.ink)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(height: 36)
            .background {
                if filled { Capsule().fill(look.primaryFill) }
                else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
            }
    }
}

/// Consequential change: old → new with Approve. Never auto-saves.
struct ChangeCard: View {
    var reason: String
    var title: String
    var rows: [(String, String, String)]   // label, old, new
    var note: String
    var approve = "Approve"
    var decline = "Not now"
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(look.amber).frame(width: 7, height: 7)
                Text(reason).font(TypeScale.label).foregroundStyle(look.amber)
            }
            Text(title).font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(rows[i].0).font(TypeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Text(rows[i].1).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.faint)
                            .strikethrough(rows[i].1 != rows[i].2, color: look.faint)
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)).foregroundStyle(look.faint)
                        Text(rows[i].2).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                            .frame(minWidth: 64, alignment: .trailing)
                    }
                    .padding(.vertical, 9)
                    if i < rows.count - 1 { Rule() }
                }
            }
            .padding(.top, 8)
            Text(note).font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 10)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(decline) {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button(approve) {}.buttonStyle(RelayButton(kind: .primary, full: true))
            }
            .padding(.top, 16)
        }
        .padding(18)
        .relaySurface(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.amber.opacity(0.55), lineWidth: 1))
    }
}

/// A one-line Coach voice inside any screen: small orb, plain sentence, optional actions.
struct CoachNote: View {
    var text: String
    var actions: [String] = []
    var stamp: String? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            OrbView(state: .idle, size: 26).padding(.top, 1)
            VStack(alignment: .leading, spacing: 10) {
                if let stamp { Text(stamp).font(TypeScale.caption).foregroundStyle(look.faint) }
                Text(text).font(.system(size: 15)).foregroundStyle(look.ink).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !actions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(actions.indices, id: \.self) { i in
                            Text(actions[i]).font(.system(size: 14, weight: .medium))
                                .foregroundStyle(i == 0 ? look.onPrimary : look.ink)
                                .padding(.horizontal, 13).frame(height: 32)
                                .background {
                                    if i == 0 { Capsule().fill(look.primaryFill) }
                                    else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
                                }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .relaySurface(radius: 18)
    }
}

// MARK: System surfaces (lock screen, Siri, notifications)

struct LifeIcon: View {
    var size: CGFloat = 20
    @Environment(\.look) var look
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x17171A), Color(hex: 0x050505)], startPoint: .top, endPoint: .bottom))
            .overlay(OrbView(state: .idle, size: size * 0.68, animated: false))
            .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .frame(width: size, height: size)
    }
}

struct Wallpaper: View {
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x0C0D14), Color(hex: 0x14111C), Color(hex: 0x0A0A0D)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [look.accent.opacity(0.35), .clear], center: UnitPoint(x: 0.15, y: 0.25), startRadius: 0, endRadius: 380)
            RadialGradient(colors: [Color(hex: 0x6E4FA8, 0.35), .clear], center: UnitPoint(x: 0.95, y: 0.55), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color(hex: 0xC9774E, 0.18), .clear], center: UnitPoint(x: 0.3, y: 0.95), startRadius: 0, endRadius: 360)
        }
        .ignoresSafeArea()
    }
}

struct LockScreen<Content: View>: View {
    var time = "9:41"
    var date = "Tuesday, October 6"
    var dim = false
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Wallpaper()
            if dim { Color.black.opacity(0.35).ignoresSafeArea() }
            VStack(spacing: 0) {
                Image(systemName: "lock.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).padding(.top, 6)
                Text(date).font(.system(size: 21, weight: .semibold)).foregroundStyle(.white.opacity(0.82)).padding(.top, 12)
                Text(time).font(.system(size: 104, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                    .tracking(-2).padding(.top, -10)
                content.padding(.top, 18)
                Spacer(minLength: 0)
                HStack {
                    lockButton("flashlight.off.fill")
                    Spacer()
                    lockButton("camera.fill")
                }
                .padding(.horizontal, 44).padding(.bottom, 14)
            }
            .padding(.horizontal, 14)
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
    }
    func lockButton(_ s: String) -> some View {
        Image(systemName: s).font(.system(size: 20)).foregroundStyle(.white)
            .frame(width: 52, height: 52).glassEffect(.regular, in: .circle)
    }
}

/// iOS notification / Live Activity platter.
struct Platter<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black.opacity(0.42)))
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }
}

struct NotificationPlatter: View {
    var title: String
    var bodyText: String
    var when: String = "now"
    var body: some View {
        Platter {
            HStack(alignment: .top, spacing: 11) {
                LifeIcon(size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        Spacer()
                        Text(when).font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                    }
                    Text(bodyText).font(.system(size: 15)).foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Apple Intelligence Siri edge glow.
struct SiriGlow: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 9) / 9
            let g = LinearGradient(colors: [Color(hex: 0xF2A65A), Color(hex: 0xE8607A), Color(hex: 0xB46BF0), Color(hex: 0x5E9BF5), Color(hex: 0x5FD3C6), Color(hex: 0xF2A65A)],
                                   startPoint: UnitPoint(x: t, y: 0), endPoint: UnitPoint(x: 1 - t, y: 1))
            ZStack {
                RoundedRectangle(cornerRadius: 62, style: .continuous).strokeBorder(g, lineWidth: 16).blur(radius: 14)
                RoundedRectangle(cornerRadius: 62, style: .continuous).strokeBorder(g, lineWidth: 4).blur(radius: 2)
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(false)
    }
}

/// Small tag that says which concept step a frame shows; sits under the Sample mark.
struct StepTag: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        Text(text).font(.system(size: 10, weight: .medium)).tracking(0.4).foregroundStyle(look.faint.opacity(0.75))
    }
}

// MARK: Compact metric tile

struct MiniStat: View {
    var label: String
    var value: String
    var unit: String? = nil
    var target: String? = nil
    var color: Color? = nil
    var progress: Double? = nil
    var note: String? = nil
    var noteGood: Bool? = nil
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let color { Circle().fill(color).frame(width: 6, height: 6) }
                Text(label).font(TypeScale.caption).foregroundStyle(look.mute)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                if let unit { Text(unit).font(TypeScale.caption).foregroundStyle(look.mute) }
                if let target { Text("/ " + target).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            if let progress, let color {
                Ticks(value: progress, target: 1, color: color, count: 16, height: 7)
            }
            if let note {
                Text(note).font(TypeScale.caption).foregroundStyle(noteGood == nil ? look.faint : (noteGood! ? look.good : look.amber))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
