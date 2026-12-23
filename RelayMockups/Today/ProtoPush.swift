import SwiftUI

/// Screenshot helper for this agent's screens: `--push week|body|sleep|food|training|care|meal|workout` pushes that
/// page on launch (only on the root page of the selected tab). Has no effect without the launch argument.
struct ProtoPushModifier: ViewModifier {
    @Environment(AppStore.self) private var store
    @State private var target: String?
    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $target) { t in destination(t) }
            .task {
                guard let t = LaunchArgs.value("--push"), target == nil else { return }
                try? await Task.sleep(for: .milliseconds(900))
                target = t
            }
    }
    @ViewBuilder func destination(_ t: String) -> some View {
        switch t {
        case "food-day": FoodDayView(day: store.clock.key(Int(LaunchArgs.value("--food-day") ?? "0") ?? 0))
        case "week": WeekStoryPage()
        case "body": BodyView()
        case "sleep": SleepRecoveryView()
        case "food": FoodHistoryView()
        case "training": TrainingHistoryView()
        case "care": CareHistoryView()
        case "meal":
            if let e = store.foodSoFar(store.todayKey).last ?? store.food.entries.max(by: { $0.time < $1.time }) { MealDetailView(entryID: e.id) }
        case "workout":
            if let w = store.training.history.max(by: { $0.start < $1.start }) { WorkoutDetailView(workout: w) }
        default: EmptyView()
        }
    }
}

extension View {
    func protoPush() -> some View { modifier(ProtoPushModifier()) }
}
