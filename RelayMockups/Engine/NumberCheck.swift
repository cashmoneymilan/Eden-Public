import Foundation

/// Flags figures in an answer that can't be traced to what the tools returned (like Delphi's number check).
/// Advisory only: a flagged figure might be simple arithmetic on real data; it's shown so the user can judge.
nonisolated enum NumberCheck {
    /// Numbers in `text` not found in `evidence`. Small counts (0–12), years and clock times are ignored.
    static func untraced(in text: String, evidence: [String]) -> [String] {
        let pool = evidence.joined(separator: "\n")
        let poolNumbers = numbers(in: pool).map(\.value)
        var out: [String] = []
        // Durations like "7h 24m" are checked whole (as text, or as hours within a minute).
        var rest = text
        if let re = try? NSRegularExpression(pattern: #"(\d+)\s?h\s?(\d{1,2})\s?m\b"#) {
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
                let lit = ns.substring(with: m.range)
                let h = Double(ns.substring(with: m.range(at: 1))) ?? 0, mi = Double(ns.substring(with: m.range(at: 2))) ?? 0
                let hours = h + mi / 60
                let canon = "\(Int(h))h \(String(format: "%02d", Int(mi)))m"
                if !(containsToken(pool, lit) || containsToken(pool, canon) || poolNumbers.contains { abs($0 - hours) < 0.017 }) {
                    if !out.contains(lit) { out.append(lit) }
                }
                rest = (rest as NSString).replacingCharacters(in: m.range, with: " ")
            }
        }
        let found = numbers(in: rest)
        for n in found {
            if n.isTime || n.isOrdinalCount { continue }
            if n.value == n.value.rounded(), abs(n.value) <= 12 { continue }
            if n.value >= 1900 && n.value <= 2100 && n.value == n.value.rounded() { continue }
            if containsToken(pool, n.literal) { continue }
            if poolNumbers.contains(where: { matches(n.value, $0, decimals: n.decimals) }) { continue }
            if !out.contains(n.literal) { out.append(n.literal) }
        }
        return out
    }

    /// `literal` appears in `pool` as a whole number (not inside "1990" or "0.99").
    static func containsToken(_ pool: String, _ literal: String) -> Bool {
        let p = #"(?<![\d.,])"# + NSRegularExpression.escapedPattern(for: literal) + #"(?![\d]|[.,]\d)"#
        return pool.range(of: p, options: .regularExpression) != nil
    }

    struct Found: Equatable {
        var literal: String
        var value: Double
        var decimals: Int
        var isTime = false
        var isOrdinalCount = false
    }

    /// Numbers with optional thousands separators and decimals. "7h 24m" yields 7 and 24 as hour/minute parts,
    /// which are checked against evidence like any other number (the evidence carries the same "7h 24m" text).
    static func numbers(in s: String) -> [Found] {
        let pattern = #"(?<![\w.])(\d{1,3}(?:,\d{3})+|\d+)(\.\d+)?(?![\d])"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let lit = ns.substring(with: m.range)
            let clean = lit.replacingOccurrences(of: ",", with: "")
            guard let v = Double(clean) else { return nil }
            let decimals = m.range(at: 2).location == NSNotFound ? 0 : m.range(at: 2).length - 1
            let after = m.range.location + m.range.length
            let before = m.range.location
            let next = after < ns.length ? ns.substring(with: NSRange(location: after, length: 1)) : ""
            let prev = before > 0 ? ns.substring(with: NSRange(location: before - 1, length: 1)) : ""
            let isTime = next == ":" || prev == ":"
            return Found(literal: lit, value: v, decimals: decimals, isTime: isTime)
        }
    }

    /// Same number at the precision the answer used (178.4 matches 178.43; 1,850 matches 1849.6).
    static func matches(_ said: Double, _ known: Double, decimals: Int) -> Bool {
        let scale = pow(10, Double(decimals))
        if (known * scale).rounded() / scale == said { return true }
        if decimals == 0 && abs(known - said) <= 0.5 { return true }
        // A percent or rounded figure within 1% (e.g. "about 1,850").
        return abs(said) >= 100 && abs(known - said) / abs(said) < 0.01
    }
}
