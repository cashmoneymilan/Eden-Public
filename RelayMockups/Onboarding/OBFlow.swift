import SwiftUI

// The onboarding cover: four tour screens with small live renditions of the real components (his data), then three
// plan-setup screens. Skip is always there; nothing is required.

enum OBStep: Int, CaseIterable {
    case strip, coach, pages, undo, routines, supplements, plan
    var isTour: Bool { rawValue < 4 }
}

struct OBFlow: View {
    var start: OBStart
    var close: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var step: OBStep
    @State private var forward = true

    init(start: OBStart, close: @escaping () -> Void) {
        self.start = start
        self.close = close
        var first: OBStep = start == .plan ? .routines : .strip
        #if DEBUG
        // --ob-step 1…7: open on that screen (screenshots).
        if let n = LaunchArgs.value("--ob-step").flatMap(Int.init), let s = OBStep(rawValue: n - 1) { first = s }
        #endif
        _step = State(initialValue: first)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    content
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .opacity))
            }
            .scrollIndicators(.hidden)
            footer
        }
        .background(PageBackground().ignoresSafeArea())
        .animation(.snappy(duration: 0.32), value: step)
    }

    // MARK: Chrome

    var steps: [OBStep] { start == .plan ? [.routines, .supplements, .plan] : OBStep.allCases }

    var topBar: some View {
        HStack(spacing: 12) {
            if step != steps.first {
                Button { go(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Back")
            }
            HStack(spacing: 4) {
                ForEach(steps, id: \.self) { s in
                    Capsule().fill(s.rawValue <= step.rawValue ? look.accent : look.track)
                        .frame(width: s == step ? 18 : 8, height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \((steps.firstIndex(of: step) ?? 0) + 1) of \(steps.count)")
            Spacer()
            Button("Skip") { finish() }
                .font(.system(size: 16)).foregroundStyle(look.mute)
                .buttonStyle(.plain)
                .frame(height: 44).padding(.horizontal, 6)
        }
        .padding(.horizontal, 16).padding(.top, 6).frame(height: 56)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kicker).font(TypeScale.subtitle).foregroundStyle(look.mute)
            Text(title).font(TypeScale.pageTitle).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            Text(copy).font(TypeScale.body).foregroundStyle(look.ink.opacity(0.8)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .appear()
    }

    var kicker: String {
        if step.isTour { return "Quick tour · \(step.rawValue + 1) of 4" }
        return "Set up my plan · \(step.rawValue - 3) of 3"
    }

    var title: String {
        switch step {
        case .strip: "Today at a glance"
        case .coach: "Talk to Eden"
        case .pages: "Four pages"
        case .undo: "Everything can be undone"
        case .routines: "Your routines"
        case .supplements: "Your supplements"
        case .plan: "Your daily plan"
        }
    }

    var copy: String {
        switch step {
        case .strip: "The strip at the top is today in four numbers. Tap any of them to open the detail; the arrow opens all of today."
        case .coach: "Type, or hold the orb and talk. A quick log like \"2 eggs and toast\" saves right away. A question gets an answer, often with a chart you can pin to the top of the day."
        case .pages: "Food, Training, Care and Body are a tap away: the grid button beside the message field."
        case .undo: "Every log has Undo. Settings → What Eden did lists each change with its own Undo. Guardrails decide what Eden may change on its own."
        case .routines: "Read from your workouts over the last 8 weeks. If a name is off, change it here."
        case .supplements: "Pick the ones you take every day, and when. Add any that are missing."
        case .plan: "Your targets from Life. Choose what to track today. The ones your data can prove tick themselves."
        }
    }

    @ViewBuilder var footer: some View {
        VStack(spacing: 10) {
            switch step {
            case .undo:
                Button("Set up my plan") { go(1) }.buttonStyle(RelayButton(kind: .primary, full: true))
                Button("Not now") { finish() }.buttonStyle(RelayButton(kind: .ghost, full: true))
            case .routines:
                Button(store.training.routines.isEmpty ? "Next" : "Looks right") { go(1) }
                    .buttonStyle(RelayButton(kind: .primary, full: true))
            case .plan:
                Button("Done") { finish() }.buttonStyle(RelayButton(kind: .primary, full: true))
            default:
                Button("Next") { go(1) }.buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
    }

    @ViewBuilder var content: some View {
        switch step {
        case .strip: OBStripDemo()
        case .coach: OBCoachDemo()
        case .pages: OBPagesDemo()
        case .undo: OBUndoDemo()
        case .routines: OBRoutinesStep()
        case .supplements: OBSupplementsStep()
        case .plan: OBPlanStep()
        }
    }

    func go(_ d: Int) {
        guard let i = steps.firstIndex(of: step) else { return }
        let j = i + d
        guard steps.indices.contains(j) else { finish(); return }
        forward = d > 0
        step = steps[j]
    }

    func finish() {
        OBPrefs.seen = true
        close()
    }
}

// MARK: Tour demos (live components, his data)

/// A small frame around a live rendition so it reads as an example, not as the screen itself.
struct OBStage<Content: View>: View {
    var inset: CGFloat = 14
    @ViewBuilder var content: Content
    @Environment(\.look) var look
    var body: some View {
        content
            .allowsHitTesting(false)
            .padding(inset)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(look.isGlass ? Color.white.opacity(0.25) : Color.white.opacity(0.025)))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(look.hairline, style: StrokeStyle(lineWidth: 0.75, dash: [4, 4])))
            .accessibilityElement(children: .contain)
    }
}

struct OBStripDemo: View {
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            OBStage(inset: 6) { LBGlanceStrip(onCell: { _ in }) }
            Panel(padding: 14) {
                point("Food", "Calories so far, and protein against your target")
                Rule()
                point("Recovery", "This morning's recovery from WHOOP")
                Rule()
                point("Plan", "How many of today's plan items are done")
                Rule()
                point("Next", "Your next lift or meal. When a lift is due, Start")
            }
        }
    }

    func point(_ t: String, _ d: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(t).font(TypeScale.bodyMedium).foregroundStyle(look.ink).frame(width: 82, alignment: .leading)
            Text(d).font(TypeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }
}

struct OBCoachDemo: View {
    @Environment(\.look) var look
    var body: some View {
        OBStage {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("Ask or tell Eden…").font(.system(size: 17)).foregroundStyle(look.faint)
                    Spacer()
                    OrbView(state: .idle, size: 30, animated: false)
                }
                .padding(.leading, 18).padding(.trailing, 8).frame(height: 50)
                .glassEffect(.regular, in: .capsule)
                Panel(padding: 16) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Sleep").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                        Spacer()
                        Text("Last 14 days").font(TypeScale.caption).foregroundStyle(look.faint)
                    }
                    MetricChart(metric: .sleep, days: 14, compare: .normal, highlight: .latest, height: 110).padding(.top, 10)
                }
                HStack(spacing: 6) {
                    Image(systemName: "pin").font(.system(size: 13, weight: .medium))
                    Text("Pin to the top").font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(look.accentInk)
                .padding(.leading, 4)
            }
        }
    }
}

struct OBPagesDemo: View {
    var body: some View {
        OBStage { LTPagesMenu(open: { _ in }) }
    }
}

struct OBUndoDemo: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let latest = store.activity.entries.sorted { $0.time > $1.time }.prefix(2)
        VStack(alignment: .leading, spacing: 14) {
            Panel(padding: 16) {
                Line(symbol: "arrow.uturn.backward", title: "Undo on each log", detail: "Right on the card, in the conversation")
                Rule(inset: 34)
                Line(symbol: "clock.arrow.circlepath", title: "What Eden did", detail: "Settings · every change, each with Undo")
                Rule(inset: 34)
                Line(symbol: "hand.raised", title: "Guardrails", detail: store.chat.guardrails.summary)
            }
            if !latest.isEmpty {
                SectionHeader(title: "Latest changes")
                Panel(padding: 14) {
                    ForEach(Array(latest.enumerated()), id: \.element.id) { i, e in
                        GRActivityRow(entry: e)
                        if i < latest.count - 1 { Rule(inset: 68) }
                    }
                }
            }
        }
    }
}
