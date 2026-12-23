import Foundation
import Testing
@testable import RelayMockups

struct AccessibilityLabelTests {
    @Test func measurementDropsTrailingZerosAndKeepsUnit() {
        #expect(EdenAccessibilityLabels.measurement(207.40, unit: "lb") == "207.4 lb")
        #expect(EdenAccessibilityLabels.measurement(3, unit: "") == "3")
    }

    @Test func chartSummaryHandlesEmptyAndPartialDays() {
        #expect(EdenAccessibilityLabels.chart("Weight", latest: nil, unit: "lb") == "Weight. No data.")
        #expect(EdenAccessibilityLabels.chart("Protein", latest: 120, unit: "g", partial: true) == "Protein. Latest: 120 g so far.")
    }

    @Test func groceryRowReadsQuantityThenStatus() {
        #expect(EdenAccessibilityLabels.groceryQuantity("2 × 355 mL", checked: false) == "2 × 355 mL, To buy")
        #expect(EdenAccessibilityLabels.groceryQuantity(nil, checked: true) == "Bought")
    }
}
