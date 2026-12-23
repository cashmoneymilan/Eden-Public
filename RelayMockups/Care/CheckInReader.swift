import Foundation

/// Reads an evening check-in said (or typed) in his own words: scores that quote the words they came from,
/// checklist items it can tick, supplements mentioned, and the journal text. Rule-based and local.
/// A score with no matching words stays blank; nothing is guessed.
struct CheckInReading {
    struct Tick: Identifiable, Hashable { var id: Int { index }; var index: Int; var quote: String }
    struct Dose: Identifiable, Hashable { var id: String { supplementID }; var supplementID: String; var name: String; var dose: String?; var quote: String }

    var heard: String
    var scores: [CheckScore] = []
    var ticks: [Tick] = []
    var doses: [Dose] = []
    var journal: String = ""

    func score(_ k: CheckKind) -> CheckScore? { scores.first { $0.kind == k } }
}

enum CheckInReader {
    static func read(_ raw: String, supplements: [Supplement]) -> CheckInReading {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var r = CheckInReading(heard: text)
        let parse = Matcher.parse(text, supplements: supplements)
        // "not sore" matches the matcher's "* sore"; drop negated quotes and let the rules below read them.
        r.scores = parse.feelings.map(\.score).filter { q in !(q.quote.map { $0.hasPrefix("not ") || $0.hasPrefix("no ") } ?? false) }
        let t = Matcher.tokenize(text)

        // Extra feeling phrases for the evening ("mood's good", "energy dipped", "not sore").
        for rule in extraFeelings where !r.scores.contains(where: { $0.kind == rule.kind }) {
            if let q = find(rule.phrases, in: t) { r.scores.append(CheckScore(kind: rule.kind, value: rule.value, quote: q)) }
        }
        r.scores.sort { CheckKind.allCases.firstIndex(of: $0.kind)! < CheckKind.allCases.firstIndex(of: $1.kind)! }

        // Checklist (the commandments, by index).
        if let q = find(["hit protein", "hit my protein", "got my protein", "protein floor", "hit 180", "protein goal", "hit my protein goal"], in: t) {
            r.ticks.append(.init(index: 0, quote: q))
        }
        if let (n, q) = number(after: ["slept", "sleep"], before: ["hours", "hour", "hrs"], in: t), n >= 7.5 {
            r.ticks.append(.init(index: 1, quote: q))
        }
        if let (n, q) = steps(in: t), n >= 8000 { r.ticks.append(.init(index: 2, quote: q)) }
        if let q = find(["lifted", "trained", "worked out", "did lower a", "did lower b", "did upper a", "did upper b", "hit the gym", "went to the gym"], in: t) {
            r.ticks.append(.init(index: 3, quote: q))
        }
        if let q = find(["weighed in", "weighed myself", "did my weigh in", "stepped on the scale"], in: t) {
            r.ticks.append(.init(index: 4, quote: q))
        }
        if let q = find(["no liquid calories", "no soda", "no juice", "only water", "just water", "no alcohol", "no drinks"], in: t) {
            r.ticks.append(.init(index: 5, quote: q))
        }
        if let q = find(["planned my meals", "pre decided", "prepped my meals", "meal prep", "meal prepped", "planned lunch and dinner"], in: t) {
            r.ticks.append(.init(index: 6, quote: q))
        }

        r.doses = parse.supplements.map { .init(supplementID: $0.supplement.id, name: $0.supplement.name, dose: $0.dose, quote: $0.said) }
        r.journal = punctuate(text)
        return r
    }

    struct FeelingRule { var kind: CheckKind; var value: Int; var phrases: [String] }
    static let extraFeelings: [FeelingRule] = [
        .init(kind: .mood, value: 5, phrases: ["great day", "amazing day", "mood is great", "mood's great"]),
        .init(kind: .mood, value: 4, phrases: ["good day", "mood is good", "mood's good", "mood was good", "nice day", "in good spirits"]),
        .init(kind: .mood, value: 2, phrases: ["bad day", "rough day", "hard day", "mood is low", "mood's low", "mood was low", "frustrated"]),
        .init(kind: .energy, value: 2, phrases: ["energy dipped", "energy crashed", "energy was low", "low on energy", "crashed"]),
        .init(kind: .energy, value: 4, phrases: ["energy was good", "energy was high", "felt strong", "energetic"]),
        .init(kind: .soreness, value: 5, phrases: ["not sore", "no soreness", "not sore at all", "feel fresh", "felt fresh"]),
        .init(kind: .stress, value: 2, phrases: ["stressful", "busy day", "hectic", "under pressure", "wired"]),
        .init(kind: .stress, value: 4, phrases: ["not stressed", "low stress", "easy day", "relaxing"]),
    ]

    /// First phrase found (longest phrases first), returned as the words matched.
    static func find(_ phrases: [String], in t: [String]) -> String? {
        let ps = phrases.map { Matcher.tokenize($0) }.sorted { $0.count > $1.count }
        for p in ps where !p.isEmpty {
            var i = 0
            while i + p.count <= t.count {
                if Array(t[i..<(i + p.count)]) == p {
                    // "not stressed" must not count as "stressed": skip a match right after "not"/"no".
                    if i > 0, ["not", "no", "never"].contains(t[i - 1]), !["not", "no"].contains(p[0]) { i += 1; continue }
                    return p.joined(separator: " ")
                }
                i += 1
            }
        }
        return nil
    }

    /// "slept 8 hours" → (8, "slept 8 hours")
    static func number(after starts: [String], before units: [String], in t: [String]) -> (Double, String)? {
        for i in t.indices where starts.contains(t[i]) {
            for j in (i + 1)..<min(t.count, i + 5) {
                if let n = Double(t[j]), j + 1 < t.count, units.contains(t[j + 1]) { return (n, t[i...(j + 1)].joined(separator: " ")) }
            }
        }
        return nil
    }

    /// "walked 9k", "9000 steps", "nine thousand steps", "10k steps" → step count and the words.
    static func steps(in t: [String]) -> (Double, String)? {
        func value(_ k: Int) -> (Double, Int)? {   // value and tokens used
            let w = t[k]
            if w.hasSuffix("k"), let n = Double(w.dropLast()) { return (n * 1000, 1) }
            if let n = Double(w) {
                if k + 1 < t.count, t[k + 1] == "thousand" { return (n * 1000, 2) }
                return (n, 1)
            }
            return nil
        }
        for k in t.indices {
            guard let (n, used) = value(k) else { continue }
            let after = k + used
            if after < t.count, t[after] == "steps" || t[after] == "step" { return (n, t[k...after].joined(separator: " ")) }
            if k > 0, ["walked", "walk", "steps"].contains(t[k - 1]), n >= 1000 { return (n, t[(k - 1)..<after].joined(separator: " ")) }
        }
        return nil
    }

    /// His words with punctuation only: capital first letter, a closing full stop.
    static func punctuate(_ s: String) -> String {
        var out = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let f = out.first else { return "" }
        out = f.uppercased() + out.dropFirst()
        if let last = out.last, !".!?".contains(last) { out += "." }
        return out
    }
}

extension CheckKind {
    /// Plain words for a 1–5 score (1 = worst, 5 = best for every kind).
    func word(_ v: Int) -> String {
        let v = max(1, min(5, v))
        switch self {
        case .soreness: return ["Very sore", "Sore", "A little sore", "Barely sore", "Not sore"][v - 1]
        case .stress: return ["Very stressed", "Stressed", "Some stress", "Calm", "Very calm"][v - 1]
        case .sleep: return ["Awful", "Poor", "Okay", "Good", "Great"][v - 1]
        default: return ["Very low", "Low", "Okay", "Good", "Great"][v - 1]
        }
    }
}
