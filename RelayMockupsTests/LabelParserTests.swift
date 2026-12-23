import Foundation
import Testing
@testable import RelayMockups

struct LabelParserTests {
    @Test func canadianBilingualCereal() {
        let r = NutritionLabelParser.parse(["Nutrition Facts / Valeur nutritive", "Per 2/3 cup (55 g)",
            "Calories 210", "Fat / Lipides 2 g 3 %", "Saturated / saturés 0.5 g 3 %",
            "Carbohydrate / Glucides 44 g", "Fibre / Fibres 5 g 18 %", "Sugars / Sucres 8 g 8 %",
            "Protein / Protéines 5 g", "Sodium 180 mg 8 %"])
        #expect(r.servingSize == LabelField(value: 55, confident: true))
        #expect(r.servingText == "Per 2/3 cup (55 g)")
        #expect(r.calories.value == 210 && r.fat.value == 2 && r.protein.confident)
        #expect(r.carbohydrate.value == 44 && r.fibre.value == 5 && r.sodium.value == 180)
        #expect(r.sugars.value == 8 && r.saturatedFat.value == 0.5)
    }
    @Test func proteinBar() {
        let r = NutritionLabelParser.parse(["Serving size 1 bar (40g)", "Calories 160", "Total Fat 6g",
            "Saturated Fat 2g", "Total Carbohydrate 15g", "Total Sugars 2g", "Includes 1g Added Sugars 2%", "Protein 12g"])
        #expect(r.servingSize.value == 40 && r.servingUnit == "g")
        #expect(r.fat.value == 6 && r.protein.value == 12 && r.sugars.value == 2)
        #expect(r.protein.confident && r.carbohydrate.confident)
    }
    @Test func greekYogurtUsesGrams() {
        let r = NutritionLabelParser.parse(["Per 3/4 cup (175 g)", "Calories 100", "Fat / Lipides 0 g",
            "Carbohydrate / Glucides 7 g", "Sugars / Sucres 6 g", "Protein / Protéines 18 g", "Sodium 65 mg"])
        #expect(r.servingSize.value == 175 && r.servingUnit == "g")
        #expect(r.fat == LabelField(value: 0, confident: true))
        #expect(r.protein.value == 18 && r.protein.confident)
    }
    @Test func usChipsSplitCalories() {
        let r = NutritionLabelParser.parse(["Serving size 1 oz (28g)", "Amount per serving", "Calories", "160",
            "% Daily Value*", "Total Fat 10g 13%", "Saturated Fat 1.5g 8%", "Total Carbohydrate 15g 5%", "Protein 2g"])
        #expect(r.calories == LabelField(value: 160, confident: true))
        #expect(r.fat.value == 10 && r.carbohydrate.value == 15 && r.protein.value == 2)
    }
    @Test func frenchFirstLiquid() {
        let r = NutritionLabelParser.parse(["Valeur nutritive", "Pour 1 tasse (250 mL)", "Calories 130",
            "Lipides / Fat 4,5 g 6 %", "saturés / Saturated 3 g 15 %", "Glucides / Carbohydrate 12 g",
            "Fibres / Fibre 0 g", "Sucres / Sugars 12 g", "Protéines / Protein 9 g", "Sodium 125 mg 5 %"])
        #expect(r.servingSize.value == 250 && r.servingUnit == "mL")
        #expect(r.fat == LabelField(value: 4.5, confident: true))
        #expect(r.protein.value == 9 && r.carbohydrate.value == 12 && r.saturatedFat.value == 3)
    }
    @Test func noisyOCRRequiresConfirmation() {
        let r = NutritionLabelParser.parse(["Serving size 1 bar (4Og)", "Calories 16O", "Total Fat 6g 8%",
            "Carbohydrate 2Og 7%", "Protein 8g", "Sodium 1OOmg"])
        #expect(r.servingSize.value == 40 && !r.servingSize.confident)
        #expect(r.calories.value == 160 && !r.calories.confident)
        #expect(r.carbohydrate.value == 20 && !r.carbohydrate.confident)
        #expect(r.sodium.value == 100 && !r.sodium.confident)
    }
    @Test func missingProteinIsNotZeroOrBorrowed() {
        let r = NutritionLabelParser.parse(["Per 1/2 cup (40 g)", "Calories 140", "Fat / Lipides 8 g",
            "Carbohydrate / Glucides 17 g", "Protein / Protéines", "Sodium 90 mg"])
        #expect(r.protein.value == nil && !r.protein.confident)
        #expect(r.sodium.value == 90)
    }
    @Test func dailyValuesBeforeAndAfterAmountsAreIgnored() {
        let r = NutritionLabelParser.parse(["Per 1 serving (50 g)", "Calories 230", "12% Total Fat 8g 12%",
            "13% Total Carbohydrate 37g", "Protein 3g 6%", "Sodium 200mg 9%"])
        #expect(r.fat == LabelField(value: 8, confident: true))
        #expect(r.carbohydrate.value == 37 && r.protein.value == 3 && r.sodium.value == 200)
    }
    @Test func conflictingColumnsAndCalorieMismatchNeedReview() {
        let r = NutritionLabelParser.parse(["Per serving (40g)", "Calories 50", "Fat 8g 16g", "Carbohydrate 37g", "Protein 3g"])
        #expect(!r.fat.confident && !r.carbohydrate.confident && !r.protein.confident)
        #expect(r.fat.value == 8)
    }
    @Test func noNutritionAndDuplicateConflicts() {
        let empty = NutritionLabelParser.parse(["Best before October 2027", "Net weight 400 g"])
        #expect(empty.servingSize.value == nil && empty.calories.value == nil && empty.protein.value == nil)
        let conflict = NutritionLabelParser.parse(["Protein 3g", "Protéines 8g"])
        #expect(conflict.protein.value == 3 && !conflict.protein.confident)
    }
    @Test func splitServingAndNutrientRows() {
        let r = NutritionLabelParser.parse(["Serving size 1 bar", "(40 g)", "Calories 140", "Total Fat", "6g 8%", "Total Carbohydrate 16g", "Protein 5g"])
        #expect(r.servingSize.value == 40 && r.fat.value == 6 && r.fat.confident)
        #expect(r.protein.value == 5 && r.protein.confident)
    }
    @Test func lessThanAndUnusualColumnsStayUncertain() {
        let r = NutritionLabelParser.parse(["Protein <1g", "Calories 100 200", "Fat unreadable", "Sodium 15%"])
        #expect(r.protein.value == 1 && !r.protein.confident)
        #expect(r.calories.value == 100 && !r.calories.confident)
        #expect(r.fat.value == nil && r.sodium.value == nil)
    }

    @Test func caloriesSharingTheDailyValueHeaderLine() {
        let r = NutritionLabelParser.parse(["Per 2/3 cup (55 g)", "Calories 220 % Daily Value*", "Fat / Lipides 4 g 5%",
                                            "Carbohydrate / Glucides 40 g", "Protein / Protéines 7 g"])
        #expect(r.calories.value == 220 && r.calories.confident)
    }
}

@MainActor
struct LabelFrontTests {
    @Test func phoneNameSkipsSizesAndClaims() {
        #expect(LabelFrontReader.phoneName(["NEW!", "HONEY NUT CHEERIOS", "430 g", "Whole grain oats"]) == "Honey Nut Cheerios")
        #expect(LabelFrontReader.phoneName(["355 mL", "12"]) == nil)
    }

    @Test func onlyMeaningfulDifferencesAreFlagged() {
        var draft = LabelDraft(LabelReading())
        draft.values = [.serving: "55", .kcal: "220", .protein: "7", .carbs: "40", .fat: "4"]
        let d = LabelFrontReader.disagreements(["serving": 55, "kcal": 223, "protein_g": 9, "carbs_g": 40, "fat_g": 4.5], draft: draft)
        #expect(d == [.protein: 9])   // kcal within 5, fat within 1 (label rounding)
    }
}
