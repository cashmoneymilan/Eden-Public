import Foundation
import Testing
@testable import RelayMockups

struct FoodIconTests {
    @Test func commonFoodsGetTheirPicture() {
        #expect(FoodIcon.emoji(for: "Eggs, large") == "🥚")
        #expect(FoodIcon.emoji(for: "Egg whites") == "🥚")
        #expect(FoodIcon.emoji(for: "Protein Shake") == "🥤")
        #expect(FoodIcon.emoji(for: "Sparkling Ice Noix de Coco et Ananas") == "🥤")
        #expect(FoodIcon.emoji(for: "Mountain Dew Zero Sugar") == "🥤")
        #expect(FoodIcon.emoji(for: "Chocolate milk") == "🥛")
        #expect(FoodIcon.emoji(for: "Whey protein") == "🥤")
        #expect(FoodIcon.emoji(for: "Chicken breast, cooked") == "🍗")
        #expect(FoodIcon.emoji(for: "Banana") == "🍌")
        #expect(FoodIcon.emoji(for: "Greek yogurt") == "🥣")
        #expect(FoodIcon.emoji(for: "Something unusual") == "🍽️")
        // Whole words only: "barbecue" isn't a bar, "pineapple" isn't an apple.
        #expect(FoodIcon.emoji(for: "Barbecue sauce") == "🍽️")
        #expect(FoodIcon.emoji(for: "Pineapple chunks") == "🍍")
    }
}

@MainActor
struct TopOfTodayTests {
    @Test func hiddenCardsStayHiddenAcrossMorningAndEveningUntilShown() {
        let store = LNRecipeStore(defaults: nil)
        let t = Date()
        store.arrange(evening: false, time: t)
        #expect(store.current.blocks.contains { $0.name == "plan" })
        store.hide("plan", label: "Plan", time: t)
        #expect(!store.current.blocks.contains { $0.name == "plan" } && store.hiddenLabels == ["Plan"])
        store.arrange(evening: true, time: t)
        #expect(!store.current.blocks.contains { $0.name == "plan" })   // evening wanted it back; still hidden
        store.showHidden(time: t)
        #expect(store.current.blocks.contains { $0.name == "plan" } && store.hiddenLabels.isEmpty)
    }

    @Test func lifesOwnCardsAreReportedSoThePinButtonSaysOnTopAlready() {
        let store = LNRecipeStore(defaults: nil)
        store.arrange(evening: false, time: Date())
        #expect(store.shownByLife(["plan"]))
        #expect(!store.shownByLife(["answer:weight-30d"]))
    }
}
