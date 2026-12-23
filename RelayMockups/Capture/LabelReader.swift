import Foundation
#if canImport(UIKit)
import UIKit
import Vision

nonisolated enum LabelOCR {
    @MainActor static func recognize(_ image: UIImage) async throws -> [String] {
        // Render upright once; only immutable bytes cross into the Vision worker.
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let scale = min(1, 2400 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = upright.pngData() else { throw LabelOCRError.unreadable }
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US", "fr-CA"]
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(data: data).perform([request])
            let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            // Vision can split the nutrient, amount and %DV into separate observations on the same row.
            var rows: [[VNRecognizedTextObservation]] = []
            for observation in observations {
                if let last = rows.last, let anchor = last.first,
                   abs(anchor.boundingBox.midY - observation.boundingBox.midY) < min(anchor.boundingBox.height, observation.boundingBox.height) * 0.45 {
                    rows[rows.count - 1].append(observation)
                } else { rows.append([observation]) }
            }
            return rows.map { row in
                row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                    .compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            }
        }.value
    }
}

nonisolated enum LabelOCRError: LocalizedError {
    case unreadable
    var errorDescription: String? { "The photo couldn't be read. Try a clearer photo of the nutrition label." }
}
#endif

nonisolated struct LabelField: Equatable, Sendable {
    var value: Double? = nil
    var confident = false
}

nonisolated struct LabelReading: Sendable {
    var servingText: String?
    var servingSize = LabelField()
    var servingUnit: String?
    var calories = LabelField()
    var fat = LabelField()
    var saturatedFat = LabelField()
    var carbohydrate = LabelField()
    var fibre = LabelField()
    var sugars = LabelField()
    var protein = LabelField()
    var sodium = LabelField()
}

nonisolated enum NutritionLabelParser {
    private static let number = #"[0-9Oo]+(?:[.,][0-9Oo]+)?"#
    private static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : ns.substring(with: match.range(at: $0)) }
        }
    }
    private static func numeric(_ text: String) -> Double? {
        let n = Double(text.lowercased().replacingOccurrences(of: "o", with: "0").replacingOccurrences(of: ",", with: "."))
        return n.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }
    private static func field(_ candidates: [String], ambiguous: Bool = false) -> LabelField {
        guard let first = candidates.first, let value = numeric(first) else { return LabelField() }
        let values = candidates.compactMap(numeric)
        return LabelField(value: value, confident: !ambiguous && Set(values).count == 1 && !candidates.contains { $0.lowercased().contains("o") })
    }
    private static func stripDV(_ text: String) -> String {
        // "% Daily Value" / "% valeur quotidienne" headers often share the Calories line ("Calories 220 % Daily
        // Value*"): drop the header words first so "220" isn't mistaken for a percentage.
        text.replacingOccurrences(of: #"%\s*(daily value|dv|valeur quotidienne|vq)\b\*?"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: number + #"\s*%"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    static func parse(_ lines: [String]) -> LabelReading {
        let originalLines = lines
        let lines = lines.map { $0.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")).lowercased() }
        var reading = LabelReading()
        var values: [String: [String]] = [:]
        var uncertain = Set<String>()
        var servingValues: [String] = []
        var servingUnits: [String] = []
        let rules: [(String, String)] = [
            ("saturatedFat", #"\b(saturated|saturates|satures|sature)\b"#),
            ("fat", #"\b(fat|lipides|matieres grasses)\b"#),
            ("carbohydrate", #"\b(carbohydrates?|glucides)\b"#),
            ("fibre", #"\b(fibres?|fibers?)\b"#),
            ("sugars", #"\b(sugars?|sucres)\b"#),
            ("protein", #"\b(proteins?|proteines?)\b"#),
            ("sodium", #"\bsodium\b"#),
            ("calories", #"\bcalories\b"#)
        ]
        for (index, line) in lines.enumerated() {
            if !matches(#"^\s*(per\b|pour\b|serving size\b|portion\b)"#, line).isEmpty {
                let next = index + 1 < lines.count ? lines[index + 1] : ""
                let servingLine = line + (matches(#"^\s*\(?\s*"# + number + #"\s*(g|ml)\b"#, next).isEmpty ? "" : " " + next)
                let sizes = matches(#"("# + number + #")\s*(ml|g)\b"#, servingLine)
                if !sizes.isEmpty {
                    if reading.servingText == nil { reading.servingText = originalLines[index] }   // English line first
                    servingValues.append(contentsOf: sizes.map { $0[1] })
                    servingUnits.append(contentsOf: sizes.map { $0[2] == "ml" ? "mL" : "g" })
                }
            }
            // A trans/unsaturated-fat row must never overwrite total fat; added sugars aren't total sugars.
            if !matches(#"\b(trans|unsaturated|polyunsaturated|monounsaturated|added|ajoutes)\b"#, line).isEmpty,
               matches(#"\b(saturated|satures)\b"#, line).isEmpty { continue }
            guard let (key, _) = rules.first(where: { !matches($0.1, line).isEmpty }) else { continue }
            var text = stripDV(line)
            var candidates: [String]
            if key == "calories" {
                text = text.components(separatedBy: "calories").dropFirst().joined(separator: " ")
                candidates = matches(#"(?<![a-z0-9])("# + number + #")(?![a-z0-9])"#, text).map { $0[1] }
            } else {
                let unit = key == "sodium" ? "mg" : "g"
                candidates = matches(#"(?<![a-z0-9])("# + number + #")\s*"# + unit + #"\b"#, text).map { $0[1] }
            }
            if candidates.isEmpty, index + 1 < lines.count {
                // Only a standalone numeric continuation. Never borrow a neighbouring nutrient's amount.
                let next = stripDV(lines[index + 1]).trimmingCharacters(in: .whitespaces)
                let unit = key == "calories" ? "(?:kcal)?" : (key == "sodium" ? "mg" : "g")
                candidates = matches(#"^\s*("# + number + #")\s*"# + unit + #"\s*$"#, next).map { $0[1] }
            }
            if candidates.count > 1 || text.contains("<") || text.contains("moins") { uncertain.insert(key) }
            values[key, default: []].append(contentsOf: candidates)
        }
        reading.servingSize = field(servingValues, ambiguous: Set(servingUnits).count > 1)
        reading.servingUnit = servingUnits.first
        if reading.servingSize.value == 0 { reading.servingSize = LabelField() }
        func nutrient(_ key: String) -> LabelField { field(values[key] ?? [], ambiguous: uncertain.contains(key)) }
        reading.calories = nutrient("calories"); reading.fat = nutrient("fat")
        reading.saturatedFat = nutrient("saturatedFat"); reading.carbohydrate = nutrient("carbohydrate")
        reading.fibre = nutrient("fibre"); reading.sugars = nutrient("sugars")
        reading.protein = nutrient("protein"); reading.sodium = nutrient("sodium")
        if let p = reading.protein.value, let c = reading.carbohydrate.value, let f = reading.fat.value, let kcal = reading.calories.value,
           abs(4 * p + 4 * c + 9 * f - kcal) > max(25, 0.2 * kcal) {
            reading.protein.confident = false; reading.carbohydrate.confident = false; reading.fat.confident = false
        }
        return reading
    }
}
