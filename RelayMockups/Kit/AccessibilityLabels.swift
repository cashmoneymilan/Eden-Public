import Foundation

enum EdenAccessibilityLabels {
    static func measurement(_ value: Double, unit: String) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...2)))
        return unit.isEmpty ? number : "\(number) \(unit)"
    }

    static func chart(_ title: String, latest: Double?, unit: String, partial: Bool = false) -> String {
        guard let latest else { return "\(title). No data." }
        let value = measurement(latest, unit: unit)
        return "\(title). Latest: \(value)\(partial ? " so far" : "")."
    }

    static func groceryQuantity(_ quantity: String?, checked: Bool) -> String {
        let status = checked ? "Bought" : "To buy"
        guard let quantity, !quantity.isEmpty else { return status }
        return "\(quantity), \(status)"
    }
}
