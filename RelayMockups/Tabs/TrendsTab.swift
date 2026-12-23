import SwiftUI

/// Life A · Trends: the week story (D3) on top, then "Ask about your data" (D2), then four key charts.
struct TrendsTab: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Page(spacing: 26) {
            PageHeader(title: "Trends", subtitle: "Week of \(store.weekStory.range)").askContext(store.trendsAskContext).appear()
            WeekStoryContent(showHeader: false).appear(0.03)
            AskPanel().id("ask")
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Key charts").id("charts")
                WeightTrendPanel()
                HabitsPanel().id("habits")
                HRVTrendPanel()
                SleepTrendPanel()
            }
        }
        .protoPush()
    }
}
