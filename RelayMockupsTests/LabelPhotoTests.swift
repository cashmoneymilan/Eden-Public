import Testing
import UIKit
@testable import RelayMockups

/// The real on-phone reader (Vision OCR + parser) against rendered label images, not just text fixtures.
@MainActor
struct LabelPhotoTests {
    private final class Token {}
    private func image(_ name: String) throws -> UIImage {
        let url = try #require(Bundle(for: Token.self).url(forResource: name, withExtension: "png"))
        return try #require(UIImage(contentsOfFile: url.path))
    }

    @Test func readsACanadianBilingualLabel() async throws {
        let lines = try await LabelOCR.recognize(try image("label-ca-cereal"))
        let r = NutritionLabelParser.parse(lines)
        #expect(r.calories.value == 220, "OCR lines: \(lines)")
        #expect(r.fat.value == 4)
        #expect(r.carbohydrate.value == 40)
        #expect(r.protein.value == 7)
        #expect(r.servingSize.value == 55 && r.servingUnit == "g")
    }

    @Test func readsAUSLabel() async throws {
        let lines = try await LabelOCR.recognize(try image("label-us-bar"))
        let r = NutritionLabelParser.parse(lines)
        #expect(r.calories.value == 190)
        #expect(r.fat.value == 7)
        #expect(r.carbohydrate.value == 22)
        #expect(r.protein.value == 12)
        #expect(r.servingSize.value == 40 && r.servingUnit == "g")
    }
}
