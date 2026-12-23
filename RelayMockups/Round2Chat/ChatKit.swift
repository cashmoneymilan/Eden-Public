import SwiftUI

// The Ask surface: Chat / Voice switch, conversation, composer. Coach answers are plain text (no bubble): a provenance
// line with the orb, a short serif verdict, a sans body, then generative blocks rendered from the store.

enum R2AskMode { case chat, voice }

/// Full-height Ask page: switch at the top, conversation anchored to the bottom, composer.
struct R2AskScaffold<Content: View>: View {
    var mode: R2AskMode = .chat
    var context: String? = nil
    var composer = true
    var draft: String? = nil
    @ViewBuilder var content: Content
    @Environment(\.look) var look

    var body: some View {
        VStack(spacing: 0) {
            R2AskTopBar(mode: mode)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) { content }
                    .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 16)
            }
            .defaultScrollAnchor(.bottom)
            .scrollIndicators(.hidden)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.025),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            if composer {
                R2Composer(context: context, draft: draft).padding(.horizontal, 14).padding(.bottom, 6)
            }
        }
        .background(PageBackground())
    }
}

/// History · [Chat | Voice] · New chat.
struct R2AskTopBar: View {
    var mode: R2AskMode
    @Environment(\.look) var look
    var body: some View {
        HStack {
            circle("clock.arrow.circlepath", "History")
            Spacer()
            R2ModeSwitch(mode: mode)
            Spacer()
            circle("square.and.pencil", "New chat")
        }
    }
    func circle(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(look.mute)
            .frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(label)
    }
}

struct R2ModeSwitch: View {
    var mode: R2AskMode
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 2) {
            seg("Chat", "text.bubble", mode == .chat)
            seg("Voice", "waveform", mode == .voice)
        }
        .padding(4)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
    func seg(_ t: String, _ s: String, _ on: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: s).font(.system(size: 12, weight: .medium))
            Text(t).font(.system(size: 14, weight: .medium))
        }
        .foregroundStyle(on ? look.ink : look.mute)
        .padding(.horizontal, 16).frame(height: 36)
        .background { if on { Capsule().fill(look.isGlass ? Color.white.opacity(0.9) : Color.white.opacity(0.13)) } }
    }
}

/// Glass capsule: optional context chip, "Message Eden", mic.
struct R2Composer: View {
    var context: String? = nil
    var draft: String? = nil
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let context { R2ContextChip(text: context) }
            HStack(spacing: 10) {
                if let draft {
                    Text(draft).font(TypeScale.body).foregroundStyle(look.ink).lineLimit(1)
                } else {
                    Text("Message Eden").font(TypeScale.body).foregroundStyle(look.faint)
                }
                Spacer()
                if draft != nil {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.onAccent)
                        .frame(width: 34, height: 34).background(Circle().fill(look.accent))
                } else {
                    Image(systemName: "mic").font(.system(size: 17)).foregroundStyle(look.mute).frame(width: 34, height: 34)
                }
            }
            .padding(.leading, 18).padding(.trailing, 8).frame(height: 50)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }
}

/// Removable "About …" chip (Delphi): the page you asked from.
struct R2ContextChip: View {
    var text: String
    var symbol = "fork.knife"
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(look.accentInk)
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(look.ink)
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(look.faint).padding(.leading, 2)
        }
        .padding(.horizontal, 11).frame(height: 30)
        .background(Capsule().fill(look.accentSoft))
        .overlay(Capsule().strokeBorder(look.accent.opacity(0.35), lineWidth: 0.75))
    }
}

// MARK: Turns

struct R2UserBubble: View {
    var text: String
    var voice = false
    @Environment(\.look) var look
    var body: some View {
        HStack {
            Spacer(minLength: 64)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if voice { Image(systemName: "waveform").font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute) }
                Text(text).font(TypeScale.body).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 15).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(look.isGlass ? Color.white.opacity(0.7) : Color(hex: 0x1A1A1D)))
        }
    }
}

/// "Worked for 4s · looked at sleep, lifts", beside the orb.
struct R2Provenance: View {
    var text: String
    var state: OrbState = .idle
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 8) {
            OrbView(state: state, size: 20)
            Text(text).font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(1)
        }
    }
}

/// Coach while it works: orb, braille spinner and what it's reading. No answer text yet.
struct R2CoachWorking: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            OrbView(state: .working, size: 26)
            BrailleSpinner(size: 12)
            Text(text).font(TypeScale.secondary).foregroundStyle(look.mute)
        }
    }
}

struct R2CoachTurn<Blocks: View>: View {
    var provenance: String
    var verdict: String?
    var bodyText: String? = nil
    var followUps: [String] = []
    var state: OrbState = .idle
    @ViewBuilder var blocks: Blocks
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            R2Provenance(text: provenance, state: state)
            if let verdict {
                Text(verdict).font(.system(size: 23, weight: .regular, design: .serif)).foregroundStyle(look.ink)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            if let bodyText {
                Text(bodyText).font(.system(size: 15)).foregroundStyle(look.ink.opacity(0.78)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            blocks
            if !followUps.isEmpty { R2FollowUps(items: followUps).padding(.top, 2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension R2CoachTurn where Blocks == EmptyView {
    init(provenance: String, verdict: String?, bodyText: String? = nil, followUps: [String] = [], state: OrbState = .idle) {
        self.init(provenance: provenance, verdict: verdict, bodyText: bodyText, followUps: followUps, state: state) { EmptyView() }
    }
}

struct R2FollowUps: View {
    var items: [String]
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.self) { t in
                Text(t).font(.system(size: 14)).foregroundStyle(look.ink).lineLimit(1)
                    .padding(.horizontal, 13).frame(height: 34)
                    .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.13) : Color.white.opacity(0.16)))
            }
        }
    }
}

/// Earlier turns fold behind a rule.
struct R2EarlierRule: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(look.rule).frame(height: 0.5)
            Text(text).font(TypeScale.caption).foregroundStyle(look.faint).fixedSize()
            Rectangle().fill(look.rule).frame(height: 0.5)
        }
    }
}

// MARK: Block chrome

/// A generative block: title, content from the store, what it's based on, and its actions.
struct R2ChatBlock<Content: View>: View {
    var title: String
    var basedOn: String? = nil
    var actions: [(String, String)] = []     // (symbol, label)
    var drill = false
    @ViewBuilder var content: Content
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if drill { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .medium)).foregroundStyle(look.faint) }
            }
            content.padding(.top, 10)
            if let basedOn {
                Text(basedOn).font(TypeScale.caption).foregroundStyle(look.faint).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }
            if !actions.isEmpty {
                Rule().padding(.top, 12)
                HStack(spacing: 18) {
                    ForEach(actions.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            Image(systemName: actions[i].0).font(.system(size: 12, weight: .medium))
                            Text(actions[i].1).font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(i == 0 ? look.accentInk : look.mute)
                    }
                    Spacer()
                }
                .padding(.top, 11)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .relaySurface(radius: 18)
    }
}

/// Small toast that confirms an applied change, with Undo.
struct R2AppliedLine: View {
    var text: String
    var undo = true
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
            Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if undo { Text("Undo").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk) }
        }
    }
}
