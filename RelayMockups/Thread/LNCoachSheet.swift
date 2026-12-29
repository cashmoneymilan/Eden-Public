import SwiftUI

/// Coach as a sheet over Today (today-coach-split.html 2): today's conversation only (the brief, your messages,
/// Coach's replies with their cards), earlier days and search behind the magnifier, and its own composer. Logs and
/// changes still approve and undo here; what they change shows on Today.
struct LNCoachSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var day: DayKey
    let draft: LTDraft
    var send: () -> Void
    var say: (String) -> Void
    var voice: () -> Void
    /// A message to scroll to when the sheet opens ("m-<id>").
    var initialJump: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var showHistory = false
    @State private var atBottom = true
    @State private var lastFollow: ContinuousClock.Instant?
    @State private var jump: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            stream
            LTComposerField(draft: draft, focused: $focused, placeholder: "Message Eden", send: send, say: say, voice: voice)
                .padding(.leading, 20).padding(.trailing, 6)
                .frame(minHeight: 52)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
                .padding(.horizontal, 14).padding(.bottom, 8).padding(.top, 6)
        }
        .background(PageBackground())
        .fullScreenCover(isPresented: $showHistory) {
            LTHistory(onAsked: { id in
                showHistory = false
                Task { try? await Task.sleep(for: .milliseconds(450)); jump = "m-\(id)" }
            })
            .environment(store).environment(\.look, look).tint(look.accentInk)
            .preferredColorScheme(store.settings.preferredScheme)
        }
        .environment(\.ltKeepInView, { id in Task { try? await Task.sleep(for: .milliseconds(250)); jump = "m-\(id)" } })
        .onDisappear { store.chat.endTemporary() }
        .onAppear { if let initialJump { Task { try? await Task.sleep(for: .milliseconds(350)); jump = initialJump } } }
    }

    var subtitle: String {
        if store.chat.busy { return "Thinking" }
        if store.chat.temporarySince != nil { return "Temporary chat · not saved, memory off" }
        if store.chat.demoTransport != nil { return "Demo replies · canned, not ChatGPT" }
        if let transport = store.chat.transport { return transport.label }
        return store.hasRealRecords ? "Connect ChatGPT in Settings" : "Scripted · sample data"
    }

    var header: some View {
        HStack(spacing: 12) {
            OrbView(state: store.chat.busy ? .working : .idle, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Eden").font(.system(size: 26 * fontScale, design: .serif)).foregroundStyle(look.ink)
                Text(subtitle).font(typeScale.subtitle).foregroundStyle(look.mute).lineLimit(1)
            }
            Spacer()
            circle(store.chat.temporarySince == nil ? "eye.slash" : "eye.slash.fill",
                   store.chat.temporarySince == nil ? "Start a temporary chat" : "End the temporary chat") {
                if store.chat.temporarySince == nil { store.chat.startTemporary() } else { store.chat.endTemporary() }
            }
            circle("magnifyingglass", "Earlier days and search") { showHistory = true }
            circle("chevron.down", "Back to Today") { dismiss() }
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 6)
    }

    func circle(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(look.mute)
                .frame(width: 40, height: 40).edenTapTarget(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    var signature: String {
        let m = store.chat.ltMessages(on: day)
        return "\(m.count)|\(m.last?.text.count ?? 0)|\(m.last?.blocks.count ?? 0)"
    }

    var stream: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !LTDay.past(store, limit: 1).isEmpty {
                        Button { showHistory = true } label: { R2EarlierRule(text: "Earlier days") }.buttonStyle(.plain)
                    }
                    LTDayStream(day: day, live: true, conversationOnly: true)
                    Color.clear.frame(height: 1).id("coach-bottom")
                }
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 14)
            }
            .defaultScrollAnchor(.bottom)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: jump) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.1)) }
                jump = nil
            }
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 120
            } action: { _, near in atBottom = near }
            .onChange(of: signature) { _, _ in
                // Follow the reply while you're at the latest; if you scrolled up, nothing moves.
                let following = lastFollow.map { ContinuousClock.now - $0 < .seconds(6) } ?? false
                guard atBottom || following else { return }
                lastFollow = ContinuousClock.now
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo("coach-bottom", anchor: .bottom) }
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting { lastFollow = nil } }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
    }
}

/// "Eden · Ticked B12 and D3 at 4:41 PM" above Today's composer; opens the Coach sheet.
struct LNCoachPeek: View {
    @EdenTypography private var fontScale
    var open: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    static func line(_ store: AppStore) -> String? {
        let messages = store.chat.ltMessages(on: store.todayKey).filter { !$0.hidden }
        guard let last = messages.last else { return nil }
        if last.role == .user { return store.chat.busy ? "Working on “\(last.text)”" : "You: \(last.text)" }
        for b in last.blocks.reversed() {
            if let p = b.proposal {
                switch p.status {
                case .applied: return p.result ?? p.title
                case .pending: return "\(p.title) · needs your OK"
                default: break
                }
            }
        }
        let text = ChatAnswerView.rendered(last).plain.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return first.isEmpty ? nil : first
    }

    var body: some View {
        if let line = Self.line(store) {
            Button(action: open) {
                HStack(spacing: 9) {
                    OrbView(state: store.chat.busy ? .working : .idle, size: 18)
                    (Text("Eden").foregroundStyle(look.ink).fontWeight(.medium) + Text(" · " + line).foregroundStyle(look.mute))
                        .font(.system(size: 13 * fontScale)).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .relaySurface(radius: 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Eden. Last: \(line)")
        }
    }
}
