import Foundation

/// Model and API weights are always pounds. Convert only at input and presentation boundaries.
nonisolated enum WeightUnit: String, Codable, CaseIterable, Sendable {
    case lb, kg

    var symbol: String { rawValue }
    var name: String { self == .kg ? "kilograms" : "pounds" }
    static func defaultUnit(for locale: Locale = .current) -> WeightUnit {
        locale.measurementSystem == .metric ? .kg : .lb
    }
    func value(_ lb: Double) -> Double { self == .kg ? lb * WeightConversion.kilogramsPerPound : lb }
    func toPounds(_ entered: Double) -> Double { self == .kg ? entered / WeightConversion.kilogramsPerPound : entered }
    func number(_ lb: Double, digits: Int = 1) -> String { String(format: "%.*f", digits, value(lb)) }
    func show(_ lb: Double, digits: Int = 1) -> String { "\(number(lb, digits: digits)) \(symbol)" }
    func load(_ lb: Double?) -> String {
        guard let lb else { return "BW" }
        let n = (value(lb) * 10).rounded() / 10
        return String(format: n.rounded() == n ? "%.0f" : "%.1f", n)
    }
    func delta(_ lb: Double) -> String { String(format: "%+.1f", value(lb)).replacingOccurrences(of: "-", with: "−") }
    /// Plate increments in the selected display unit.
    func plateStep(isLower: Bool) -> Double { self == .kg ? (isLower ? 5 : 2.5) : (isLower ? 10 : 5) }
    /// Takes pounds and returns a plate-loadable suggestion in pounds.
    func round(forBarbell lb: Double) -> Double {
        let step = self == .kg ? 2.5 : 5.0
        return toPounds((value(lb) / step).rounded() * step)
    }
    static func explicit(_ text: String) -> WeightUnit? {
        switch text.lowercased() {
        case "lb", "lbs", "pound", "pounds": .lb
        case "kg", "kgs", "kilo", "kilos", "kilogram", "kilograms": .kg
        default: nil
        }
    }
    /// Bare numbers use the person's preference; an explicit suffix always wins.
    func parse(_ text: String) -> Double? {
        let parts = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let number = parts.prefix { $0.isNumber || $0 == "." || $0 == "-" || $0 == "+" }
        let suffix = parts.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        guard let entered = Double(number), entered.isFinite, entered >= 0,
              suffix.isEmpty || Self.explicit(suffix) != nil else { return nil }
        let pounds = (Self.explicit(suffix) ?? self).toPounds(entered)
        return pounds.isFinite ? pounds : nil
    }
}
