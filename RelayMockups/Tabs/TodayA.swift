import SwiftUI

/// Life A · Today: the brief (T1) on top, then the dashboard (T2), all live from the store.
/// On Mondays a card links to the week story.
struct TodayA: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 24) {
            PageHeader(title: "Today", subtitle: store.clock.dayTitle + (store.isEvening(at: store.now) ? " · evening" : "")).askContext(store.todayAskContext).appear()
            if store.clock.isMonday { WeekStoryCard().appear(0.02) }
            BriefCard().appear(0.03)
            if store.isEvening(at: store.now) {
                // Evening: what's left first, then how the day went.
                PlanChecklist().id("plan")
                TonightPanel().id("tonight")
                NutritionPanel().id("nutrition")
                bodyCards
            } else {
                bodyCards
                NutritionPanel().id("nutrition")
                PlanChecklist().id("plan")
                TonightPanel().id("tonight")
            }
            BodyLine().id("body")
        }
        .protoPush()
    }

    @ViewBuilder var bodyCards: some View {
        SleepPanel().id("sleep")
        if let d = store.body.today {
            HStack(spacing: 12) {
                LiveRecoveryCard(day: d)
                LiveStrainCard(day: d)
            }
            .id("recovery")
            HeartPanel().id("heart")
        }
    }
}

/// Weight in one line, pushing to Body.
struct BodyLine: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Body")
            NavigationLink { BodyView() } label: {
                Panel(padding: 16) {
                    Line(symbol: "scalemass", title: "Weight", detail: store.lastWeightLabel ?? "No weigh-ins yet", chevron: true)
                }
            }
            .buttonStyle(.plain)
        }
    }
}
