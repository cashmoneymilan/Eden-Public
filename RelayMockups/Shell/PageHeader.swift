import SwiftUI

/// Serif page title + grey subtitle, with Settings and the Coach orb top-right. Use on every root page.
/// Tap the orb for Coach; hold it to talk (release sends, drag away cancels).
struct PageHeader: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var title: String
    var subtitle: String
    var orb: OrbState? = .idle
    var showOrb = true
    /// Where a hold on this page's orb is attributed (changes the listening prompt and meal default).
    var source: CaptureSource = .orb
    @Environment(\.look) var look
    @Environment(\.openCoach) var openCoach
    @Environment(AppStore.self) private var store: AppStore?

    var body: some View {
        EdenAdaptiveRow(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).accessibilityAddTraits(.isHeader).font(typeScale.pageTitle).foregroundStyle(look.ink)
                Text(subtitle).font(typeScale.subtitle).foregroundStyle(look.mute)
            }
            Spacer()
            if let store {
                HStack(spacing: 10) {
                    SettingsButton { store.ui.showSettings = true }
                    if showOrb { OrbHoldButton(source: source) }
                }
            } else if showOrb, let orb {
                Button { openCoach() } label: { OrbButton(state: orb) }.buttonStyle(.plain)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 6)
    }
}

struct SettingsButton: View {
    @EdenTypography private var fontScale
    var action: () -> Void
    @Environment(\.look) var look
    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 17 * fontScale, weight: .regular))
                .foregroundStyle(look.mute)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Settings")
    }
}

/// The orb as Coach's button: tap opens Coach, hold talks.
struct OrbHoldButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var source: CaptureSource = .orb
    var size: CGFloat = 44
    @Environment(AppStore.self) private var store
    /// The page's context for Coach (set with `.askContext(...)` on the page).
    @Environment(\.askContext) private var askContext
    @State private var pressed = false
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var cancelArmed = false

    private var state: OrbState {
        if holding || (store.capture.phase == .listening && store.capture.holdMode) { return .listening }
        return .idle
    }

    var body: some View {
        OrbView(state: state, size: size * 0.68)
            .frame(width: size, height: size)
            .glassEffect(.regular.interactive(), in: .circle)
            .scaleEffect(pressed ? 0.94 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: pressed)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { v in
                        if !pressed {
                            pressed = true
                            holdTask = Task {
                                try? await Task.sleep(for: .milliseconds(260))
                                guard !Task.isCancelled else { return }
                                holding = true
                                store.capture.holdBegan(source: source)
                            }
                        }
                        if holding {
                            cancelArmed = hypot(v.translation.width, v.translation.height) > 110
                            if store.capture.cancelArmed != cancelArmed { store.capture.cancelArmed = cancelArmed }
                        }
                    }
                    .onEnded { _ in
                        holdTask?.cancel()
                        if holding {
                            store.capture.holdEnded(cancelled: cancelArmed)
                        } else {
                            openCoach()
                        }
                        pressed = false
                        holding = false
                        cancelArmed = false
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: holding) { _, new in new }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Open Eden")
            .accessibilityHint("Dictation is available in Actions.")
            .accessibilityAction(named: "Start dictation") { store.capture.beginListening(source: source) }
            .accessibilityAction { openCoach() }
    }

    private func openCoach() {
        store.chat.prepare(context: askContext)
        store.ui.showCoach = true
    }
}
