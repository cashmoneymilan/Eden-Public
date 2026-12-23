import SwiftUI
import Observation

struct CoachSource: Hashable {
    var symbol: String
    var text: String
}

struct CoachTurn: Identifiable {
    let id = UUID()
    var question: String
    var answer: String?
    var sources: [CoachSource] = []
}

/// Scripted Coach, computed from the sample store. Answers a handful of questions with real numbers and sources;
/// says plainly when it can't. Also produces the one-line inline notes (`notes`).
@Observable
final class ScriptedCoachEngine {
    private(set) var turns: [CoachTurn] = []
    private(set) var thinking = false
    /// Briefly true after an answer lands (orb shows "speaking").
    private(set) var speaking = false
    let speech = SpeechService()

    @ObservationIgnored private unowned let store: AppStore
    @ObservationIgnored private var task: Task<Void, Never>?

    init(store: AppStore) { self.store = store }

    static let suggestions = ["Protein this week", "What's left today?", "My last bench", "Sleep this week", "Weight trend"]
    static let fallback = "In the prototype, Eden answers only a few questions: protein this week, what's left today, your last lift, sleep, recovery and weight. For anything else, connect ChatGPT in Settings."

    func nutritionTargets(for day: DayKey) -> FoodModel.Targets { store.targets(for: day) }

    func reset() { task?.cancel(); turns = []; thinking = false; speaking = false }

    func ask(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking else { return }
        turns.append(CoachTurn(question: q))
        thinking = true
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard let self, !Task.isCancelled else { return }
            let (a, s) = self.answer(q)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                self.turns[self.turns.count - 1].answer = a
                self.turns[self.turns.count - 1].sources = s
                self.thinking = false
                self.speaking = true
            }
            try? await Task.sleep(for: .seconds(2.2))
            self.speaking = false
        }
    }

    // MARK: Answers

    func answer(_ question: String) -> (String, [CoachSource]) {
        let q = question.lowercased()
        func has(_ words: String...) -> Bool { words.contains { q.contains($0) } }

        if let ex = Matcher.exerciseName(in: Matcher.tokenize(q), before: .max) { return lift(ex) }
        if has("left", "remaining", "how much", "calorie", "kcal", "today", "budget") && !has("sleep", "weight") { return leftToday() }
        if has("protein") { return proteinWeek() }
        if has("sleep", "slept", "bed") { return sleepWeek() }
        if has("recover", "hrv", "readiness", "strain") { return recoveryToday() }
        if has("weight", "weigh", "trend", "losing", "lost", "scale", "pounds") { return weightTrend() }
        if has("lift", "workout", "training", "gym") {
            if let w = store.training.history.filter({ $0.name != TrainingModel.looseName }).max(by: { $0.start < $1.start }),
               let first = w.exercises.first { return lift(first.name) }
        }
        let p = Matcher.parse(question)
        if !p.foods.isEmpty || !p.sets.isEmpty {
            return ("That sounds like something to log. Hold the orb and say it, or use the capture sheet, and it goes straight to your diary.", [])
        }
        return (Self.fallback, [])
    }

    func leftToday() -> (String, [CoachSource]) {
        let t = store.todayTargets
        let m = store.totalsSoFar(store.todayKey)
        let kcalLeft = t.kcal - m.kcal
        let pLeft = t.protein - m.protein
        let floorLeft = t.proteinFloor - m.protein
        var s = "Today so far: \(n(m.kcal)) kcal and \(n(m.protein)) g protein. "
        if kcalLeft >= 0 { s += "That leaves \(n(kcalLeft)) kcal" } else { s += "You're \(n(-kcalLeft)) kcal over \(n(t.kcal))" }
        if pLeft > 0 {
            s += kcalLeft >= 0 ? " and \(n(pLeft)) g protein to reach \(n(t.protein)) g" : ", with \(n(pLeft)) g protein still to reach \(n(t.protein)) g"
            if floorLeft > 0 { s += " (\(n(floorLeft)) g to your \(n(t.proteinFloor)) g floor)." } else { s += ". The floor is already covered." }
        } else {
            s += ". Protein is at \(n(m.protein)) g, past your \(n(t.protein)) g target."
        }
        return (s, [CoachSource(symbol: "fork.knife", text: "Today's diary"), CoachSource(symbol: "target", text: "Your targets")])
    }

    func proteinWeek() -> (String, [CoachSource]) {
        let floor = store.todayTargets.proteinFloor
        let days = (-7 ... -1).map { store.clock.key($0) }.filter { !store.food.entries(on: $0).isEmpty }
        guard !days.isEmpty else { return ("There's no food logged in the last seven days yet.", []) }
        let values = days.map { store.food.totals(on: $0).protein }
        let avg = values.reduce(0, +) / Double(values.count)
        let hits = values.filter { $0 >= floor }.count
        let partial = days.filter { store.food.entries(on: $0, meal: .dinner).isEmpty }.count
        let today = store.totalsSoFar(store.todayKey).protein
        var s = "Over the last \(days.count) logged days you averaged \(n(avg)) g of protein and reached the \(n(floor)) g floor on \(hits) of them."
        if partial > 0 { s += " \(partial == 1 ? "One day has" : "\(partial) days have") no dinner logged, so \(partial == 1 ? "it reads" : "they read") low." }
        s += " Today so far: \(n(today)) g."
        return (s, [CoachSource(symbol: "fork.knife", text: "Food diary · 7 days"), CoachSource(symbol: "target", text: "Your targets")])
    }

    func lift(_ exercise: String) -> (String, [CoachSource]) {
        let tr = store.training
        let past = tr.history.sorted { $0.start > $1.start }.compactMap { w in w.exercises.first { $0.name == exercise && $0.doneCount > 0 }.map { (w, $0) } }
        guard let (w, e) = past.first, let top = e.topSet else {
            return ("There's no \(exercise.lowercased()) in your training history yet.", [CoachSource(symbol: "dumbbell", text: "Training history")])
        }
        let r = store.clock.relativeDay(w.start)
        let when = ["Today", "Yesterday"].contains(r) ? r.lowercased() : "on \(r)"
        var s = "Your last \(exercise.lowercased()) was \(when) in \(w.name): top set \(top.text) across \(e.doneCount) working sets."
        if past.count > 1, let prev = past[1].1.topSet {
            s += " The time before: \(prev.text)."
            if let a = top.weight, let b = prev.weight, a > b { s += " That's \(FoodDef.fmt(a - b)) lb up." }
        }
        if let next = tr.nextRoutine, next.exercises.contains(where: { $0.name == exercise }) { s += " It's in \(next.name), next in your rotation." }
        return (s, [CoachSource(symbol: "dumbbell", text: "Training history")])
    }

    func sleepWeek() -> (String, [CoachSource]) {
        let nights = store.body.last(7)
        guard !nights.isEmpty else { return ("No sleep data yet.", []) }
        let avg = nights.map(\.sleepHours).reduce(0, +) / Double(nights.count)
        let over = nights.filter { $0.sleepHours >= 7.5 }.count
        let last = nights.last!.sleepHours
        let s = "The last \(nights.count) nights averaged \(hm(avg)) asleep; \(over) of \(nights.count) were over your 7.5 h line. Last night: \(hm(last))."
        return (s, [CoachSource(symbol: "moon", text: "Sleep · 7 nights"), CoachSource(symbol: "list.bullet", text: "Your plan")])
    }

    func recoveryToday() -> (String, [CoachSource]) {
        guard let d = store.body.today else { return ("No recovery data yet.", []) }
        let hrvN = store.body.normal { $0.hrv }
        let s = "Recovery is \(n(d.recovery))% this morning. HRV \(n(d.hrv)) ms against your normal \(n(hrvN.mean - hrvN.sd))–\(n(hrvN.mean + hrvN.sd)) ms, resting heart rate \(n(d.rhr)) bpm."
        return (s, [CoachSource(symbol: "waveform.path.ecg", text: "Recovery · 30 days")])
    }

    func weightTrend() -> (String, [CoachSource]) {
        let avg = store.body.weightAverage
        guard let now = avg.last else { return ("No weigh-ins yet.", []) }
        func avgAgo(_ days: Int) -> Double? {
            let target = Calendar.current.date(byAdding: .day, value: -days, to: now.date)!
            return avg.last { $0.date <= target }?.value
        }
        var s = "Your 7-day average is \(store.weightUnit.show(now.value))"
        if let w = avgAgo(7) { s += ", \(now.value <= w ? "down" : "up") \(store.weightUnit.show(abs(now.value - w))) from a week ago" }
        if let m = avgAgo(28) {
            let rate = (m - now.value) / 4
            s += " and \(now.value <= m ? "down" : "up") \(store.weightUnit.show(abs(now.value - m))) over four weeks, about \(store.weightUnit.show(abs(rate))) a week"
        }
        s += "."
        return (s, [CoachSource(symbol: "scalemass", text: "Weight · 28 days")])
    }

    // MARK: Inline notes (for Food, Today, Do)

    /// "62 g protein to your 180 g floor. A Core Power and a usual dinner cover it." nil once the floor is met.
    func proteinNote() -> String? {
        let m = store.food.totals(on: store.todayKey)
        let floor = store.todayTargets.proteinFloor
        let left = floor - m.protein
        guard left > 0 else { return nil }
        let hasDinner = !store.food.entries(on: store.todayKey, meal: .dinner).isEmpty
        let dinners = store.food.entries.filter { $0.meal == .dinner && $0.day != store.todayKey }.map(\.macros.protein)
        let typical = dinners.isEmpty ? 50 : dinners.reduce(0, +) / Double(dinners.count)
        if !hasDinner && typical >= left { return "\(n(left)) g protein to your \(n(floor)) g floor. A usual dinner (about \(n(typical)) g) covers it." }
        if !hasDinner { return "\(n(left)) g protein to your \(n(floor)) g floor. A usual dinner gives about \(n(typical)) g; add a shake to close the gap." }
        return "\(n(left)) g protein to your \(n(floor)) g floor. A Core Power (42 g) would \(left <= 42 ? "cover it" : "help")."
    }

    /// A one-liner after a meal: "Breakfast: 412 kcal, 38 g protein. 142 g to the floor."
    func mealNote(_ meal: Meal, day: DayKey) -> String? {
        let es = store.food.entries(on: day, meal: meal)
        guard !es.isEmpty else { return nil }
        let m = es.reduce(Macros()) { $0 + $1.macros }
        let total = store.food.totals(on: day)
        let left = store.todayTargets.proteinFloor - total.protein
        return "\(meal.title): \(n(m.kcal)) kcal, \(n(m.protein)) g protein." + (left > 0 ? " \(n(left)) g to the floor." : " Floor met.")
    }

    // MARK: Formatting

    func n(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v))"
    }
    func hm(_ hours: Double) -> String {
        let mins = Int((hours * 60).rounded())
        return "\(mins / 60)h \(String(format: "%02d", mins % 60))m"
    }
}
