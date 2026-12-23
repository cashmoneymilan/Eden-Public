import Foundation

/// Offline receipt/order text only. Quantities on following lines belong to the previous item.
nonisolated enum ReceiptLineParser {
    static func items(lines: [String]) -> [PantryCandidate] {
        var items: [PantryCandidate] = []
        var preceding: Int?
        for raw in lines {
            var line = replace(raw, #"\s+"#, " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if let weight = captures(line, #"^(\d+(?:[.,]\d+)?)\s*(kg|g|lb|lbs|oz)\s*@\s*\$?\d"#) {
                if let preceding {
                    items[preceding].quantity = number(weight[0]); items[preceding].unit = unit(weight[1])
                }
                continue
            }
            if let count = captures(line, #"^(\d+(?:\.\d+)?)\s*@\s*\$?\d+(?:\.\d{2})?(?:\s+\$?\d+\.\d{2})?(?:\s+[A-Z])?$"#) {
                // A count replaces a weight read earlier for the same item ("2 @ 3.49" means two of them).
                if let preceding { items[preceding].quantity = number(count[0]); items[preceding].unit = nil }
                continue
            }
            if isNoise(line) { preceding = nil; continue }
            // A separate price column is not a name, but must not detach a following weight.
            if matches(line, #"^[\d\s$.,%*#:/+()\-]+(?:\s*[HFAB])?$"#) { continue }
            line = replace(line, #"(?<!@)\s+\$?\d+[.,]\d{2}(?:\s*[A-Z*])?\s*$"#, "")
            line = replace(line, #"^#?\d{4,}\s+"#, "")
            var quantity: Double?
            var itemUnit: String?
            if let count = captures(line, #"^(\d+(?:\.\d+)?)\s*[x×]\s+(.+)$"#) {
                quantity = number(count[0]); line = count[1]
            } else if let count = captures(line, #"^(\d+(?:\.\d+)?)\s*@\s*\$?\d+\.\d{2}\s+(.+)$"#) {
                quantity = number(count[0]); line = count[1]
            }
            if let count = captures(line, #"^(.+?)\s+(\d+(?:\.\d+)?)\s*@\s*\$?\d+\.\d{2}$"#) {
                line = count[0]; quantity = number(count[1])
            }
            if let amount = captures(line, #"^(.+?),\s*(\d+(?:[.,]\d+)?)\s*(kg|g|lb|lbs|oz|ml|l|each|ct|pack|packs)$"#) {
                line = amount[0]; quantity = number(amount[1]); itemUnit = unit(amount[2])
            }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !isNoise(line), matches(line, #"[\p{L}]{2}"#), line.count <= 150 else { preceding = nil; continue }
            items.append(PantryCandidate(name: line.capitalized, quantity: quantity, unit: itemUnit))
            preceding = items.count - 1
        }
        // Sum repeat purchases only when the units agree; never add kilograms to item counts.
        var merged: [PantryCandidate] = []
        var positions: [String: Int] = [:]
        for item in items {
            let key = item.name.lowercased() + "|" + (item.unit ?? "each").lowercased()
            if let index = positions[key] {
                let sum = (merged[index].quantity ?? 1) + (item.quantity ?? 1)
                if sum.isFinite { merged[index].quantity = sum }
            } else {
                positions[key] = merged.count; merged.append(item)
            }
        }
        return Array(merged.prefix(60))
    }

    private static func isNoise(_ text: String) -> Bool {
        let patterns = [
            #"^(?:.*\bno\s*frills|loblaws?|real canadian superstore|superstore|walmart|costco|sobeys|metro|freshco|food basics|whole foods|instacart)\b"#,
            #"^(?:sub\s*total|total|tax|hst|gst|pst|qst|tip|gratuity|fees?|service fee|delivery fee|bag fee|payment|paid|debit|credit|visa|mastercard|amex|cash|change|balance|savings|you saved|discount|coupon|loyalty|points|pc optimum|optimum|rewards)\b"#,
            #"^(?:receipt|order|delivered|delivery|pickup|thank you|thanks for|welcome|store|terminal|register|cashier|operator|transaction|trans\b|auth\b|approval|approved|interac|card|account|member|customer|tel\b|phone|date|time|items? sold|item count|sold items|number of items|replacements?|refund|reorder|view receipt|your items|your order|items ordered|shopper|shopped by)\b"#,
            #"\b(?:https?://|www\.)|\b[\w.-]+\.(?:com|ca|net|org)\b"#,
            #"^\d+\s+.*\b(?:st|street|rd|road|ave|avenue|blvd|drive|dr|way|highway|hwy)\b"#,
            #"\b[A-Z]\d[A-Z]\s?\d[A-Z]\d\b"#,
            #"^.*\b(?:ON|QC|BC|AB|MB|NB|NS|NL|PE|SK),?\s*$"#,
            #"\b\d{1,4}[-/]\d{1,2}[-/]\d{2,4}\b|\b\d{1,2}:\d{2}\b"#,
            #"^(?:mon|tue|wed|thu|fri|sat|sun|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[ ,]+\d"#,
            #"^\+?1?\s*\(?\d{3}\)?[ .-]\d{3}[ .-]\d{4}$"#,
            #"^items?\s*(?:\(\d+\)|\d+)?$"#,
            #"^\d+\s+items?\b|^[*x•\s-]{4,}\d*\s*$"#
        ]
        return patterns.contains { matches(text, $0) }
    }

    private static func unit(_ text: String) -> String {
        switch text.lowercased() { case "lbs": return "lb"; case "ct": return "each"; default: return text.lowercased() }
    }
    private static func number(_ text: String) -> Double? {
        guard let n = Double(text.replacingOccurrences(of: ",", with: ".")), n.isFinite, n > 0 else { return nil }
        return n
    }
    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    private static func replace(_ text: String, _ pattern: String, _ replacement: String) -> String {
        text.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
    }
    private static func captures(_ text: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}
