import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct EditableLogTests {
    private func proposal(_ foods: [FoodItem]) -> Proposal {
        Proposal(kind: .log, title: "Lunch", lines: foods.map {
            .init(name: $0.name, amount: $0.amount, kcal: ToolRunner.r0($0.kcal), protein: ToolRunner.r0($0.protein))
        }, payload: .log(LogPayload(heard: "Lunch", meal: .lunch, foods: foods)))
    }

    private func saved(_ store: AppStore, _ id: UUID) throws -> Proposal {
        try #require(store.chat.current?.messages.flatMap(\.blocks).compactMap(\.proposal).first { $0.id == id })
    }

    private func food(_ p: Proposal) throws -> FoodItem {
        guard case .log(let log) = p.payload else { throw EntryError.invalid("Expected food log") }
        return try #require(log.foods.first)
    }

    @Test func scalingAndApprovalKeepEvidenceAndOtherFoods() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        var original = FoodItem(FoodLibrary.food("chicken")!, qty: 180)
        original.fibre = 2.3; original.sodium = 125.7
        original.estimateConfidence = "medium"
        let other = FoodItem(FoodLibrary.food("egg")!, qty: 2)
        let p = proposal([original, other])
        store.chat.offerTargets(p)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: 360)
        let edited = try saved(store, p.id)
        let item = try food(edited)
        #expect(item.qty == 360 && item.amount == "360 g")
        #expect(item.kcal == original.kcal * 2 && item.protein == original.protein * 2)
        #expect(item.carbs == original.carbs * 2 && item.fat == original.fat * 2)
        #expect(item.fibre == original.fibre! * 2 && item.sodium == original.sodium! * 2)
        #expect(item.id == original.id && item.estimateConfidence == original.estimateConfidence)
        #expect(edited.lines[0].kcal == ToolRunner.r0(item.kcal))
        #expect(edited.lines[0].protein == ToolRunner.r0(item.protein))
        #expect(edited.lines[1] == p.lines[1])
        #expect(edited.adjustedFoodIndices == [0])
        store.chat.approve(p.id)
        #expect(try saved(store, p.id).status == .applied)
        // The logged entry carries the edited amounts (entry items get their own ids when saved).
        let logged = try #require(store.food.entries.last?.items)
        #expect(logged.map(\.name) == [item.name, other.name])
        #expect(logged.map(\.qty) == [item.qty, other.qty])
        #expect(logged.map(\.kcal) == [item.kcal, other.kcal])
        let applied = try saved(store, p.id)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: 180)
        #expect(try saved(store, p.id) == applied)
    }

    @Test func repeatedEditsAndPersistencePreserveOriginalBasis() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let original = FoodItem(FoodLibrary.food("egg")!, qty: 2)
        let p = proposal([original])
        store.chat.offerTargets(p)
        for qty in [4.0, 2, 3.7, 0.3, 2] { store.chat.setLogItemQuantity(p.id, index: 0, qty: qty) }
        let edited = try saved(store, p.id)
        #expect(try food(edited) == original)
        let decoded = try JSONDecoder().decode(Proposal.self, from: JSONEncoder().encode(edited))
        #expect(decoded.originalFoods == [original])
        #expect(decoded.adjustedFoodIndices == [0])
    }

    @Test func clampsAndIgnoresInvalidRequests() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let original = FoodItem(FoodLibrary.food("egg")!, qty: 2)
        let p = proposal([original])
        store.chat.offerTargets(p)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: 1000)
        #expect(try food(saved(store, p.id)).qty == 100)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: -1)
        let lower = try food(saved(store, p.id)).qty
        #expect(lower > 0 && lower <= original.qty)
        let before = try saved(store, p.id)
        for qty in [Double.nan, .infinity, -.infinity] { store.chat.setLogItemQuantity(p.id, index: 0, qty: qty) }
        store.chat.setLogItemQuantity(p.id, index: -1, qty: 4)
        store.chat.setLogItemQuantity(p.id, index: 1, qty: 4)
        #expect(try saved(store, p.id) == before)
        store.chat.decline(p.id)
        let declined = try saved(store, p.id)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: 4)
        #expect(try saved(store, p.id) == declined)
    }

    @Test func editCancelsTrustedCountdown() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        store.seed()
        store.settings.countdown = 60
        store.chat.send("the usual eggs and toast")
        let p = try #require(store.chat.current?.messages.last?.blocks.first?.proposal)
        #expect(p.autoSave && store.chat.autoSaveDeadline[p.id] != nil)
        let original = try food(p)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: original.qty * 2)
        #expect(store.chat.autoSaveDeadline[p.id] == nil)
        #expect(try saved(store, p.id).autoSave == false)
        #expect(try saved(store, p.id).status == .pending)
    }

    @Test func capturedGramsKeepPerUnitEvidence() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        var original = FoodItem(name: "Photo rice", amount: "180 g", kcal: 234, protein: 4.8, carbs: 50, fat: 1, source: .photo)
        original.qty = 180
        original.capture = try CapturedFood(requestID: "editable-photo", payload: .object(["basis_unit": .string("g")]))
        let p = proposal([original])
        store.chat.offerTargets(p)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: 360)
        let item = try food(saved(store, p.id))
        #expect(item.amount == "360 g" && item.kcal == 468)
        #expect(item.capture == original.capture && item.source == .photo)
    }

    @Test func freeFormEstimateScalesWithoutLibraryDefinition() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let original = FoodItem(name: "Plate", amount: "one plate", kcal: 421.3, protein: 23.7, carbs: 35, fat: 20, source: .photo)
        let p = proposal([original])
        store.chat.offerTargets(p)
        store.chat.setLogItemQuantity(p.id, index: 0, qty: 2)
        let item = try food(saved(store, p.id))
        #expect(item.amount == "2 × Plate" && item.kcal == original.kcal * 2)
        #expect(item.fibre == nil && item.sodium == nil)
    }
}
