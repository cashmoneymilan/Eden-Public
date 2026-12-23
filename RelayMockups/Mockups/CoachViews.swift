import SwiftUI

struct CoachSheet: View {
    var showMemory: Bool
    @Environment(\.look) var look
    var state: String { Mock.current.state ?? "countdown" }

    var orbState: OrbState {
        switch state {
        case "listening": return .listening
        case "approve": return .needs
        case "thinking": return .working
        default: return .speaking
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if showMemory { CoachMemoryList() } else { conversation }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) {}.tint(look.ink) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New conversation", systemImage: "square.and.pencil") {}
                        Button("History", systemImage: "clock") {}
                        Button("Memory", systemImage: "brain") {}
                    } label: { if showMemory { Text("Edit") } else { Image(systemName: "ellipsis") } }.tint(look.ink)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
    }

    var header: some View {
        VStack(spacing: 10) {
            OrbView(state: orbState, size: state == "listening" ? 120 : 76)
            VStack(spacing: 3) {
                Text("Eden").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                Text(state == "listening" ? "Listening" : (state == "thinking" ? "Thinking" : "ChatGPT · Personal"))
                    .font(TypeScale.subtitle).foregroundStyle(look.mute)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header.appear()
                if state != "listening" {
                    HStack {
                        Rectangle().fill(look.rule).frame(height: 0.5)
                        Text("Earlier today · 2 messages").font(TypeScale.caption).foregroundStyle(look.faint).fixedSize()
                        Rectangle().fill(look.rule).frame(height: 0.5)
                    }
                }
                switch state {
                case "listening": listening
                case "approve": approveTurn
                case "thinking": thinkingTurn
                default: countdownTurn
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) { if state != "listening" { Composer().padding(.horizontal, 14).padding(.bottom, 6) } }
    }

    // Latest turn: a log with countdown approval (low risk)
    var countdownTurn: some View {
        VStack(alignment: .leading, spacing: 18) {
            UserBubble(text: "Chipotle for lunch. Chicken bowl, double chicken, no rice, fajita veg, black beans, salsa, cheese.")
            CoachAnswer(text: "That's about 650 kcal and 72 g protein. You'd be at 1,640 kcal with 52 g protein still to go, so a protein-forward dinner gets you to your floor.",
                        sources: [("fork.knife", "Today's diary"), ("globe", "Chipotle nutrition"), ("target", "Your targets")])
            ProposalCard(kind: .countdown)
        }
    }

    var approveTurn: some View {
        VStack(alignment: .leading, spacing: 18) {
            UserBubble(text: "Should my protein target go up now that I'm lifting four days a week?")
            CoachAnswer(text: "A small bump makes sense. You're 178 lb and training four days; 190 g is about 1.07 g per lb. You've met 180 g on 22 of 26 complete days, so 190 is reachable.",
                        sources: [("chart.xyaxis.line", "Protein · 30 days"), ("scalemass", "Weight · RENPHO"), ("dumbbell", "Training · 4 weeks")])
            ProposalCard(kind: .approve)
        }
    }

    var thinkingTurn: some View {
        VStack(alignment: .leading, spacing: 18) {
            UserBubble(text: "Why was my recovery low on Sunday?")
            HStack(spacing: 10) {
                BrailleSpinner(size: 15)
                Text("Reading sleep, strain and Saturday's food").font(TypeScale.body).foregroundStyle(look.mute)
            }
            .padding(.leading, 2)
        }
    }

    var listening: some View {
        VStack(spacing: 26) {
            (Text("Log ").foregroundStyle(look.mute)
             + Text("two eggs and toast ").foregroundStyle(look.mute)
             + Text("for breakfast").foregroundStyle(look.ink)
             + Text(" and").foregroundStyle(look.faint))
                .font(.system(size: 30, weight: .regular, design: .serif))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        }
    }
}

struct UserBubble: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack {
            Spacer(minLength: 54)
            Text(text).font(TypeScale.body).foregroundStyle(look.ink)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(look.isGlass ? Color.white.opacity(0.7) : Color(hex: 0x1A1A1D)))
        }
    }
}

struct CoachAnswer: View {
    var text: String
    var sources: [(String, String)]
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text).font(.system(size: 17)).foregroundStyle(look.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            FlowChips(items: sources)
        }
    }
}

struct FlowChips: View {
    var items: [(String, String)]
    var body: some View {
        // Three short chips fit on one line at this width; wrap to a second row if needed.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(items.indices, id: \.self) { Chip(text: items[$0].1, symbol: items[$0].0) } }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { ForEach(0..<min(2, items.count), id: \.self) { Chip(text: items[$0].1, symbol: items[$0].0) } }
                HStack(spacing: 6) { ForEach(min(2, items.count)..<items.count, id: \.self) { Chip(text: items[$0].1, symbol: items[$0].0) } }
            }
        }
    }
}

struct ProposalCard: View {
    enum Kind { case countdown, approve }
    var kind: Kind
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if kind == .countdown {
                    Image(systemName: "fork.knife").font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                    Text("Log to Lunch").font(TypeScale.label).foregroundStyle(look.mute)
                } else {
                    Circle().fill(look.amber).frame(width: 7, height: 7)
                    Text("Needs your OK · changes a target").font(TypeScale.label).foregroundStyle(look.amber)
                }
                Spacer()
                if kind == .countdown { Badge(kind: .estimate, text: "Estimate") }
            }
            if kind == .countdown {
                Text("Chicken burrito bowl").font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
                Text("1 bowl · double chicken, no rice").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 2)
                NutrientGrid(kcal: "650", p: "72", c: "34", f: "24").padding(.top, 16)
                Rule().padding(.vertical, 16)
                HStack(spacing: 12) {
                    CountdownRing(remaining: 0.8, label: "4", size: 34)
                    Text("Saving in 4…").font(.system(size: 15)).foregroundStyle(look.ink)
                    Spacer()
                    Text("Stop").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)))
                    Text("Save now").font(.system(size: 15, weight: .medium)).foregroundStyle(look.onPrimary)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Capsule().fill(look.primaryFill))
                }
            } else {
                Text("Protein target").font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("180 g").font(.system(size: 20).monospacedDigit()).foregroundStyle(look.mute).strikethrough(color: look.faint)
                    Image(systemName: "arrow.right").font(.system(size: 13, weight: .medium)).foregroundStyle(look.faint)
                    Text("190 g").font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(Domain.protein(look))
                    Text("a day, from tomorrow").font(TypeScale.label).foregroundStyle(look.mute)
                }
                .padding(.top, 6)
                Text("Your plan, Today and Trends will use the new target. Past days keep 180 g.")
                    .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 12).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Not now") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button("Approve") {}.buttonStyle(RelayButton(kind: .primary, full: true))
                }
                .padding(.top, 18)
            }
        }
        .padding(18)
        .relaySurface(radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(kind == .approve ? look.amber.opacity(0.55) : look.accent.opacity(0.45), lineWidth: 1))
    }
}

struct Composer: View {
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Text("Message Eden").font(TypeScale.body).foregroundStyle(look.faint)
            Spacer()
            Image(systemName: "mic").font(.system(size: 17)).foregroundStyle(look.mute).frame(width: 34, height: 34)
            Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.isGlass ? Color.white : Color.black)
                .frame(width: 34, height: 34).background(Circle().fill(look.ink.opacity(0.35)))
        }
        .padding(.leading, 18).padding(.trailing, 7).frame(height: 50)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: Memory

struct CoachMemoryList: View {
    @Environment(\.look) var look
    let groups: [(String, [(String, String)])] = [
        ("Training", [("Trains at Northside, weekday mornings around 9", "Learned Sept 28"),
                      ("Left shoulder: no behind-the-neck pressing", "You told Eden Sept 14"),
                      ("Runs Upper/Lower, four days a week", "From your routines")]),
        ("Food", [("Prefers Oikos Pro and Core Power for quick protein", "Learned from your log"),
                  ("Doesn't eat pork", "You told Eden Sept 9"),
                  ("Cooks a batch on Sundays", "Learned Oct 4")]),
        ("Sleep", [("Aims for lights out by 10:45 PM", "From your plan"),
                   ("Coffee after 2 PM hurts sleep", "From your journal, Oct 5")]),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) {
                        OrbView(state: .idle, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Memory").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                            Text("What Eden remembers between conversations").font(TypeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                }
                .appear()
                ForEach(groups.indices, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: groups[g].0, detail: "\(groups[g].1.count)")
                        VStack(spacing: 0) {
                            ForEach(groups[g].1.indices, id: \.self) { i in
                                let f = groups[g].1[i]
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(f.0).font(TypeScale.body).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                                        Text(f.1).font(TypeScale.caption).foregroundStyle(look.faint)
                                    }
                                    Spacer(minLength: 12)
                                }
                                .padding(.vertical, 11)
                                if i < groups[g].1.count - 1 { Rule() }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .appear(0.03 * Double(g + 1))
                }
                Text("Edit or delete anything. Deleted facts are never used again.")
                    .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
            }
            .padding(.horizontal, 20).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }
}
