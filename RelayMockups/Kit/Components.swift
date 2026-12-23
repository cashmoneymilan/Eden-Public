import SwiftUI

// MARK: Headers

/// Title block for pushed screens (native back button lives in the nav bar above).
struct DetailHeader: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var title: String
    var subtitle: String?
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(typeScale.pageTitle).foregroundStyle(look.ink)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle { Text(subtitle).font(typeScale.subtitle).foregroundStyle(look.mute) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionHeader: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var title: String
    var detail: String? = nil
    var action: String? = nil
    @Environment(\.look) var look
    var body: some View {
        EdenAdaptiveRow(alignment: .firstTextBaseline) {
            Text(title).accessibilityAddTraits(.isHeader).font(typeScale.section).foregroundStyle(look.ink)
            if let detail { Text(detail).font(typeScale.label).foregroundStyle(look.faint) }
            Spacer()
            if let action {
                Text(action).font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: Panels and lines

struct Panel<Content: View>: View {
    var padding: CGFloat = 18
    var radius: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .relaySurface(radius: radius)
    }
}

struct Rule: View {
    var inset: CGFloat = 0
    @Environment(\.look) var look
    var body: some View { Rectangle().fill(look.rule).frame(height: 0.5).padding(.leading, inset) }
}

/// A list line: leading glyph, title + detail, trailing value. No card.
struct Line<Trailing: View>: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var symbol: String? = nil
    var symbolColor: Color? = nil
    var title: String
    var detail: String? = nil
    var chevron = false
    @ViewBuilder var trailing: Trailing
    @Environment(\.look) var look
    var body: some View {
        EdenAdaptiveRow(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 15, weight: .regular))
                    .foregroundStyle(symbolColor ?? look.mute).frame(width: 22)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(typeScale.body).foregroundStyle(look.ink)
                if let detail { Text(detail).font(typeScale.label).foregroundStyle(look.mute) }
            }
            Spacer(minLength: 8)
            trailing
            if chevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint) }
        }
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension Line where Trailing == EmptyView {
    init(symbol: String? = nil, symbolColor: Color? = nil, title: String, detail: String? = nil, chevron: Bool = false) {
        self.init(symbol: symbol, symbolColor: symbolColor, title: title, detail: detail, chevron: chevron) { EmptyView() }
    }
}

struct Value: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var text: String
    var unit: String? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(text).font(.system(size: 16 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
            if let unit { Text(unit).font(typeScale.label).foregroundStyle(look.mute) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Chips and badges

struct Chip: View {
    @EdenTypography private var fontScale
    var text: String
    var symbol: String? = nil
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .medium)) }
            Text(text).font(.system(size: 12 * fontScale))
        }
        .foregroundStyle(look.mute)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(look.isGlass ? Color.black.opacity(0.1) : Color.white.opacity(0.12)))
    }
}

enum BadgeKind { case estimate, barcode, verified, queued, accent, library }

struct Badge: View {
    @EdenTypography private var fontScale
    var kind: BadgeKind
    var text: String
    @Environment(\.look) var look
    var body: some View {
        let (fg, bg, sym): (Color, Color, String) = {
            switch kind {
            case .estimate: return (look.amber, look.amberSoft, "sparkle")
            case .barcode: return (look.ink, look.raise, "barcode")
            case .verified: return (look.good, look.good.opacity(0.14), "checkmark.seal")
            case .queued: return (look.mute, look.raise, "icloud.and.arrow.up")
            case .accent: return (look.accentInk, look.accentSoft, "circle.fill")
            case .library: return (look.mute, look.raise, "books.vertical")
            }
        }()
        HStack(spacing: 4) {
            Image(systemName: sym).font(.system(size: 10, weight: .semibold))
            Text(text).font(.system(size: 12 * fontScale, weight: .medium))
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(bg))
    }
}

// MARK: Buttons

struct RelayButton: ButtonStyle {
    @Environment(\.dynamicTypeSize) private var textSize
    @EdenTypography private var fontScale
    enum Kind { case primary, secondary, ghost, accent }
    var kind: Kind = .primary
    var full = false
    var destructive = false
    var compact = false
    @Environment(\.look) var look
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16 * fontScale, weight: kind == .ghost ? .regular : .medium))
            .lineLimit(textSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(textSize.isAccessibilitySize ? 1 : 0.75)
            .multilineTextAlignment(.center)
            .padding(.horizontal, kind == .ghost ? 8 : 16)
            .padding(.vertical, textSize.isAccessibilitySize ? 10 : 0)
            .frame(minHeight: textSize.isAccessibilitySize ? 44 : (compact ? 40 : 48))
            .frame(maxWidth: full ? .infinity : nil)
            .foregroundStyle(fg)
            .background {
                switch kind {
                case .primary: RoundedRectangle(cornerRadius: 14, style: .continuous).fill(look.primaryFill)
                case .accent: RoundedRectangle(cornerRadius: 14, style: .continuous).fill(look.accent)
                case .secondary: RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.16))
                case .ghost: Color.clear
                }
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .padding(.vertical, compact && !textSize.isAccessibilitySize ? -2 : 0)
    }
    var fg: Color {
        if destructive { return look.red }
        switch kind {
        case .primary: return look.onPrimary
        case .accent: return look.onAccent
        case .secondary: return look.ink
        case .ghost: return look.mute
        }
    }
}

// MARK: Stat block

struct Stat: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var label: String
    var value: String
    var unit: String? = nil
    var note: String? = nil
    var noteColor: Color? = nil
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(typeScale.label).foregroundStyle(look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(typeScale.numberSmall).foregroundStyle(look.ink)
                if let unit { Text(unit).font(typeScale.label).foregroundStyle(look.mute) }
            }
            if let note { Text(note).font(typeScale.caption).foregroundStyle(noteColor ?? look.mute) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Change vs baseline, e.g. "▲ 2 vs 30-day".
struct Delta: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var text: String
    var good: Bool?
    @Environment(\.look) var look
    var body: some View {
        Text(text).font(typeScale.caption.monospacedDigit())
            .foregroundStyle(good == nil ? look.mute : (good! ? look.good : look.amber))
    }
}

// MARK: Sample mark

struct SampleMark: View {
    @EdenTypography private var fontScale
    @Environment(\.look) var look
    var body: some View {
        Text("Sample")
            .font(.system(size: 10 * fontScale, weight: .medium))
            .tracking(0.6)
            .foregroundStyle(look.faint.opacity(0.75))
    }
}

// MARK: Page scaffold

/// Scrolling page on the Life background, with a scroll-to anchor for screenshot states.
struct Page<Content: View>: View {
    var spacing: CGFloat = 26
    var scrollTarget: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) { content }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .clipped()
            .protoQAScroll()
            .background(PageBackground())
            .overlay(alignment: .top) { TopFade() }
            .onAppear {
                if let target = scrollTarget ?? Mock.current.scroll {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo(target, anchor: .top) }
                }
            }
        }
    }
}

/// Content fades out under the status bar (root pages have no nav bar to do it).
struct TopFade: View {
    @Environment(\.look) var look
    var body: some View {
        GeometryReader { g in
            LinearGradient(stops: [.init(color: look.bg, location: 0), .init(color: look.bg.opacity(0.85), location: 0.55), .init(color: look.bg.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: g.safeAreaInsets.top + 14)
                .ignoresSafeArea(edges: .top)
        }
        .allowsHitTesting(false)
    }
}

// MARK: Coach environment action

private struct OpenCoachKey: EnvironmentKey { static let defaultValue: () -> Void = {} }
extension EnvironmentValues {
    var openCoach: () -> Void {
        get { self[OpenCoachKey.self] }
        set { self[OpenCoachKey.self] = newValue }
    }
}
