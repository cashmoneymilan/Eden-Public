import Foundation

/// What the local parser found in one sentence. Pure data; the capture pipeline decides what to do with it.
struct ParseResult {
    struct FoodMatch { var food: FoodDef; var qty: Double; var said: String }
    struct SetMatch: Equatable { var weight: Double?; var reps: Int; var exercise: String?; var said: String }
    struct SupplementMatch { var supplement: Supplement; var dose: String?; var said: String }
    struct FeelingMatch { var score: CheckScore }

    var text: String
    var foods: [FoodMatch] = []
    var sets: [SetMatch] = []
    var supplements: [SupplementMatch] = []
    var feelings: [FeelingMatch] = []
    var weight: Double?
    var meal: Meal?
    var mentionsUsual = false
    /// Words left over that looked like they might be food but matched nothing.
    var leftovers: [String] = []

    var isEmpty: Bool { foods.isEmpty && sets.isEmpty && supplements.isEmpty && feelings.isEmpty && weight == nil && !mentionsUsual }
}

/// Local, rule-based parser for spoken or typed logs. No network, no model.
///
/// Handles: foods with quantities, units and number words ("two eggs", "a cup of rice", "half an avocado",
/// "200 grams of chicken"); sets ("185 for 8", "185 x 8", "one eighty-five for eight", "bodyweight for 12",
/// "bench 185 for 8"); supplements ("creatine 5 grams", "took my vitamin D"); feelings ("slept badly",
/// "legs sore", "energy is low") as check-in scores that quote the words; weigh-ins ("weighed 178.4").
enum Matcher {
    static func parse(_ raw: String, supplements: [Supplement] = CareModel.seedSupplements, weightUnit: WeightUnit = .lb) -> ParseResult {
        var result = ParseResult(text: raw)
        if let pounds = weightUnit.parse(raw), (50...700).contains(pounds) {
            result.weight = pounds; return result
        }
        let tokens = tokenize(raw)
        // Reject invalid numeric input before it can reach formatting or unit conversion.
        guard !tokens.contains(where: { token in
            guard let n = Double(token) else { return false }
            return !n.isFinite || abs(n) > 10_000
        }) else { result.leftovers = [raw]; return result }
        var used = Array(repeating: false, count: tokens.count)

        func mark(_ r: Range<Int>) { for i in r where i < used.count { used[i] = true } }
        func free(_ r: Range<Int>) -> Bool { r.allSatisfy { $0 < used.count && !used[$0] } }
        func text(_ r: Range<Int>) -> String { tokens[r].joined(separator: " ") }

        // Meal words
        for (i, t) in tokens.enumerated() {
            if let m = Meal(rawValue: t) ?? (t == "snacks" ? .snack : nil) ?? (t == "supper" ? .dinner : nil) {
                result.meal = m; used[i] = true
            }
            if t == "usual" { result.mentionsUsual = true; used[i] = true }
        }

        // Feelings (before sets/foods so "slept badly" or "legs sore" never become anything else)
        for f in feelingRules {
            var i = 0
            while i < tokens.count {
                if let len = f.match(tokens, i), free(i..<(i + len)) {
                    let quote = text(i..<(i + len))
                    // "not sore" style negation flips to a good score
                    let negations: Set<String> = ["not", "no", "isn't", "aren't", "never"]
                    let before = i > 0 && negations.contains(tokens[i - 1]) && !used[i - 1]
                    let inside = negations.contains(tokens[i])
                    var value = f.value
                    if before || inside { value = f.value <= 2 ? 4 : 2 }
                    if before { mark((i - 1)..<i) }
                    if !result.feelings.contains(where: { $0.score.kind == f.kind }) {
                        result.feelings.append(.init(score: CheckScore(kind: f.kind, value: value, quote: (before ? tokens[i - 1] + " " : "") + quote)))
                    }
                    mark(i..<(i + len)); i += len
                } else { i += 1 }
            }
        }

        // Weigh-in: "weighed (in) (at) 178.4", "weight (is) 178.4"
        for i in tokens.indices where ["weighed", "weigh", "weight", "weighing"].contains(tokens[i]) && !used[i] {
            var j = i + 1
            while j < tokens.count, ["in", "at", "is", "was", "this", "morning", "of"].contains(tokens[j]) { j += 1 }
            if j < tokens.count, let w = Double(tokens[j]) {
                var end = j + 1
                let explicit = end < tokens.count ? WeightUnit.explicit(tokens[end]) : nil
                let pounds = (explicit ?? weightUnit).toPounds(w)
                if explicit != nil { end += 1 }
                if (50...700).contains(pounds) { result.weight = pounds; mark(i..<end) }
            }
        }

        // Supplements
        let supAliases = supplements.flatMap { s in s.aliases.map { (a: $0.split(separator: " ").map(String.init), s: s) } }
            .sorted { $0.a.count > $1.a.count }
        for (alias, sup) in supAliases {
            var i = 0
            while i + alias.count <= tokens.count {
                if Array(tokens[i..<(i + alias.count)]) == alias, free(i..<(i + alias.count)) {
                    var dose: String?
                    var end = i + alias.count
                    // "creatine 5 grams" / "5 grams of creatine"
                    if end + 1 < tokens.count, let n = Double(tokens[end]), let u = doseUnit(tokens[end + 1]) {
                        dose = "\(FoodDef.fmt(n)) \(u)"; end += 2
                    } else if i >= 2, let n = Double(tokens[i - 2]), let u = doseUnit(tokens[i - 1]), free((i - 2)..<i) {
                        dose = "\(FoodDef.fmt(n)) \(u)"; mark((i - 2)..<i)
                    } else if i >= 3, tokens[i - 1] == "of", let n = Double(tokens[i - 3]), let u = doseUnit(tokens[i - 2]), free((i - 3)..<i) {
                        dose = "\(FoodDef.fmt(n)) \(u)"; mark((i - 3)..<i)
                    }
                    if !result.supplements.contains(where: { $0.supplement.id == sup.id }) {
                        result.supplements.append(.init(supplement: sup, dose: dose, said: text(i..<end)))
                    }
                    mark(i..<end); i = end
                } else { i += 1 }
            }
        }

        // Sets: [exercise] weight (lb|kg)? (for|x|times|by) reps (reps)?   |   reps reps at weight
        var i = 0
        while i < tokens.count {
            guard !used[i] else { i += 1; continue }
            var weight: Double?? = nil   // .some(nil) = bodyweight
            var j = i
            if tokens[i] == "bodyweight" || tokens[i] == "bw" { weight = .some(nil); j = i + 1 }
            else if let w = Double(tokens[i]) { weight = .some(w); j = i + 1 }
            if let w = weight {
                let unit = j < tokens.count ? WeightUnit.explicit(tokens[j]) : nil
                let w = w.map { (unit ?? weightUnit).toPounds($0) }
                if unit != nil { j += 1 }
                if j + 1 < tokens.count, ["for", "x", "times", "by"].contains(tokens[j]), let reps = Int(tokens[j + 1]), reps > 0, reps <= 50,
                   (w ?? 45) >= 5, !(j + 2 < tokens.count && isFoodWord(tokens[j + 2])) {
                    var end = j + 2
                    if end < tokens.count, ["reps", "rep"].contains(tokens[end]) { end += 1 }
                    // Exercise named just before ("bench 185 for 8") or anywhere else in the sentence.
                    let exercise = exerciseName(in: tokens, before: i) ?? exerciseName(in: tokens, before: tokens.count)
                    result.sets.append(.init(weight: w, reps: reps, exercise: exercise, said: text(i..<end)))
                    mark(i..<end); i = end; continue
                }
            }
            // "8 reps at 185"
            if let reps = Int(tokens[i]), i + 3 < tokens.count, ["reps", "rep"].contains(tokens[i + 1]), ["at", "with", "of"].contains(tokens[i + 2]) {
                let wTok = tokens[i + 3]
                let w: Double?? = wTok == "bodyweight" ? .some(nil) : Double(wTok).map { .some($0) }
                if let w {
                    var end = i + 4
                    let unit = end < tokens.count ? WeightUnit.explicit(tokens[end]) : nil
                    let w = w.map { (unit ?? weightUnit).toPounds($0) }
                    if unit != nil { end += 1 }
                    result.sets.append(.init(weight: w, reps: reps, exercise: exerciseName(in: tokens, before: tokens.count), said: text(i..<end)))
                    mark(i..<end); i = end; continue
                }
            }
            i += 1
        }
        // Exercise words used by sets are not food.
        if !result.sets.isEmpty {
            for (alias, _) in exerciseAliases {
                var k = 0
                while k + alias.count <= tokens.count {
                    if Array(tokens[k..<(k + alias.count)]) == alias { mark(k..<(k + alias.count)); k += alias.count } else { k += 1 }
                }
            }
        }

        // Foods: longest alias first across the whole sentence, then the amount just before it.
        var spans: [(range: Range<Int>, food: FoodDef)] = []
        for (alias, food) in FoodLibrary.aliasIndex {
            var k = 0
            while k + alias.count <= tokens.count {
                let r = k..<(k + alias.count)
                if Array(tokens[r]) == alias, free(r) { spans.append((r, food)); mark(r); k += alias.count } else { k += 1 }
            }
        }
        spans.sort { $0.range.lowerBound < $1.range.lowerBound }
        for span in spans {
            var qty: Double?
            var unit: String?
            var start = span.range.lowerBound
            // Walk back over "of", unit, number, "a/an" (stop at separators and anything already used)
            var k = start - 1
            if k >= 0, tokens[k] == "of", !used[k] { k -= 1 }
            if k >= 0, !used[k], unitWords.contains(tokens[k]) || span.food.units[tokens[k]] != nil { unit = tokens[k]; k -= 1 }
            if k >= 0, !used[k], tokens[k] == "a" || tokens[k] == "an" { qty = 1; start = k }
            else if k >= 0, !used[k], let n = Double(tokens[k]) {
                qty = n; start = k
            } else if unit != nil { start = k + 1 }   // "cup of rice": no number, one unit
            mark(start..<span.range.lowerBound)
            let base = baseQty(food: span.food, qty: qty, unit: unit)
            guard base.isFinite, base > 0, base * span.food.grams <= 10_000 else { continue }
            result.foods.append(.init(food: span.food, qty: base, said: text(start..<span.range.upperBound)))
        }

        // Leftovers: content words nobody claimed (for "I didn't catch a food in that").
        let filler: Set<String> = ["i", "had", "have", "ate", "eat", "just", "the", "my", "for", "and", "with", "plus", "a", "an", "of",
                                   "some", "log", "also", "then", "took", "take", "taking", "drank", "drink", "me", "it", "this",
                                   "morning", "today", "tonight", "night", "at", "in", "on", "was", "is", "are", "am", "did",
                                   "set", "sets", "did", "got", "like", "about", "around", "so", "too", "very", "really", "pretty", "bit",
                                   "little", "feel", "feeling", "felt", "im", "i'm", "that", "to", "after", "before", "workout", "gym"]
        result.leftovers = tokens.indices.filter { !used[$0] && !filler.contains(tokens[$0]) && Double(tokens[$0]) == nil }.map { tokens[$0] }
        return result
    }

    // MARK: Units

    static let unitWords: Set<String> = ["g", "gram", "grams", "oz", "ounce", "ounces", "cup", "cups", "slice", "slices", "scoop", "scoops",
                                         "tbsp", "tablespoon", "tablespoons", "tsp", "teaspoon", "teaspoons", "bottle", "bottles",
                                         "can", "cans", "piece", "pieces", "serving", "servings", "bowl", "bowls", "handful", "handfuls",
                                         "bar", "bars", "lb", "pound", "pounds", "plate", "plates", "fillet", "breast", "breasts", "square", "squares", "pat"]

    static func singular(_ u: String) -> String {
        switch u {
        case "gram", "grams": return "g"
        case "ounce", "ounces": return "oz"
        case "tablespoon", "tablespoons": return "tbsp"
        case "teaspoon", "teaspoons": return "tsp"
        case "pound", "pounds", "lb": return "lb"
        default: return u.hasSuffix("es") && ["dishes", "boxes"].contains(u) ? String(u.dropLast(2)) : (u.hasSuffix("s") && u.count > 3 ? String(u.dropLast()) : u)
        }
    }

    /// Converts a said amount into the food's base unit.
    static func baseQty(food: FoodDef, qty: Double?, unit rawUnit: String?) -> Double {
        let unit = rawUnit.map(singular)
        let baseUnit = singular(food.unit.split(separator: " ").last.map(String.init) ?? food.unit)
        if food.unit == "mL" {
            guard let unit else { return qty.map { $0 <= 10 ? $0 * food.defaultQty : $0 } ?? food.defaultQty }
            // Volume labels have no density. Reject mass/count units instead of treating grams as mL.
            guard ["ml", "millilitre", "milliliter"].contains(unit.lowercased()) else { return .nan }
            return qty ?? 1
        }
        guard let unit else {
            guard let q = qty else { return food.defaultQty }
            // "12 almonds": a count of small pieces of a weighed food.
            if let p = food.piece { let g = q * p; return food.unit == "g" ? g : (g / food.grams * 4).rounded() / 4 }
            // "2 chicken" on a gram-based food means portions, a big number means grams.
            if food.unit == "g" { return q <= 10 ? q * food.defaultQty : q }
            return q
        }
        let q = qty ?? 1
        if unit == baseUnit || unit == singular(food.unit) { return q }
        var grams: Double?
        switch unit {
        case "g": grams = q
        case "oz": grams = q * 28.35
        case "lb": grams = q * 453.6
        default:
            if let g = food.units[unit] ?? food.units[rawUnit ?? ""] { grams = q * g }
        }
        if let grams { return food.unit == "g" ? grams : (grams / food.grams * 4).rounded() / 4 }
        // Unknown unit for this food ("a bowl of oats"): treat as one default portion each.
        return q * food.defaultQty
    }

    static func doseUnit(_ t: String) -> String? {
        switch t {
        case "g", "gram", "grams": return "g"
        case "mg", "milligrams": return "mg"
        case "iu", "ius", "units": return "IU"
        case "tablet", "tablets", "pill", "pills", "capsule", "capsules": return "tablet"
        default: return nil
        }
    }

    static func isFoodWord(_ t: String) -> Bool { FoodLibrary.aliasIndex.contains { $0.alias.first == t } }

    // MARK: Exercises

    static let exerciseAliases: [([String], String)] = {
        let list: [(String, String)] = [
            ("bench press", "Bench Press"), ("bench", "Bench Press"), ("incline bench", "Incline Bench Press"),
            ("incline dumbbell press", "Incline Dumbbell Press"), ("incline press", "Incline Dumbbell Press"), ("incline", "Incline Dumbbell Press"),
            ("squat", "Back Squat"), ("squats", "Back Squat"), ("back squat", "Back Squat"), ("front squat", "Front Squat"),
            ("deadlift", "Deadlift"), ("deadlifts", "Deadlift"), ("rdl", "Romanian Deadlift"), ("rdls", "Romanian Deadlift"), ("romanian deadlift", "Romanian Deadlift"),
            ("row", "Chest-Supported Row"), ("rows", "Chest-Supported Row"), ("cable row", "Seated Cable Row"),
            ("overhead press", "Overhead Press"), ("ohp", "Overhead Press"), ("military press", "Overhead Press"),
            ("pull up", "Pull-up"), ("pull ups", "Pull-up"), ("pullups", "Pull-up"), ("pullup", "Pull-up"), ("chin ups", "Pull-up"),
            ("lat pulldown", "Lat Pulldown"), ("pulldown", "Lat Pulldown"), ("pulldowns", "Lat Pulldown"),
            ("curl", "Dumbbell Curl"), ("curls", "Dumbbell Curl"), ("leg press", "Leg Press"), ("leg curl", "Leg Curl"),
            ("leg extension", "Leg Extension"), ("calf raise", "Calf Raise"), ("calf raises", "Calf Raise"),
            ("lateral raise", "Lateral Raise"), ("lateral raises", "Lateral Raise"), ("pushdown", "Triceps Pushdown"), ("pushdowns", "Triceps Pushdown"),
            ("lunges", "Walking Lunge"), ("lunge", "Walking Lunge"), ("dips", "Dip"),
        ]
        return list.map { ($0.0.split(separator: " ").map(String.init), $0.1) }.sorted { $0.0.count > $1.0.count }
    }()

    static func exerciseName(in tokens: [String], before end: Int) -> String? {
        for (alias, name) in exerciseAliases {
            var k = 0
            while k + alias.count <= min(end, tokens.count) {
                if Array(tokens[k..<(k + alias.count)]) == alias { return name }
                k += 1
            }
        }
        return nil
    }

    // MARK: Feelings

    struct FeelingRule {
        var kind: CheckKind
        var value: Int
        var patterns: [[String]]   // "*" matches any one word
        func match(_ t: [String], _ i: Int) -> Int? {
            for p in patterns where i + p.count <= t.count {
                if zip(p, t[i..<(i + p.count)]).allSatisfy({ $0 == "*" || $0 == $1 }) { return p.count }
            }
            return nil
        }
    }

    static let feelingRules: [FeelingRule] = {
        func r(_ k: CheckKind, _ v: Int, _ ps: [String]) -> FeelingRule { FeelingRule(kind: k, value: v, patterns: ps.map { $0.split(separator: " ").map(String.init) }) }
        return [
            r(.sleep, 1, ["barely slept", "didn't sleep", "did not sleep", "slept terribly", "slept awful", "terrible sleep", "awful sleep", "no sleep"]),
            r(.sleep, 2, ["slept badly", "slept bad", "slept poorly", "slept like crap", "bad sleep", "poor sleep", "rough night", "bad night", "slept horribly", "woke up a lot", "kept waking up"]),
            r(.sleep, 3, ["slept okay", "slept ok", "slept fine", "slept alright", "okay sleep"]),
            r(.sleep, 5, ["slept great", "slept amazing", "great sleep", "slept really well", "best sleep"]),
            r(.sleep, 4, ["slept well", "slept good", "good sleep", "good night", "solid sleep"]),
            r(.soreness, 1, ["really sore", "very sore", "so sore", "super sore", "wrecked"]),
            r(.soreness, 2, ["* are sore", "* is sore", "* sore", "sore", "achy", "aching", "stiff"]),
            r(.energy, 1, ["exhausted", "wiped out", "wiped", "no energy", "drained", "dead tired"]),
            r(.energy, 2, ["energy is low", "energy's low", "energy low", "low energy", "energy is bad", "tired", "sluggish", "low on energy", "energy is down"]),
            r(.energy, 4, ["energy is good", "energy's good", "energy is high", "good energy", "high energy", "energized", "lots of energy"]),
            r(.energy, 5, ["energy is great", "great energy", "feel great", "feeling great", "feel amazing"]),
            r(.stress, 2, ["stressed", "stressed out", "anxious", "overwhelmed", "stressful day", "stressful"]),
            r(.stress, 4, ["relaxed", "calm", "chill day"]),
            r(.mood, 2, ["feeling down", "feel down", "low mood", "bad mood", "sad", "grumpy", "irritable"]),
            r(.mood, 4, ["good mood", "happy", "feeling good", "feel good", "in a good mood"]),
        ]
    }()

    // MARK: Tokenizer and number words

    nonisolated static let ones: [String: Double] = ["zero": 0, "oh": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9]
    nonisolated static let teens: [String: Double] = ["ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
                                          "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    nonisolated static let tens: [String: Double] = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]

    /// Lowercases, splits, and folds number words into digits: "one eighty-five" → "185", "half" → "0.5",
    /// "two and a half" → "2.5", "a couple of" → "2", "185x8" → "185 x 8", "body weight" → "bodyweight".
    nonisolated static func tokenize(_ raw: String) -> [String] {
        var s = raw.lowercased()
        s = s.replacingOccurrences(of: "×", with: " x ")
        s = s.replacingOccurrences(of: "’", with: "'")
        s = s.replacingOccurrences(of: "-", with: " ")
        s = s.replacingOccurrences(of: "body weight", with: "bodyweight")
        s = s.replacingOccurrences(of: "&", with: " and ")
        s = s.replacingOccurrences(of: "%", with: "% ")
        // 185x8, 5g, 200g, 2000iu
        s = s.replacingOccurrences(of: #"(\d)\s*x\s*(\d)"#, with: "$1 x $2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\d)(g|oz|mg|iu|lbs?|kg)\b"#, with: "$1 $2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\d),(\d{3})"#, with: "$1$2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[^a-z0-9.%' ]"#, with: " ", options: .regularExpression)
        let words = s.split(separator: " ").map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }

        var out: [String] = []
        var i = 0
        func isNum(_ w: String) -> Bool { ones[w] != nil || teens[w] != nil || tens[w] != nil || w == "hundred" }
        while i < words.count {
            let w = words[i]
            // a couple (of) → 2
            if w == "couple" { out.append("2"); i += 1; if i < words.count, words[i] == "of" { i += 1 }; if out.count >= 2, out[out.count - 2] == "a" { out.remove(at: out.count - 2) }; continue }
            if w == "dozen" { if let last = out.last, let n = Double(last) { out[out.count - 1] = fmt(n * 12) } else { if out.last == "a" { out.removeLast() }; out.append("12") }; i += 1; continue }
            if w == "half" {
                // "and a half" after a number
                if out.count >= 3, out[out.count - 1] == "a", out[out.count - 2] == "and", let n = Double(out[out.count - 3]) {
                    out.removeLast(3); out.append(fmt(n + 0.5)); i += 1; continue
                }
                if out.last == "a" { out.removeLast() }
                out.append("0.5"); i += 1
                if i < words.count, words[i] == "of" { i += 1 }
                if i < words.count, words[i] == "a" || words[i] == "an" { i += 1 }
                continue
            }
            if w == "quarter" { if out.last == "a" { out.removeLast() }; out.append("0.25"); i += 1; if i < words.count, words[i] == "of" { i += 1 }; continue }
            guard isNum(w) else { out.append(w); i += 1; continue }
            // Collect a run of number words
            var run: [String] = []
            while i < words.count, isNum(words[i]) || (words[i] == "and" && !run.isEmpty && i + 1 < words.count && isNum(words[i + 1]) && run.contains("hundred")) {
                if words[i] != "and" { run.append(words[i]) }
                i += 1
            }
            out.append(contentsOf: foldNumbers(run).map(fmt))
        }
        return out
    }

    /// Folds a run of number words into one or more numbers.
    nonisolated static func foldNumbers(_ run: [String]) -> [Double] {
        var nums: [Double] = []
        var k = 0
        while k < run.count {
            let w = run[k]
            if let o = ones[w] {
                // "one hundred (and) eighty five"
                if k + 1 < run.count, run[k + 1] == "hundred" {
                    var v = o * 100; k += 2
                    if k < run.count, let t = tens[run[k]] { v += t; k += 1; if k < run.count, let o2 = ones[run[k]], o2 > 0 { v += o2; k += 1 } }
                    else if k < run.count, let t = teens[run[k]] { v += t; k += 1 }
                    else if k < run.count, let o2 = ones[run[k]] { v += o2; k += 1 }
                    nums.append(v); continue
                }
                // "one eighty five" → 185, "two twenty five" → 225, "one fifteen" → 115, "one oh five" → 105
                if o > 0, k + 1 < run.count, let t = tens[run[k + 1]] {
                    var v = o * 100 + t; k += 2
                    if k < run.count, let o2 = ones[run[k]], o2 > 0 { v += o2; k += 1 }
                    nums.append(v); continue
                }
                if o > 0, k + 1 < run.count, let t = teens[run[k + 1]] { nums.append(o * 100 + t); k += 2; continue }
                if o > 0, k + 2 < run.count, run[k + 1] == "oh", let o2 = ones[run[k + 2]] { nums.append(o * 100 + o2); k += 3; continue }
                nums.append(o); k += 1; continue
            }
            if let t = teens[w] { nums.append(t); k += 1; continue }
            if let t = tens[w] {
                var v = t; k += 1
                if k < run.count, let o = ones[run[k]], o > 0 { v += o; k += 1 }
                nums.append(v); continue
            }
            if w == "hundred" { nums.append(100); k += 1; continue }
            k += 1
        }
        return nums
    }

    nonisolated static func fmt(_ d: Double) -> String { Int(exactly: d).map(String.init) ?? String(d) }
}
