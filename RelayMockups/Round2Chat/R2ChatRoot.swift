import SwiftUI

// Round 2 · chat storyboards. Static frames rendered from real SwiftUI over the sample store.
//
//   --r2chat <id> [--step n] [--look black|glass]
//
// ids: chart-answer, drill-down, workout-in-chat, today-workout-mode, plan-edit, voice-mode, ask-from-page, plan-autotick.
// Each storyboard prepares the store (reset to the seed, evening clock), then draws one frame.

enum R2Chat {
    static let id: String? = LaunchArgs.value("--r2chat")
    static let step: Int = Int(LaunchArgs.value("--step") ?? "1") ?? 1
    static var glass: Bool { LaunchArgs.value("--look") == "glass" }
}

struct R2ChatRoot: View {
    var id: String
    @Environment(AppStore.self) private var store
    @State private var ready = false

    var body: some View {
        let look = Look(material: R2Chat.glass ? .glass : .black, accentKind: .green)
        ZStack {
            PageBackground()
            if ready { R2Scene(id: id, step: R2Chat.step) }
        }
        .environment(\.look, look)
        .tint(look.accentInk)
        .preferredColorScheme(look.scheme)
        .overlay(alignment: .topLeading) {
            SampleMark().environment(\.look, look)
                .padding(.leading, 38).padding(.top, 46).ignoresSafeArea().allowsHitTesting(false)
        }
        .task {
            // Same starting point for every frame: the seed, at 8:35 PM (plan-autotick: 7:40 AM, mid-day for the plan).
            store.clock.pretend = id == "plan-autotick" ? .morning : .evening
            store.seed()
            R2Prep.run(id, step: R2Chat.step, store: store)
            ready = true
        }
    }
}

/// Picks the storyboard.
struct R2Scene: View {
    var id: String
    var step: Int
    var body: some View {
        switch id {
        case "chart-answer": R2ChartAnswerScene(step: step)
        case "drill-down": R2DrillDownScene(step: step)
        case "workout-in-chat": R2WorkoutChatScene(step: step)
        case "today-workout-mode": R2TodayWorkoutScene(step: step)
        case "plan-edit": R2PlanEditScene(step: step)
        case "voice-mode": R2VoiceModeScene(step: step)
        case "ask-from-page": R2AskFromPageScene(step: step)
        case "plan-autotick": R2PlanAutoTickScene(step: step)
        default: Text("Unknown storyboard \(id)").foregroundStyle(.red)
        }
    }
}
