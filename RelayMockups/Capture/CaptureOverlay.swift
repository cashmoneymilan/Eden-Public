import SwiftUI

extension View {
    /// Lets this view draw the capture overlay (listening, type, result card) and the toast.
    /// Apply once at the app root and once inside any full-screen cover; only the newest host draws.
    func captureHost(toastInset: CGFloat = 70) -> some View { modifier(CaptureHost(toastInset: toastInset)) }
}

struct CaptureHost: ViewModifier {
    var toastInset: CGFloat
    @Environment(AppStore.self) private var store
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let top = store.capture.isTopHost(id)
        content
            .overlay {
                if top && store.capture.isActive { CaptureOverlay().transition(.opacity) }
            }
            .overlay(alignment: .bottom) {
                if top, !store.capture.isActive, let t = store.capture.toast {
                    ToastView(toast: t)
                        .padding(.horizontal, 22).padding(.bottom, toastInset)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(t.id)
                }
            }
            .onAppear { store.capture.register(id) }
            .onDisappear { store.capture.unregister(id) }
    }
}

// MARK: Overlay

struct CaptureOverlay: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var capture: CaptureController { store.capture }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(0.9).ignoresSafeArea()
            look.bg.opacity(0.78).ignoresSafeArea()
                .onTapGesture { if capture.phase == .typing { hideKeyboard() } }
            switch capture.phase {
            case .listening: ListeningOverlay()
            case .typing: bottom(scrolls: false) { TypePanel() }
            case .result: bottom { ResultArea() }
            case .idle: EmptyView()
            }
        }
        // While a finger holds the orb, the overlay must not steal the touch.
        .allowsHitTesting(!(capture.phase == .listening && capture.holdMode))
    }

    func bottom<C: View>(scrolls: Bool = true, @ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if scrolls {
                ViewThatFits(in: .vertical) {
                    c()
                    ScrollView { c().padding(.top, 8) }
                        .scrollIndicators(.hidden)
                        .protoQAScroll()
                        .defaultScrollAnchor(.bottom)
                }
            } else {
                c()
            }
        }
        .padding(.top, 60)
        .padding(.horizontal, 14).padding(.bottom, 14)
        .appear()
    }
}

/// Listening: the orb top-right with rings, live words, waveform. Hold mode: release sends. Tap mode: Done.
struct ListeningOverlay: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var capture: CaptureController { store.capture }

    var words: (String, String) {
        let t = capture.speech.transcript
        guard let r = t.range(of: " ", options: .backwards) else { return ("", t) }
        return (String(t[..<r.lowerBound]), String(t[r.upperBound...]))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(capture.holdMode ? "Holding the orb" : "Eden is listening")
                    .font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                ZStack {
                    HoldRings(size: 56)
                    OrbView(state: .listening, size: 50)
                        .frame(width: 60, height: 60)
                        .glassEffect(.regular, in: .circle)
                }
                .frame(width: 60, height: 60)
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Circle().fill(Look.listeningInk).frame(width: 7, height: 7)
                    Text(capture.source.prompt).font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let s = max(0, Int(ctx.date.timeIntervalSince(capture.listeningStarted)))
                        Text(String(format: "%d:%02d", s / 60, s % 60)).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                    }
                }
                if capture.speech.transcript.isEmpty {
                    Text(capture.toConversation ? "Ask or tell Eden anything" : "Say what you ate, a set, a supplement or how you feel")
                        .font(.system(size: 24, design: .serif)).foregroundStyle(look.faint)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    LiveWords(settled: words.0, live: words.1, size: 26)
                }
                VoiceWave(color: Look.listeningInk, bars: 44, height: 46, barWidth: 3)
                    .frame(maxWidth: .infinity)
                    .opacity(0.55 + 0.45 * min(1, capture.speech.level * 3 + 0.3))
                if capture.holdMode {
                    Text(capture.cancelArmed ? "Release to cancel" : "Release to send · slide away to cancel")
                        .font(TypeScale.caption).foregroundStyle(capture.cancelArmed ? look.amber : look.faint)
                        .frame(maxWidth: .infinity)
                } else {
                    HStack(spacing: 10) {
                        Button("Type instead") { capture.typeInstead() }.buttonStyle(RelayButton(kind: .ghost))
                        Spacer()
                        Button("Cancel") { capture.cancel() }.buttonStyle(RelayButton(kind: .secondary))
                        Button("Done") { capture.holdEnded(cancelled: false) }.buttonStyle(RelayButton(kind: .primary))
                    }
                }
            }
            .padding(20)
            .relaySurface(radius: 24)
            if capture.holdMode, capture.speech.onDevice {
                Text("On-device speech").font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 6)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .appear()
    }
}

/// "Type instead": the same pipeline with a text field and a few examples.
struct TypePanel: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @FocusState private var focused: Bool
    var capture: CaptureController { store.capture }

    var body: some View {
        @Bindable var capture = store.capture
        VStack(alignment: .leading, spacing: 14) {
            if let n = capture.notice {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "mic.slash").font(.system(size: 12, weight: .medium)).foregroundStyle(look.amber).padding(.top, 2)
                    Text(n).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Text("Type it").font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                Text(capture.source.prompt.replacingOccurrences(of: "Listening", with: "Log"))
                    .font(TypeScale.caption).foregroundStyle(look.faint)
            }
            TextField("", text: $capture.typed, prompt: Text("2 eggs and toast").foregroundStyle(look.faint), axis: .vertical)
                .font(.system(size: 22, design: .serif))
                .foregroundStyle(look.ink)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(send)
                .onChange(of: capture.typed) { _, new in
                    // Multi-line field: Return submits.
                    if new.contains("\n") { capture.typed = new.replacingOccurrences(of: "\n", with: ""); send() }
                }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(CaptureController.examples, id: \.self) { ex in
                        Button { capture.typed = ex; send() } label: { Chip(text: ex) }.buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .protoQAScroll()
            Rule()
            HStack(spacing: 10) {
                Button("Cancel") { capture.cancel() }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Log it", action: send).buttonStyle(RelayButton(kind: .primary, full: true))
                    .disabled(capture.typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .relaySurface(radius: 22)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true } }
    }

    func send() {
        let t = capture.typed
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        focused = false
        capture.submit(t)
    }
}

// MARK: Toast

struct ToastView: View {
    var toast: Toast
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.title == "Undone" ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.title == "Undone" ? look.mute : look.good)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title).font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                if let d = toast.detail {
                    Text(d).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if let title = toast.actionTitle, let action = toast.action {
                Button(title, action: action).font(TypeScale.label).foregroundStyle(look.accentInk)
            }
            if toast.undo != nil {
                Button("Undo") { store.capture.undoToast() }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(look.accentInk)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 50)
        .glassEffect(.regular, in: .capsule)
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
