import Foundation

/// `--matcher-selfcheck`: prints what the matcher makes of sample phrases (read with `simctl launch --console`).
enum MatcherSelfCheck {
    static let phrases = [
        "2 eggs and toast",
        "the usual eggs and toast",
        "two scrambled eggs, two slices of sourdough with butter, and a black coffee",
        "a cup of rice and 200 grams of chicken",
        "half an avocado",
        "Just had a Core Power, the chocolate one, and an apple",
        "oikos pro and a banana for breakfast",
        "a scoop of whey with oats",
        "6 oz salmon and a cup of broccoli",
        "chipotle bowl for lunch",
        "185 for 8",
        "185 x 8",
        "one eighty-five for eight",
        "bodyweight for 12",
        "bench 185 for 8 then 185 for 7",
        "8 reps at 225",
        "two twenty-five for five on squat",
        "creatine 5 grams",
        "took my vitamin D",
        "5g creatine and fish oil",
        "slept badly",
        "my legs are sore and energy is low",
        "slept great, not sore",
        "weighed in at 178.4",
        "a couple of eggs and a dozen almonds",
        "two and a half cups of rice",
        "I had a burrito",
    ]

    static func run() {
        for p in phrases { print("MATCH «\(p)» → \(describe(Matcher.parse(p)))") }
    }

    static func describe(_ r: ParseResult) -> String {
        var parts: [String] = []
        if let m = r.meal { parts.append("meal=\(m.rawValue)") }
        if r.mentionsUsual { parts.append("usual") }
        for f in r.foods { parts.append("food[\(f.food.name) \(f.food.amountText(f.qty)) \(Int((f.food.kcal * f.qty).rounded()))kcal \(Int((f.food.protein * f.qty).rounded()))gP]") }
        for s in r.sets { parts.append("set[\(s.exercise ?? "-") \(s.weight.map { FoodDef.fmt($0) } ?? "BW")×\(s.reps)]") }
        for s in r.supplements { parts.append("supp[\(s.supplement.name) \(s.dose ?? "usual")]") }
        for f in r.feelings { parts.append("feel[\(f.score.kind.rawValue)=\(f.score.value) “\(f.score.quote ?? "")”]") }
        if let w = r.weight { parts.append("weight=\(w)") }
        if !r.leftovers.isEmpty { parts.append("left=\(r.leftovers)") }
        return parts.isEmpty ? "(nothing)" : parts.joined(separator: " ")
    }
}
