import SwiftUI

// MARK: Life × Relay tokens
//
// One accent (state-driven, like Relay), neutrals, and a small set of restrained domain colours
// that only appear where the colour carries meaning (macros, recovery, sleep).

enum Accent: String, CaseIterable {
    case indigo, green, yellow, maroon, steel, silver, obsidian
    var title: String {
        switch self {
        case .indigo: return "Indigo"; case .green: return "Green"; case .yellow: return "Pastel yellow"
        case .maroon: return "Maroon"; case .steel: return "Steel blue"; case .silver: return "Silver"; case .obsidian: return "Obsidian"
        }
    }
}
enum Material: String { case black, glass }

/// What Coach is doing, as the orb shows it. Same five states as Relay.
enum OrbState: String { case idle, listening, working, needs, speaking }

extension Color {
    init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: opacity)
    }
}

struct Look {
    var material: Material
    var accentKind: Accent

    var isGlass: Bool { material == .glass }
    var scheme: ColorScheme { isGlass ? .light : .dark }

    /// Pigment, highlight, shadow for the orb, per state. "Working" is Life's accent.
    func palette(_ state: OrbState) -> (Color, Color, Color) {
        switch state {
        case .idle:
            // Life change: at rest the orb carries the accent (identity), with idle motion. Relay's slate is kept for "paused".
            return palette(.working)
        case .listening: return (Color(hex: 0xE8754D), Color(hex: 0xFFE0AC), Color(hex: 0x6B2F1D))
        case .needs: return (Color(hex: 0xE89A4D), Color(hex: 0xFFE6C4), Color(hex: 0x6B3A1D))
        case .working:
            switch accentKind {
            case .green: return (Color(hex: 0x3F9E6B), Color(hex: 0xCFF1DC), Color(hex: 0x123524))
            case .indigo: return (Color(hex: 0x6F7BF7), Color(hex: 0xD7DCFF), Color(hex: 0x26305E))
            case .yellow: return (Color(hex: 0xE6CF78), Color(hex: 0xFFF7D6), Color(hex: 0x6B5A1C))
            case .maroon: return (Color(hex: 0x9A3442), Color(hex: 0xF2B8BF), Color(hex: 0x3A0E15))
            case .steel: return (Color(hex: 0x5B84B1), Color(hex: 0xD9E7F5), Color(hex: 0x1D3149))
            case .silver: return (Color(hex: 0xAEB3BC), Color(hex: 0xFFFFFF), Color(hex: 0x3E424A))
            // Obsidian: a near-black glass sphere. The highlight and halo carry it, not the pigment.
            case .obsidian: return (Color(hex: 0x24222B), Color(hex: 0x9C97AE), Color(hex: 0x020203))
            }
        case .speaking:
            // Green accent would collide with Relay's teal, so speaking moves to Ice.
            return accentKind == .green || accentKind == .steel
                ? (accentKind == .green ? (Color(hex: 0x7FA8F0), Color(hex: 0xE6F0FF), Color(hex: 0x1F3866))
                                        : (Color(hex: 0x4FB3A1), Color(hex: 0xE3FFF4), Color(hex: 0x1F4A52)))
                : (Color(hex: 0x4FB3A1), Color(hex: 0xE3FFF4), Color(hex: 0x1F4A52))
        }
    }

    /// Accent for fills (ticks, bars, toggles).
    var accent: Color {
        switch accentKind {
        // Obsidian's pigment is near-black; fills (ticks, toggles) use a smoky graphite so they read on black.
        case .obsidian: return isGlass ? Color(hex: 0x2A2830) : Color(hex: 0x6E6A7C)
        case .silver: return isGlass ? Color(hex: 0x8D929C) : Color(hex: 0xB4B9C2)
        case .yellow: return isGlass ? Color(hex: 0xD9BC4F) : Color(hex: 0xE6CF78)
        default: return palette(.working).0
        }
    }
    /// Text/glyph colour on top of an accent fill.
    var onAccent: Color {
        switch accentKind {
        case .yellow, .silver: return Color(hex: 0x16161A)
        case .obsidian: return isGlass ? .white : Color(hex: 0xF4F3F8)
        default: return .white
        }
    }
    /// Whether the orb gets a soft halo (needed for silver/obsidian, which have little colour of their own).
    var orbHalo: Color? {
        switch accentKind {
        case .obsidian: return isGlass ? Color(hex: 0x3B3747, 0.35) : Color(hex: 0xB7B0D0, 0.30)
        case .silver: return isGlass ? Color(hex: 0x8D929C, 0.35) : Color(hex: 0xE4E8F0, 0.28)
        default: return nil
        }
    }
    /// Accent for text and glyphs: brighter on black, deeper on white glass so it keeps contrast.
    var accentInk: Color {
        switch (accentKind, isGlass) {
        case (.green, false): return Color(hex: 0x5CC28A)
        case (.green, true): return Color(hex: 0x23774A)
        case (.indigo, false): return Color(hex: 0x8C96FA)
        case (.indigo, true): return Color(hex: 0x4A55D6)
        case (.yellow, false): return Color(hex: 0xEDD98C)
        case (.yellow, true): return Color(hex: 0x86700F)
        case (.maroon, false): return Color(hex: 0xE07F8C)
        case (.maroon, true): return Color(hex: 0x8E2F3B)
        case (.steel, false): return Color(hex: 0x93B4D9)
        case (.steel, true): return Color(hex: 0x3A6491)
        case (.silver, false): return Color(hex: 0xD5D9E0)
        case (.silver, true): return Color(hex: 0x5D626C)
        case (.obsidian, false): return Color(hex: 0xC2BDD4)
        case (.obsidian, true): return Color(hex: 0x24222B)
        }
    }
    var accentSoft: Color { accent.opacity(isGlass ? 0.14 : 0.18) }

    // Neutrals
    var bg: Color { isGlass ? Color(hex: 0xEEEFF2) : Color(hex: 0x090909) }
    var ink: Color { isGlass ? Color(hex: 0x141418) : Color(hex: 0xEDEDEE) }
    var mute: Color { isGlass ? Color(hex: 0x55555E) : Color(hex: 0x9A9AA1) }
    var faint: Color { isGlass ? Color(hex: 0x8A8A93) : Color(hex: 0x5F5F66) }
    var hairline: Color { isGlass ? Color.white.opacity(0.75) : Color.white.opacity(0.09) }
    /// Divider between lines inside a panel.
    var rule: Color { isGlass ? Color.black.opacity(0.08) : Color.white.opacity(0.07) }
    var track: Color { isGlass ? Color.black.opacity(0.08) : Color.white.opacity(0.09) }
    var raise: Color { isGlass ? Color.white.opacity(0.55) : Color(hex: 0x151518) }
    var primaryFill: Color { ink }
    var onPrimary: Color { isGlass ? .white : Color(hex: 0x0A0A0B) }

    // Signals (shared, never the accent)
    var amber: Color { isGlass ? Color(hex: 0xB8650F) : Color(hex: 0xE89A4D) }
    var amberSoft: Color { Color(hex: 0xE89A4D, isGlass ? 0.16 : 0.16) }
    var red: Color { isGlass ? Color(hex: 0xC93C37) : Color(hex: 0xFF6B6B) }
    var good: Color { isGlass ? Color(hex: 0x2F8A57) : Color(hex: 0x5FC48A) }
}

/// Restrained domain colours. They only appear where meaning needs them.
enum Domain {
    // Four distinct macro colours, none of them the accent.
    static func calories(_ l: Look) -> Color { l.isGlass ? Color(hex: 0xD9603A) : Color(hex: 0xF0845E) }
    static func protein(_ l: Look) -> Color { l.isGlass ? Color(hex: 0xC2468C) : Color(hex: 0xE07AB4) }
    static func carbs(_ l: Look) -> Color { l.isGlass ? Color(hex: 0x1E8DC2) : Color(hex: 0x5EBCE8) }
    static func fat(_ l: Look) -> Color { l.isGlass ? Color(hex: 0xA88A12) : Color(hex: 0xDCC25E) }
    static func sleep(_ l: Look) -> Color { l.isGlass ? Color(hex: 0x6A5CC8) : Color(hex: 0xA59BF2) }
    static func strain(_ l: Look) -> Color { l.isGlass ? Color(hex: 0x2F6FC9) : Color(hex: 0x7FA8F0) }
    static func recovery(_ pct: Double, _ l: Look) -> Color {
        if pct >= 67 { return l.good }
        if pct >= 34 { return l.isGlass ? Color(hex: 0xB08A0E) : Color(hex: 0xE5C452) }
        return l.red
    }
}

// MARK: Environment

private struct LookKey: EnvironmentKey { static let defaultValue = Look(material: .black, accentKind: .green) }
extension EnvironmentValues {
    var look: Look {
        get { self[LookKey.self] }
        set { self[LookKey.self] = newValue }
    }
}

// MARK: Type

struct TypeScale {
    var factor: CGFloat = 1

    func size(_ points: CGFloat) -> CGFloat { points * factor }

    var pageTitle: Font { Font.system(size: size(32), weight: .regular, design: .serif) }
    var sheetTitle: Font { Font.system(size: size(26), weight: .regular, design: .serif) }
    var serifHero: Font { Font.system(size: size(44), weight: .regular, design: .serif) }
    var serifBig: Font { Font.system(size: size(34), weight: .regular, design: .serif) }
    var serifMid: Font { Font.system(size: size(22), weight: .regular, design: .serif) }
    var serifBody: Font { Font.system(size: size(19), weight: .regular, design: .serif) }
    var subtitle: Font { Font.system(size: size(13)) }
    var section: Font { Font.system(size: size(17), weight: .medium) }
    var body: Font { Font.system(size: size(16)) }
    var bodyMedium: Font { Font.system(size: size(16), weight: .medium) }
    var secondary: Font { Font.system(size: size(14)) }
    var label: Font { Font.system(size: size(13)) }
    var caption: Font { Font.system(size: size(12)) }
    var micro: Font { Font.system(size: size(11)) }
    var number: Font { Font.system(size: size(28), weight: .medium).monospacedDigit() }
    var numberSmall: Font { Font.system(size: size(20), weight: .medium).monospacedDigit() }

    // Static tokens remain available to callers outside the Eden screens.
    static let pageTitle = TypeScale().pageTitle
    static let sheetTitle = TypeScale().sheetTitle
    static let serifHero = TypeScale().serifHero
    static let serifBig = TypeScale().serifBig
    static let serifMid = TypeScale().serifMid
    static let serifBody = TypeScale().serifBody
    static let subtitle = TypeScale().subtitle
    static let section = TypeScale().section
    static let body = TypeScale().body
    static let bodyMedium = TypeScale().bodyMedium
    static let secondary = TypeScale().secondary
    static let label = TypeScale().label
    static let caption = TypeScale().caption
    static let micro = TypeScale().micro
    static let number = TypeScale().number
    static let numberSmall = TypeScale().numberSmall
}

// MARK: Surfaces

/// The rounded surface every panel sits on. Black: near-black + 9% hairline. Glass: ultra-thin blur + white 35% + 75% hairline.
struct RelaySurface: ViewModifier {
    @Environment(\.look) var look
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content
            .background {
                if look.isGlass {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(0.35)))
                        .shadow(color: Color(hex: 0x1E1E50, 0.07), radius: 18, y: 8)
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(hex: 0x0E0E10).opacity(0.97))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(look.hairline, lineWidth: look.isGlass ? 1 : 0.75))
    }
}

extension View {
    func relaySurface(radius: CGFloat = 20) -> some View { modifier(RelaySurface(radius: radius)) }
}

/// The page background. Black is flat #090909. White glass needs something to blur, so it gets a quiet wash.
struct PageBackground: View {
    @Environment(\.look) var look
    var body: some View {
        if look.isGlass {
            ZStack {
                LinearGradient(colors: [Color(hex: 0xF3F3F5), Color(hex: 0xE8EAEE)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [look.accent.opacity(0.16), .clear], center: UnitPoint(x: 0.05, y: 0.02), startRadius: 0, endRadius: 420)
                RadialGradient(colors: [Color(hex: 0xF2B48F, 0.22), .clear], center: UnitPoint(x: 1.0, y: 0.75), startRadius: 0, endRadius: 460)
            }
            .ignoresSafeArea()
        } else {
            Color(hex: 0x090909).ignoresSafeArea()
        }
    }
}

// MARK: Motion

/// Relay's "lively" appear: scale from 96%, fade, 6pt drop.
struct Appear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var delay: Double = 0
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.96, anchor: .top)
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : -6)
            .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86).delay(delay)) { shown = true } }
    }
}

extension View {
    func appear(_ delay: Double = 0) -> some View { modifier(Appear(delay: delay)) }
}
