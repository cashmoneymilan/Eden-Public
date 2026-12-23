import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct PantryInputsTests {
    @Test func canadianReceiptSeparatesItemsFromPaymentAndAttachesQuantities() {
        let items = ReceiptLineParser.items(lines: [
            "JOE'S NO FRILLS", "123 KING ST W", "TORONTO ON M5V 1A1", "416-555-0198",
            "2026/10/12 17:42", "CASHIER 03", "00006038301234 PC YOGURT 6.98 H", "2 @ 3.49",
            "4011 BANANAS 5.40", "0.82 kg @ $6.59/kg", "006038300101 MILK $4.99",
            "00006038301234 PC YOGURT 3.49 H", "BREAD 2.99 F", "SUBTOTAL 23.85", "HST 0.91",
            "GST 0.00", "TOTAL $24.76", "DEBIT 24.76", "CARD ****1234", "APPROVED",
            "CHANGE 0.00", "PC OPTIMUM", "POINTS EARNED 200", "YOU SAVED 1.00", "www.nofrills.ca"
        ])
        #expect(items.map(\.name) == ["Pc Yogurt", "Bananas", "Milk", "Bread"])
        #expect(items.map(\.quantity) == [3, 0.82, nil, nil])
        #expect(items.map(\.unit) == [nil, "kg", nil, nil])
    }

    @Test func instacartScreenshotAndRepeatedUnits() {
        let items = ReceiptLineParser.items(lines: [
            "Instacart", "Order #123456", "Delivered October 12", "Your items", "Items (5)", "2 x Organic Bananas",
            "Bananas, 2 lb", "$3.98", "3 × Greek Yogurt", "Bananas, 1 lb", "Oat Milk $5.99",
            "Subtotal $26.43", "Service fee $2.00", "Delivery fee $3.99", "Tip $5.00", "Total $37.42",
            "Payment Visa ending 1234"
        ])
        #expect(items.map(\.name) == ["Organic Bananas", "Bananas", "Greek Yogurt", "Oat Milk"])
        #expect(items.map(\.quantity) == [2, 3, 3, nil])
        #expect(items[1].unit == "lb")
    }

    @Test func noiseOnlyAndSixtyItemCap() {
        #expect(ReceiptLineParser.items(lines: [
            "LOBLAWS", "123 Main Street", "Toronto ON", "M5V 1A1", "2026-10-12", "17:42",
            "SUBTOTAL 0.00", "HST 0.00", "GST 0.00", "TIP $0.00", "FEES 0.00", "TOTAL 0.00",
            "DEBIT", "BALANCE $0.00", "CHANGE 0.00", "SAVINGS 0.00", "LOYALTY POINTS 100",
            "1234567890", "$4.99 H", "https://loblaws.ca", "THANK YOU"
        ]).isEmpty)
        #expect(ReceiptLineParser.items(lines: (1...65).map { "Grocery \($0) $1.99" }).count == 60)
    }

    @Test func inlineCountsAndDistinctUnits() {
        let items = ReceiptLineParser.items(lines: [
            "APPLES 2 @ 3.49", "2 @ 3.49 ORANGES 6.98", "PEARS 2 @ 3.49 6.98",
            "Apples, 1 kg", "Apples, 2 kg", "#01234567 EGGS $4.99 F"
        ])
        #expect(items.map(\.name) == ["Apples", "Oranges", "Pears", "Apples", "Eggs"])
        #expect(items.map(\.quantity) == [2, 2, 2, 3, nil])
        #expect(items[3].unit == "kg")
    }

    @Test func keepingThreeOfFiveCreatesOneActionAndOneUndo() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let before = store.groceries.pantry
        let activityBefore = store.activity.entries.count
        var candidates = ["Eggs", "Milk", "Rice", "Apples", "Bread"].map { PantryCandidate(name: $0) }
        candidates[1].keep = false; candidates[3].keep = false
        let action = PantryReview.action(for: candidates)
        guard case .addPantry(let inputs) = action else { Issue.record("Expected one pantry batch"); return }
        #expect(inputs.map(\.name) == ["Eggs", "Rice", "Bread"])
        let applied = try store.chat.registry.perform(action, source: .you)
        #expect(Array(store.groceries.pantry.suffix(3)).map(\.name) == inputs.map(\.name))
        #expect(store.groceries.pantry.count == before.count + 3)
        #expect(store.activity.entries.count == activityBefore + 1)
        #expect(applied.canUndo())
        applied.undo()
        #expect(store.groceries.pantry == before)
    }

    @Test func skippingEverythingMakesNoChange() {
        let store = AppStore(usesLiveData: false, persists: false)
        let before = store.groceries.pantry
        let activityBefore = store.activity.entries.count
        let candidates = [PantryCandidate(name: "Eggs", keep: false), PantryCandidate(name: "Rice", keep: false)]
        #expect(throws: (any Error).self) {
            try store.chat.registry.perform(PantryReview.action(for: candidates), source: .you)
        }
        #expect(store.groceries.pantry == before)
        #expect(store.activity.entries.count == activityBefore)
    }

    @Test func proposalApprovalHonorsSavedSkippedIndicesAndUndo() {
        let store = AppStore(usesLiveData: false, persists: false)
        let before = store.groceries.pantry
        let inputs = ["Eggs", "Milk", "Rice"].map { GroceryInput(name: $0) }
        let proposal = Proposal(kind: .log, title: "Add to pantry", lines: inputs.map { .init(name: $0.name, amount: "1 each") },
                                skipped: [1], payload: .addPantry(inputs))
        store.chat.offerTargets(proposal)
        store.chat.approve(proposal.id)
        #expect(Array(store.groceries.pantry.suffix(2)).map(\.name) == ["Eggs", "Rice"])
        #expect(store.groceries.pantry.count == before.count + 2)
        #expect(store.chat.canUndo(proposal.id))
        store.chat.undo(proposal.id)
        #expect(store.groceries.pantry == before)
    }

    @Test func cardDecisionsPersistAndShoppingIgnoresSkipped() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let inputs = ["Eggs", "Rice"].map { GroceryInput(name: $0) }
        let proposal = Proposal(kind: .log, title: "Add to pantry", payload: .addPantry(inputs))
        store.chat.offerTargets(proposal)
        store.chat.setPantryItemKept(proposal.id, index: 1, keep: false)
        let saved = try #require(store.chat.current?.messages.flatMap(\.blocks).compactMap(\.proposal).first { $0.id == proposal.id })
        let decoded = try JSONDecoder().decode(Proposal.self, from: JSONEncoder().encode(saved))
        #expect(decoded.skipped == [1])
        #expect(decoded.keptPantryCount == 1)
        store.chat.setPantryItemKept(proposal.id, index: 1, keep: true)
        store.chat.approve(proposal.id)
        #expect(Array(store.groceries.pantry.suffix(2)).map(\.name) == ["Eggs", "Rice"])
        let shopping = Proposal(kind: .log, title: "Shopping", skipped: [1], payload: .addGroceries(inputs))
        #expect(shopping.reviewedPayload == shopping.payload)
    }

    @Test func oldProposalWithoutSkippedDecodes() throws {
        let old = Proposal(kind: .log, title: "Pantry", payload: .addPantry([.init(name: "Rice")]))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "skipped")
        let decoded = try JSONDecoder().decode(Proposal.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.skipped == nil)
        #expect(decoded.reviewedPayload == old.payload)
    }

    @Test func fullReceiptBatchCanBeAddedAndUndone() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let before = store.groceries.pantry
        let candidates = ReceiptLineParser.items(lines: (1...65).map { "Grocery \($0) $1.99" })
        let applied = try store.chat.registry.perform(PantryReview.action(for: candidates), source: .you)
        #expect(store.groceries.pantry.count == before.count + 60)
        applied.undo()
        #expect(store.groceries.pantry == before)
    }
}
