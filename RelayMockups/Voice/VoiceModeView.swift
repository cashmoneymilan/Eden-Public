import SwiftUI
import UIKit

/// Full-screen voice conversation (Life Next): the orb in the middle, what you're saying or Coach's answer under it,
/// pause and end at the bottom. The conversation lands in today's stream like typed messages.
struct VoiceModeView: View {
    var day: DayKey
    var opening: String? = nil
    @State private var confirmDone = false
    @State private var finishError: String?
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var voice: VoiceConversation?
    /// How many messages today's thread had when this voice session opened; only later ones are shown here.
    @State private var baseline: Int?

    var body: some View {
        let v = voice
        let phase = v?.phase ?? .starting
        // What Coach has put on screen in this voice session (charts, goals, tables, approval cards). The stream
        // behind this full-screen cover can't be seen, so the answer's blocks are shown here, under the orb.
        let spoken = Array(store.chat.ltMessages(on: day).dropFirst(baseline ?? .max))
        let blocks = spoken.last(where: { $0.role == .assistant && !$0.blocks.isEmpty })?.blocks ?? []
        let compact = !blocks.isEmpty
        ZStack {
            PageBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("Eden").font(TypeScale.label.weight(.medium)).foregroundStyle(look.mute)
                    Text(store.chat.connection.isConnected ? "· ChatGPT" : "· not connected").font(TypeScale.label).foregroundStyle(look.faint)
                }
                .padding(.top, 14)
                Spacer(minLength: 24)
                Button { v?.tapOrb() } label: {
                    OrbView(state: orbState(phase), size: compact ? 100 : 210)
                        .scaleEffect(phase == .listening ? 1 + min(0.12, (v?.level ?? 0) * 0.18) : 1)
                        .animation(.easeOut(duration: 0.12), value: v?.level ?? 0)
                        .frame(width: compact ? 130 : 260, height: compact ? 130 : 260)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(orbHint(phase))
                Text(status(phase))
                    .font(TypeScale.label).foregroundStyle(statusColor(phase))
                    .padding(.top, 18)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: status(phase))
                words(v, phase)
                    .frame(maxWidth: .infinity, minHeight: compact ? 60 : 150, alignment: .top)
                    .padding(.horizontal, 28).padding(.top, 22)
                if compact {
                    ScrollView {
                        VStack(spacing: 14) {
                            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in BlockView(block: block) }
                        }.padding(.horizontal, 20).padding(.bottom, 8)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: 420)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Spacer(minLength: 12)
                HStack {
                    control(symbol: phase == .paused ? "mic" : "mic.slash", label: phase == .paused ? "Resume" : "Pause") {
                        if phase == .paused { v?.tapOrb() } else { v?.pause() }
                    }
                    Spacer()
                    control(symbol: "xmark", label: "End voice") { close() }
                }
                .padding(.horizontal, 36).padding(.bottom, 18)
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if baseline == nil { baseline = store.chat.ltMessages(on: day).count }
            if voice == nil { let c = VoiceConversation(store: store, day: day, opening: opening); voice = c; c.begin() }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            voice?.end()
            if opening != nil { store.chat.mode = .normal }
        }
        .confirmationDialog("Mark fresh start done?", isPresented: $confirmDone, titleVisibility: .visible) {
            Button("Mark done") {
                do { _ = try store.chat.registry.perform(.freshStartDone(true), source: .you); dismiss() }
                catch { finishError = error.localizedDescription }
            }
            Button("Keep it open") { dismiss() }
            Button("Continue talking", role: .cancel) { voice?.begin() }
        }
        .alert("Couldn't finish", isPresented: Binding(get: { finishError != nil }, set: { if !$0 { finishError = nil } })) {
            Button("OK") { finishError = nil }
        } message: { Text(finishError ?? "") }
        .sensoryFeedback(.impact(weight: .light), trigger: phase == .listening) { _, new in new }
    }

    @ViewBuilder func words(_ v: VoiceConversation?, _ phase: VoiceConversation.Phase) -> some View {
        switch phase {
        case .listening:
            Text(v?.heard.isEmpty == false ? v!.heard : " ")
                .font(.system(size: 24, design: .serif))
                .foregroundStyle(look.ink).multilineTextAlignment(.center).lineLimit(5)
        case .thinking, .speaking:
            VStack(spacing: 12) {
                if let h = v?.heard, !h.isEmpty {
                    Text(h).font(TypeScale.secondary).foregroundStyle(look.faint).multilineTextAlignment(.center).lineLimit(2)
                }
                if let r = v?.reply, !r.isEmpty {
                    // Newest words at the bottom; long answers keep only their end in view.
                    Text(r).font(.system(size: 20, design: .serif)).foregroundStyle(look.ink)
                        .multilineTextAlignment(.center).lineLimit(6).truncationMode(.head)
                }
            }
        case .failed(let why):
            Text(why).font(TypeScale.secondary).foregroundStyle(look.mute).multilineTextAlignment(.center)
        case .paused, .starting:
            EmptyView()
        }
    }

    func control(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(look.ink)
                .frame(width: 64, height: 64).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    func close() {
        voice?.end()
        if opening != nil { confirmDone = true } else { dismiss() }
    }

    func orbState(_ p: VoiceConversation.Phase) -> OrbState {
        switch p {
        case .listening: return .listening
        case .thinking, .starting: return .working
        case .speaking: return .speaking
        case .paused: return .idle
        case .failed: return .needs
        }
    }

    func status(_ p: VoiceConversation.Phase) -> String {
        switch p {
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .thinking: return "Thinking · tap to stop"
        case .speaking: return "Tap to interrupt"
        case .paused: return "Paused · tap the orb to talk"
        case .failed: return "Can't listen"
        }
    }

    func statusColor(_ p: VoiceConversation.Phase) -> Color {
        if case .failed = p { return look.amber }
        return look.mute
    }

    func orbHint(_ p: VoiceConversation.Phase) -> String {
        switch p {
        case .speaking, .thinking: return "Interrupt Eden"
        case .paused, .failed: return "Talk to Eden"
        case .listening: return "Done talking"
        case .starting: return "Eden"
        }
    }
}
