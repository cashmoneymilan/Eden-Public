import Foundation

/// Everyday names for a supplement product, so "magnesium", "mag", "vitamin d" or "b12" find
/// "Webber Naturals magnesium bisglycinate", "Webber Naturals D3 softgel" and "Webber Naturals B12 gummy".
/// The matcher looks for whole-word aliases, so each alias is a word or short phrase someone would say.
nonisolated enum SupplementNames {
    /// Ingredient words worth matching on their own, with their spoken variants.
    static let ingredients: [String: [String]] = [
        "magnesium": ["magnesium", "mag"],
        "melatonin": ["melatonin"],
        "creatine": ["creatine"],
        "b12": ["b12", "vitamin b12", "b 12", "vitamin b 12", "cobalamin"],
        "d3": ["d3", "vitamin d", "vitamin d3", "d 3"],
        "zinc": ["zinc"], "iron": ["iron"], "omega": ["omega 3", "omega", "fish oil"],
        "fish oil": ["fish oil", "omega 3"], "vitamin c": ["vitamin c"], "ashwagandha": ["ashwagandha"],
        "collagen": ["collagen"], "electrolytes": ["electrolytes", "electrolyte"], "probiotic": ["probiotic", "probiotics"],
        "psyllium": ["psyllium", "fibre", "fiber"], "caffeine": ["caffeine"], "multivitamin": ["multivitamin", "multi"],
        "glycine": ["glycine"], "potassium": ["potassium"], "calcium": ["calcium"], "turmeric": ["turmeric"],
    ]

    /// A short everyday name for small spaces (widgets): "Webber Naturals B12 gummy" → "B12", else the name as is.
    static func short(_ name: String) -> String {
        let lower = name.lowercased()
        let words = Set(lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        let keys = ingredients.keys.sorted()
        if let key = keys.first(where: { $0.contains(" ") ? lower.contains($0) : words.contains($0) }) {
            if key == "b12" || key == "d3" { return key.uppercased() }
            return key.prefix(1).uppercased() + key.dropFirst()
        }
        return name
    }

    static func aliases(name: String, code: String) -> [String] {
        let lower = name.lowercased()
        let words = Set(lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        var out = [lower]
        for (key, spoken) in ingredients where key.contains(" ") ? lower.contains(key) : words.contains(key) {
            out += spoken
        }
        let shortCode = code.lowercased()
        if shortCode.count >= 2, shortCode.count <= 6, shortCode.allSatisfy({ $0.isLetter || $0.isNumber }) { out.append(shortCode) }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}
