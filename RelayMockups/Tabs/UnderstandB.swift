import SwiftUI

/// Life B · Understand: the week story first, the ask field, then sections that push to Body, Sleep & recovery,
/// Food, Training and Care.
struct UnderstandB: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 26) {
            PageHeader(title: "Understand", subtitle: "Week of \(store.weekStory.range)").askContext(store.trendsAskContext).appear()
            WeekStoryContent(showHeader: false).appear(0.03)
            AskPanel().id("ask")
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Look closer").id("sections")
                VStack(spacing: 0) {
                    link("scalemass", "Body", bodyDetail) { BodyView() }
                    Rule(inset: 34)
                    link("moon", "Sleep & recovery", sleepDetail) { SleepRecoveryView() }
                    Rule(inset: 34)
                    link("fork.knife", "Food", foodDetail) { FoodHistoryView() }
                    Rule(inset: 34)
                    link("dumbbell", "Training", trainingDetail) { TrainingHistoryView() }
                    Rule(inset: 34)
                    link("heart.text.square", "Care", careDetail) { CareHistoryView() }
                }
                .padding(.horizontal, 4)
            }
        }
        .protoPush()
    }

    func link<D: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: { Line(symbol: symbol, title: title, detail: detail, chevron: true) }
            .buttonStyle(.plain)
    }

    var bodyDetail: String {
        guard let a = store.weightAverage(), let b = store.weightAverage(endingOffset: -7) else { return "No weigh-ins yet" }
        return "\(store.weightUnit.show(a)) average · \(store.weightUnit.delta(a - b)) this week"
    }
    var sleepDetail: String {
        let n = store.body.last(7)
        let avg = n.map(\.sleepHours).reduce(0, +) / Double(max(1, n.count))
        return "\(Fmt.hm(avg)) average" + (store.body.today.map { " · recovery \(Fmt.n($0.recovery))% today" } ?? "")
    }
    var foodDetail: String {
        let days = (1...7).map { store.clock.key(-$0) }.filter { !store.food.entries(on: $0).isEmpty }
        guard !days.isEmpty else { return "Nothing logged this week" }
        let p = days.map { store.food.totals(on: $0).protein }.reduce(0, +) / Double(days.count)
        return "\(Fmt.n(p)) g protein a day · \(days.count) days logged"
    }
    var trainingDetail: String {
        "\(store.sessionsThisWeek) sessions in 7 days" + (store.training.nextRoutine.map { " · \($0.name) next" } ?? "")
    }
    var careDetail: String {
        let n = (1...7).filter { store.care.checkIn(on: store.clock.key(-$0)) != nil }.count
        return "Check-in \(n) of 7 nights · \(store.care.journal.count) journal entries"
    }
}
