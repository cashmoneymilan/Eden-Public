import SwiftUI

/// Routes `--concept <area>-<option> --step n` to the storyboard frame.
struct ConceptRoot: View {
    var id: String
    var step: Int
    @Environment(\.look) var look

    var body: some View {
        frame
            .environment(\.look, look)
    }

    @ViewBuilder var frame: some View {
        switch id {
        // Today
        case "today-T1": AppShell(selected: 0) { MorningBriefView(step: step) }
        case "today-T2": AppShell(selected: 0, capsule: true) { TodayView() }
        case "today-T3": AppShell(selected: 0) { DayTimelineView(evening: step == 2) }
        // Capture
        case "capture-C1": CaptureOrbConcept(step: step)
        case "capture-C2": CapturePlusConcept(step: step)
        case "capture-C3": CaptureSiriConcept(step: step)
        // Food
        case "food-F1": FoodVoiceConcept(step: step)
        case "food-F2": FoodSearchConcept(step: step)
        case "food-F3": FoodPhotoConcept(step: step)
        case "food-F4": FoodCheckInConcept(step: step)
        // Training
        case "training-R1": TrainingLoggerConcept()
        case "training-R2": TrainingVoiceConcept(step: step)
        case "training-R3": TrainingAdaptiveConcept(step: step)
        // Coach
        case "coach-K1": CoachSheetConcept()
        case "coach-K2": CoachHomeConcept(step: step)
        case "coach-K3": CoachAmbientConcept(step: step)
        // Trends
        case "trends-D1": AppShell(selected: 3) { TrendsView() }
        case "trends-D2": AppShell(selected: 3) { AskTrendsView(step: step) }
        case "trends-D3": AppShell(selected: 3) { WeeklyStoryView(step: step) }
        // Care
        case "care-E1": AppShell(selected: 4) { CareView() }
        case "care-E2": CareVoiceConcept(step: step)
        // Structure
        case "structure-S1": AppShell(selected: 0, capsule: true) { MorningBriefView(step: 1) }
        case "structure-S2": StructureModesConcept(step: step)
        case "structure-S3": StructureTwoAppsConcept(step: step)
        // Settings
        case "settings-P1": SettingsConceptView()
        default:
            Text("Unknown concept \(id)").foregroundStyle(.white)
        }
    }
}

/// Presents a sheet shortly after launch (a sheet can't be presented in the first frame).
struct AutoSheet<SheetContent: View>: ViewModifier {
    var detents: Set<PresentationDetent> = [.large]
    @ViewBuilder var sheet: SheetContent
    @State private var shown = false
    @Environment(\.look) var look
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $shown) {
                sheet
                    .environment(\.look, look)
                    .tint(look.accentInk)
                    .preferredColorScheme(look.scheme)
                    .presentationDetents(detents)
                    .presentationBackground { SheetBackground() }
                    .presentationCornerRadius(28)
            }
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { shown = true } }
    }
}

extension View {
    func autoSheet<S: View>(_ detents: Set<PresentationDetent> = [.large], @ViewBuilder _ sheet: () -> S) -> some View {
        modifier(AutoSheet(detents: detents, sheet: sheet))
    }
}
