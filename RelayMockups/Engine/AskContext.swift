import SwiftUI

/// What a page tells Coach when its orb opens the chat: a removable "About <title>" chip, a detail sentence that
/// quietly prefixes the first question, and suggested questions. Pages supply it with `.askContext(...)`.
struct AskContext: Codable, Hashable {
    var title: String
    /// One plain sentence of what's on the page, from the store ("Food diary for today: 1,240 kcal, 96 g protein so far.").
    var detail: String
    var suggestions: [String] = []
}

private struct AskContextKey: EnvironmentKey { static let defaultValue: AskContext? = nil }
extension EnvironmentValues {
    var askContext: AskContext? {
        get { self[AskContextKey.self] }
        set { self[AskContextKey.self] = newValue }
    }
}

extension View {
    /// The context the orb on this page hands to Coach.
    func askContext(_ c: AskContext?) -> some View { environment(\.askContext, c) }
}

// MARK: Contexts for the root pages (computed from the store, never invented)

extension AppStore {
    var todayAskContext: AskContext {
        let t = totalsSoFar(todayKey)
        var bits = ["\(Fmt.n(t.kcal)) kcal and \(Fmt.n(t.protein)) g protein logged so far"]
        if let d = body.today { bits.append("slept \(Fmt.hm(d.sleepHours)), recovery \(Fmt.n(d.recovery))%") }
        if let a = training.active { bits.append("\(a.name) in progress") } else if let n = training.nextRoutine { bits.append("\(n.name) is next") }
        return AskContext(title: "Today", detail: "They're looking at Today (\(clock.dayTitle)): " + bits.joined(separator: "; ") + ".",
                          suggestions: ["How am I doing today?", "What's left to eat?", "Should I train hard today?"])
    }

    var foodAskContext: AskContext {
        let t = totalsSoFar(todayKey), g = todayTargets
        return AskContext(title: "Food", detail: "They're looking at the food diary for today: \(Fmt.n(t.kcal)) of \(Fmt.n(g.kcal)) kcal, \(Fmt.n(t.protein)) g protein against a \(Fmt.n(g.proteinFloor)) g floor.",
                          suggestions: ["How's my protein this week?", "What should dinner look like?", "Log 2 eggs and toast"])
    }

    var trainingAskContext: AskContext {
        let detail: String
        if let a = training.active { detail = "They're in the Training tab with \(a.name) running, \(a.doneSets) of \(a.totalSets) sets done." }
        else { detail = "They're looking at Training: \(sessionsThisWeek) sessions in the last 7 days\(training.nextRoutine.map { ", \($0.name) is next" } ?? "")." }
        return AskContext(title: "Training", detail: detail,
                          suggestions: ["Start my next workout here", "How's my bench going?", "Make today lighter"])
    }

    var careAskContext: AskContext {
        let ticked = care.done[todayKey]?.count ?? 0
        return AskContext(title: "Care", detail: "They're looking at Care: \(ticked) of \(care.commandments.count) plan items ticked today, \(care.supplements.count) supplements in the plan.",
                          suggestions: ["I'm upping my magnesium", "Add 10 minutes of stretching", "How did I sleep this week?"])
    }

    var trendsAskContext: AskContext {
        AskContext(title: "Trends", detail: "They're looking at their trends for the week of \(weekStory.range).",
                   suggestions: ["Pull up all my strain numbers", "Does sleep affect my recovery?", "Show my weight trend"])
    }
}
