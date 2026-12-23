import SwiftUI

// Concept G · "Living canvas". No transcript: Today is a canvas of blocks the Coach arranges for the moment.
// A command bar at the bottom; asking adds or replaces blocks on the canvas instead of writing a conversation.

struct L3ConceptG: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.l3Scene) var scene

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                switch step {
                case 1: morning
                case 2: asked
                case 3: gym
                default: evening
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .overlay(alignment: .top) { TopFade() }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if step == 2 {
                    R2AppliedLine(text: "Added a strain chart to Today").padding(.horizontal, 18).frame(height: 48)
                        .glassEffect(.regular, in: .capsule)
                }
                L3Composer(placeholder: step == 3 ? "Say a set, like “155 for 8”" : "Ask or tell Life…", pages: false)
            }
            .padding(.horizontal, 14).padding(.bottom, 6)
            .background(alignment: .bottom) {
                LinearGradient(stops: [.init(color: look.bg.opacity(0), location: 0), .init(color: look.bg.opacity(0.92), location: 0.45),
                                       .init(color: look.bg, location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: step == 2 ? 190 : 130).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
            }
        }
    }

    var header: some View {
        let moment = switch step { case 1, 2: "arranged for the morning"; case 3: "arranged for the gym"; default: "arranged for the evening" }
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Today").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                Text("\(store.clock.dayTitle) · \(moment)").font(TypeScale.subtitle).foregroundStyle(look.mute)
            }
            Spacer()
            L3Circle(symbol: "gearshape", label: "Settings", size: 44)
        }
        .padding(.top, 6)
    }

    // MARK: G-1 · morning: brief + plan

    @ViewBuilder var morning: some View {
        let b = L3BriefWords(store)
        L3BriefBlock(words: b, adjustment: true)
        R2PlanChecklist()
        if let d = store.body.today {
            HStack(spacing: 12) { LiveRecoveryCard(day: d); LiveStrainCard(day: d) }
        }
    }

    // MARK: G-2 · asked "show my strain this month": a block is inserted

    @ViewBuilder var asked: some View {
        let b = L3BriefWords(store)
        L3BriefBlock(words: b, adjustment: false)
        L3InsertedBlock(origin: "From your question", quote: "show my strain this month") {
            ChartBlock(spec: ChartSpec(metric: .strain, days: 30, compare: .normal))
        }
        R2PlanChecklist()
    }

    // MARK: G-3 · gym time: the workout goes on top

    @ViewBuilder var gym: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Now", detail: "moved up when you started")
            WorkoutCardBlock(spec: WorkoutCardSpec(routine: "Upper B"))
        }
        NutritionPanel()
        R2PlanChecklist()
    }

    // MARK: G-4 · evening: check-in, and "I'm adding magnesium" replaces the supplements block

    @ViewBuilder var evening: some View {
        EveningCheckInCard()
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Before bed")
            L3InsertedBlock(origin: "From what you said", quote: "I'm adding magnesium, 400 mg before bed", edge: false) {
                ProposalCardView(proposal: L3Proposals.magnesium)
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Today in numbers")
            MetricRowBlock(spec: MetricRowSpec(metrics: [.calories, .protein, .steps, .strain]))
        }
        TonightPanel()
    }
}

/// The brief as a canvas block: orb, one serif line, today's two things, and the adjustment when there is one.
struct L3BriefBlock: View {
    var words: L3BriefWords
    var adjustment: Bool
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                OrbView(state: .idle, size: 22).padding(.top, 3)
                VStack(alignment: .leading, spacing: 6) {
                    Text(words.line).font(.system(size: 21, design: .serif)).foregroundStyle(look.ink).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(words.today).font(.system(size: 15)).foregroundStyle(look.ink.opacity(0.78)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if adjustment { L3BriefAdjustment() }
        }
        .padding(.horizontal, 2)
    }
}

/// A block the question put on the canvas: where it came from, Pin and remove, a soft accent edge for a moment.
struct L3InsertedBlock<Content: View>: View {
    var origin: String
    var quote: String
    var edge = true
    @ViewBuilder var content: Content
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "sparkle").font(.system(size: 11, weight: .medium)).foregroundStyle(look.accentInk)
                VStack(alignment: .leading, spacing: 1) {
                    Text(origin).font(TypeScale.caption).foregroundStyle(look.mute)
                    Text("“\(quote)”").font(.system(size: 14)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 6)
                Image(systemName: "pin").font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                    .frame(width: 30, height: 30).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Keep on Today")
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.mute)
                    .frame(width: 30, height: 30).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Remove")
            }
            content
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.accent.opacity(edge ? 0.45 : 0), lineWidth: 1))
        }
    }
}

enum L3Proposals {
    /// What `propose_supplement_change` builds for "I'm adding magnesium, 400 mg before bed" (EngineTools' rows and note).
    static let magnesium: Proposal = {
        let change = SupplementChange(action: .add, supplementID: nil, name: "Magnesium glycinate", dose: "400 mg", timing: "Before bed")
        return Proposal(kind: .supplement, title: "Add Magnesium glycinate",
                        rows: [.init(label: "Supplement", old: "–", new: "Magnesium glycinate"),
                               .init(label: "Dose", old: "–", new: "400 mg"),
                               .init(label: "When", old: "–", new: "Before bed")],
                        note: "Updates Care's supplement list and the checklist.",
                        payload: .supplement(change))
    }()
}
