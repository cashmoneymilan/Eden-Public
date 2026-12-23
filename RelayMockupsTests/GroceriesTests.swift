import Foundation
import SwiftUI
import Testing
@testable import RelayMockups

@MainActor
struct GroceriesTests {
    private func sample() -> AppStore { AppStore(usesLiveData: false, persists: false) }
    private func json(_ text: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }
    private func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<300 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(predicate(), "Grocery action did not settle")
    }
    private var fixture: String { #"""
    {"shopping":[{"id":"shop-1","revision":4,"name":"Eggs","quantity":12,"unit":"eggs","food_id":"food-eggs","list_status":"needed","added_at":"2026-10-09T15:02:00-04:00"}],
     "pantry":[{"id":"pantry-1","name":"Greek yogurt","food_id":"food-yogurt","remaining":2,"unit":"tubs","purchased":"2026-10-09","order_id":"instacart-901","expiry_status":"fresh","low_stock":true},
               {"id":"pantry-2","name":"Oat milk","order_id":"instacart-901","expiry_status":"unknown","low_stock":false}],
     "orders":[{"id":"order-1","order_id":"instacart-901","date":"2026-10-09","status":"delivered","lines":[{"name":"Greek yogurt","quantity":2,"unit":"tubs","category":"Dairy"},{"name":"Oat milk","category":"Dairy alternatives"}]}],
     "suggestions":[{"name":"Greek yogurt","food_id":"food-yogurt","reason":"Running low"}]}
    """# }

    @Test func mapsRealisticSnapshotAndMissingKeysAndPersists() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache(); cache.groceries = try json(fixture)
        LiveMapper.apply(cache, to: store)
        let g = store.groceries
        #expect(g.needed.first?.revision == 4 && g.needed.first?.item.amount == "12 eggs")
        #expect(g.pantry.first?.remainingText == "2 tubs left" && g.pantry.first?.lowStock == true)
        #expect(g.pantry.last?.remaining == nil && g.pantry.last?.remainingText == nil)
        #expect(g.pantryDate(g.pantry[0]) == "2026-10-09")
        #expect(g.orders.first?.title == "Instacart · Oct 9")
        #expect(g.orders.first?.lines.last?.category == "Dairy alternatives")
        #expect(g.suggestions.first?.item.foodID == "food-yogurt")
        #expect(LiveMapper.groceries(try json("{}")) == GroceryModel())
        let data = try JSONEncoder.proto.encode(store.snapshot)
        #expect(try JSONDecoder.proto.decode(AppStore.Snapshot.self, from: data).groceries == g)
        cache.groceries = nil; LiveMapper.apply(cache, to: store)
        #expect(store.groceries == g) // Failed refresh keeps the last snapshot.
        cache.groceries = .object([:]); LiveMapper.apply(cache, to: store)
        #expect(store.groceries == GroceryModel()) // A successful empty response clears it.
    }

    @Test func packSizesKeepPurchaseCountsSeparateFromAmountsLeftAndPreserveReceiptText() throws {
        let groceries = LiveMapper.groceries(try json(#"""
        {"pantry":[
          {"id":"yogurt","name":"Greek yogurt","unit":"each","pack_size":"16 × 100 g","bought":2,"remaining":2,"to_check":true},
          {"id":"drinks","name":"Sparkling water","unit":"each","size":"12 x 355 mL","bought":3,"remaining":2},
          {"id":"produce","name":"Bananas","unit":"kg","size":"1 kg","bought":0.92,"remaining":0.92}],
         "orders":[{"id":"receipt","status":"delivered","lines":[
          {"name":"Sparkling water","quantity":3,"unit":"each","size":"12 x 355 mL"}]}]}
        """#))
        #expect(groceries.pantry.map(\.remainingText) == ["2 left · 16 × 100 g each", "2 left · 12 × 355 mL each", "0.92 kg left"])
        #expect(groceries.pantry.map(\.deliveredText) == ["Bought 2 · 16 × 100 g each", "Bought 3 · 12 × 355 mL each", "Bought 0.92 kg"])
        #expect(groceries.orders.first?.lines.first?.packSize == "12 x 355 mL")
        #expect(try JSONDecoder().decode(GroceryModel.self, from: JSONEncoder().encode(groceries)) == groceries)

        let old = Data(#"{"id":"old","name":"Eggs","remaining":2,"unit":"each","expiryStatus":"","lowStock":false,"toCheck":false}"#.utf8)
        let lot = try JSONDecoder().decode(GroceryModel.Pantry.self, from: old)
        #expect(lot.packSize == nil && lot.bought == nil && lot.deliveredText == nil && lot.remainingText == "2 each left")
    }

    @Test func sampleAddSuggestionTickDeleteAndUndo() throws {
        let store = sample()
        let actions = ActionRegistry(store: store)
        let suggestion = try #require(store.groceries.suggestions.first)
        let count = store.groceries.needed.count
        let add = try actions.perform(.addGroceries([suggestion.item]))
        let item = try #require(store.groceries.shopping.last)
        #expect(item.item == suggestion.item && store.groceries.needed.count == count + 1 && add.writes.isEmpty)
        let tick = try actions.perform(.buyGrocery(item.id))
        #expect(store.groceries.bought(on: store.todayKey).map(\.id) == [item.id])
        #expect(store.groceries.bought(on: store.clock.key(-1)).isEmpty)
        tick.undo()
        #expect(store.groceries.needed.contains { $0.id == item.id })
        let deletion = try actions.perform(.removeGrocery(item.id))
        #expect(!store.groceries.shopping.contains { $0.id == item.id })
        deletion.undo()
        #expect(store.groceries.shopping.contains { $0.id == item.id && $0.item == suggestion.item })
        #expect(add.canUndo()); add.undo()
        #expect(store.groceries.needed.count == count)
    }

    @Test func localParserAndFastPathUseShoppingNotFood() throws {
        let inputs = try #require(GroceryParser.parse("add eggs, milk and 2 avocados to my list"))
        #expect(inputs.map(\.name) == ["eggs", "milk", "avocados"] && inputs.last?.quantity == 2)
        #expect(GroceryParser.parse("put oat milk on the shopping list") == [.init(name: "oat milk")])
        #expect(GroceryParser.parse("add eggs and milk to my list")?.count == 2)
        #expect(GroceryParser.parse("add 500 g oats to my list") == [.init(name: "oats", quantity: 500, unit: "g")])
        #expect(GroceryParser.parse("should I add eggs to my list?") == nil)
        #expect(GroceryParser.parse("add 0 eggs to my list") == nil)
        let store = sample()
        let foodCount = store.food.entries.count
        let chat = ChatEngine(store: store, fileURL: nil)
        let demo = DemoTransport(script: .init(rounds: [], reply: "Should not run")); chat.demoTransport = demo
        let count = store.groceries.needed.count
        chat.send("add eggs, milk and 2 avocados to my list")
        #expect(!chat.busy && demo.requests.isEmpty && store.groceries.needed.count == count + 3)
        #expect(store.food.entries.count == foodCount && store.activity.entries.first?.source == .fastPath)
        let proposal = try #require(chat.current?.messages.last?.blocks.first?.proposal)
        #expect(proposal.status == .applied && proposal.lines.count == count + 3)
        chat.undo(proposal.id)
        #expect(store.groceries.needed.count == count)
    }

    @Test func guardrailsAskAndOffAreRespectedLocally() throws {
        for mode in [GRMode.ask, .off] {
            let store = sample()
            let chat = ChatEngine(store: store, fileURL: nil)
            chat.guardrails.set(.food, mode)
            let count = store.groceries.needed.count
            chat.send("put oat milk on the shopping list")
            #expect(store.groceries.needed.count == count)
            if mode == .ask {
                let card = try #require(chat.current?.messages.last?.blocks.first?.proposal)
                #expect(card.status == .pending)
                chat.approve(card.id)
                #expect(store.groceries.needed.count == count + 1)
            } else { #expect(chat.current?.messages.last?.blocks.isEmpty == true) }
        }
    }

    @Test func labelTotalsRejectUnknownEstimatedVolumeAndNonPantryFoods() throws {
        let store = sample(), labels = GroceryNutrition.labels(in: GroceryNutrition.sampleKitchen)
        let portions = [GroceryNutrition.Portion(foodID: "sample-oats", grams: 40), .init(foodID: "sample-yogurt", grams: 200)]
        let total = try GroceryNutrition.total(portions, labels: labels, pantry: store.groceries.pantry)
        #expect(total.kcal == 270 && total.protein == 25 && total.carbs == 35 && total.fat == 3)
        #expect(throws: (any Error).self) { try GroceryNutrition.total([.init(foodID: "missing", grams: 100)], labels: labels, pantry: store.groceries.pantry) }
        #expect(throws: (any Error).self) { try GroceryNutrition.total(portions, labels: labels, pantry: []) }
        var estimate = labels[0].object; estimate["verification_status"] = .string("estimate")
        #expect(GroceryNutrition.labels(in: .object(estimate)).isEmpty)
        estimate["verification_status"] = .string("label_verified"); estimate["basis_unit"] = .string("mL")
        #expect(GroceryNutrition.labels(in: .object(estimate)).isEmpty)
    }

    @Test func coachToolsRunThroughDemoTransportWithUndoAndKitchenTotals() async throws {
        let store = sample()
        let engine = ChatEngine(store: store, fileURL: nil)
        let count = store.groceries.needed.count
        let demo = DemoTransport(script: .init(rounds: [
            [("get_groceries", [:]), ("what_can_i_make", [:])],
            [("total_grocery_meal", ["items": [["food_id": "sample-oats", "grams": 40], ["food_id": "sample-yogurt", "grams": 200]]]),
             ("add_to_shopping_list", ["items": [["name": "Spinach", "quantity": 1, "unit": "bag"]]])]
        ], reply: "Your shopping list is updated."))
        engine.demoTransport = demo
        engine.send("Help me plan from my kitchen and add spinach.")
        try await waitUntil { !engine.busy }
        #expect(store.groceries.needed.count == count + 1)
        let outputs = demo.requests.flatMap { ($0["input"] as? [[String: Any]]) ?? [] }.compactMap { row -> JSONValue? in
            guard row["type"] as? String == "function_call_output", let text = row["output"] as? String else { return nil }
            return try? json(text)
        }
        #expect(outputs.contains { $0["remaining_kcal"].number != nil && !$0["pantry_labels"].array.isEmpty })
        #expect(outputs.contains { $0["kcal"].number == 270 && $0["protein_g"].number == 25 })
        let proposal = try #require(engine.current?.messages.last?.blocks.compactMap(\.proposal).first)
        #expect(proposal.status == .applied && engine.canUndo(proposal.id))
        engine.undo(proposal.id)
        #expect(store.groceries.needed.count == count)
    }

    @Test func rendersEmptyPageAndUnknownStock() throws {
        let store = sample(); store.groceries = GroceryModel()
        let renderer = ImageRenderer(content: GroceriesPage().environment(store).frame(width: 390, height: 844))
        #expect(renderer.uiImage != nil)
        #expect(GroceriesPage.receiptsEmpty == "Instacart receipts will appear here automatically.")
        let unknown = GroceryModel.Pantry(id: "milk", name: "Milk")
        #expect(unknown.remainingText == nil)
        store.groceries.pantry = [unknown]
        let withPantry = ImageRenderer(content: GroceriesPage().environment(store).frame(width: 390, height: 844))
        #expect(withPantry.uiImage != nil)
        let result = ToolRunner(store: store).run(name: "get_groceries", arguments: "{}")
        #expect(try json(result.output)["pantry"].array.first?["remaining"] == .null)
    }

    @Test func deliveredItemsAreCheckedOffOrUsedUpWithUndo() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache(); cache.groceries = try json(#"""
        {"pantry":[{"id":"lot-1","revision":3,"name":"Panko shrimp","remaining":1,"unit":"each","order_id":"o1","store":"Costco","to_check":true},
                   {"id":"lot-2","revision":1,"name":"Pasta pack","remaining":1,"unit":"each","order_id":"o1","store":"Costco","to_check":true},
                   {"id":"lot-3","name":"Oat milk","to_check":false}]}
        """#)
        LiveMapper.apply(cache, to: store)
        #expect(store.groceries.pantry.filter(\.toCheck).map(\.id) == ["lot-1", "lot-2"])
        #expect(store.groceries.pantry[0].store == "Costco" && store.groceries.pantry[0].revision == 3)

        let kept = try store.chat.registry.perform(.checkPantry(["lot-1"], stillHave: true))
        #expect(store.groceries.pantry.first { $0.id == "lot-1" }?.toCheck == false)
        let keep = try #require(kept.writes.first)
        #expect(keep.resource == "grocery-lots" && keep.serverID == "lot-1" && keep.revision == 3)
        let keepCommand = try #require(LiveCommands.build(keep).last)
        #expect(keepCommand.payload["checked_on"].string == store.todayKey)
        #expect(keep.previous != nil)  // Undo clears the check on the server

        let used = try store.chat.registry.perform(.checkPantry(["lot-2"], stillHave: false))
        #expect(!store.groceries.pantry.contains { $0.id == "lot-2" })
        let useWrite = try #require(used.writes.first)
        let use = try #require(LiveCommands.build(useWrite).last)
        #expect(use.resource == "grocery-events" && use.payload["action"].string == "consume")
        #expect(use.payload["quantity"].number == 1 && use.payload["lot_id"].string == "lot-2" && use.payload["actual"].bool)
        #expect(used.canUndo())
        used.undo()
        #expect(store.groceries.pantry.first { $0.id == "lot-2" }?.toCheck == true)

        // Without a known amount, Life refuses rather than guessing.
        #expect(throws: (any Error).self) { try store.chat.registry.perform(.checkPantry(["lot-3"], stillHave: false)) }
    }
}

@MainActor
struct GroceryLiveTests {
    private func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<300 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(predicate(), "Grocery write did not settle")
    }
    private func rig() async -> (AppStore, GroceryTransport, URL) {
        let transport = GroceryTransport()
        let directory = FileManager.default.temporaryDirectory.appending(path: "grocery-tests-" + UUID().uuidString)
        let live = LiveStore(transport: transport, vault: GroceryVault(), credentials: GroceryCredentials(), connectivity: nil,
                             cacheDirectory: directory, legacyCacheFile: nil, persistenceDebounce: .zero, observeLifecycle: false)
        await live.refresh()
        return (AppStore(usesLiveData: true, persists: false, liveStore: live), transport, directory)
    }
    private func remap(_ store: AppStore) {
        store.liveWriter?.settle()
        LiveMapper.apply(store.live!.cache, to: store)
        store.liveWriter?.overlay()
    }

    @Test func createTickDeleteCommandsAndUndoUseRevisionsAndRefresh() async throws {
        let (store, transport, directory) = await rig()
        let actions = ActionRegistry(store: store)
        let add = try actions.perform(.addGroceries([.init(name: "Eggs", quantity: 12, unit: "eggs", foodID: "food-eggs")]))
        try await waitUntil { store.liveWrites.first?.settled == true }
        await store.refreshLive(); remap(store)
        let item = try #require(store.groceries.shopping.first)
        #expect(item.serverID != nil && item.revision == 1 && add.canUndo())
        var commands = await transport.commands
        let create = try #require(commands.first)
        #expect(create.resource == "shopping" && create.correction == nil)
        #expect(create.payload == .object(["name": .string("Eggs"), "quantity": .number(12), "unit": .string("eggs"), "food_id": .string("food-eggs"), "list_status": .string("needed")]))
        let tick = try actions.perform(.buyGrocery(item.id))
        let tickID = try #require(tick.writes.first?.requestID)
        try await waitUntil { store.liveWrites.first { $0.requestID == tickID }?.settled == true }
        await store.refreshLive(); remap(store)
        commands = await transport.commands
        #expect(commands.last?.payload == .object(["list_status": .string("bought")]))
        #expect(commands.last?.correction == LiveCommands.correction(id: item.serverID!, revision: 1))
        #expect(store.groceries.bought(on: store.todayKey).count == 1 && tick.canUndo())
        tick.undo()
        try await waitUntil { store.liveWrites.first { $0.requestID == tickID }?.undoFinished == true }
        await store.refreshLive(); remap(store)
        #expect(store.groceries.needed.count == 1 && store.groceries.shopping.first?.revision == 3)
        commands = await transport.commands
        #expect(commands.last?.payload["list_status"] == .string("needed"))
        #expect(commands.last?.correction == LiveCommands.correction(id: item.serverID!, revision: 2))
        let deletion = try actions.perform(.removeGrocery(item.id))
        let deleteID = try #require(deletion.writes.first?.requestID)
        try await waitUntil { store.liveWrites.first { $0.requestID == deleteID }?.settled == true }
        #expect(store.groceries.shopping.isEmpty)
        commands = await transport.commands
        #expect(commands.last?.payload == .object(["void": .bool(true)]))
        #expect(commands.last?.correction == LiveCommands.correction(id: item.serverID!, revision: 3))
        deletion.undo()
        try await waitUntil { store.liveWrites.first { $0.requestID == deleteID }?.undoFinished == true }
        await store.refreshLive(); remap(store)
        #expect(store.groceries.needed.count == 1)
        commands = await transport.commands
        #expect(commands.last?.correction == nil && commands.last?.payload["name"] == .string("Eggs"))
        #expect(store.groceries.shopping.first?.serverID != item.serverID)
        try await waitUntil { FileManager.default.fileExists(atPath: directory.appending(path: "groceries.json").path) }
        let loaded = CacheFiles.load(directory: directory, legacyFile: nil)
        #expect(loaded.cache.groceries != nil)
    }

    @Test func createUndoVoidsAndPendingEditsSurviveMapping() async throws {
        let (store, transport, _) = await rig()
        let add = try ActionRegistry(store: store).perform(.addGroceries([.init(name: "Oat milk")]))
        // A refresh with no shopping rows must retain the optimistic addition via the writer overlay.
        LiveMapper.apply(ServiceCache(groceries: .object([:])), to: store)
        store.liveWriter?.overlay()
        #expect(store.groceries.needed.first?.item.name == "Oat milk")
        try await waitUntil { store.liveWrites.first?.settled == true }
        #expect(add.canUndo()); add.undo()
        try await waitUntil { store.liveWrites.first?.undoFinished == true }
        let commands = await transport.commands
        #expect(commands.last?.payload == .object(["void": .bool(true)]))
        #expect(commands.last?.correction?["expected_revision"] == .number(1))
        #expect(store.groceries.shopping.isEmpty)
    }

    @Test func kitchenPassesThroughAnyJSONShape() async throws {
        let (store, transport, _) = await rig()
        await transport.setKitchen(.array([.string("future recipe snapshot"), .object(["recipes": .array([])])]))
        let result = await ToolRunner(store: store).runAsync(name: "what_can_i_make", arguments: "{}")
        let output = try JSONDecoder().decode(JSONValue.self, from: Data(result.output.utf8))
        #expect(result.ok && output["kitchen"].array.first == .string("future recipe snapshot"))
    }
}

private actor GroceryTransport: HTTPTransport {
    var commands: [ServiceCommand] = []
    private var records: [String: JSONValue] = [:]
    private var kitchen: JSONValue = .object([:])
    func setKitchen(_ value: JSONValue) { kitchen = value }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        var value: JSONValue = .object([:])
        let environment: JSONValue = .object(["name": .string("PRODUCTION"), "workbook": .string(LiveStore.workbook), "writesEnabled": .bool(true)])
        if path == "/api/commands" {
            let command = try JSONDecoder().decode(ServiceCommand.self, from: request.httpBody!)
            commands.append(command)
            let id = command.correction?["id"].string ?? "grocery-\(commands.count)"
            let expected = command.correction?["expected_revision"].number ?? 0
            if command.correction != nil && records[id]?["revision"].number != expected {
                return (Data(#"{"error":"revision conflict"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!)
            }
            var row = records[id]?.object ?? [:]
            row.merge(command.payload.object) { _, new in new }
            row["id"] = .string(id); row["revision"] = .number(expected + 1)
            row["request_id"] = .string(command.id); row["state"] = .string(command.payload["void"].bool ? "void" : "confirmed")
            records[id] = .object(row)
            value = .object(["entryId": .string(id), "revision": .number(expected + 1), "status": .string("saved"), "record": .object(row)])
        } else if path.hasPrefix("/api/records/shopping/") {
            value = .object(["record": records[String(path.dropFirst("/api/records/shopping/".count))] ?? .null])
        } else if path == "/api/workspace" {
            value = .object(["environment": environment])
        } else if path == "/api/native/training" {
            value = .object(["environment": environment, "records": .array([])])
        } else if path == "/api/native/groceries" {
            value = .object(["shopping": .array(records.values.filter { $0["state"].string != "void" })])
        } else if path == "/api/native/kitchen" { value = kitchen }
        return (try JSONEncoder().encode(value), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct GroceryVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "grocery-test-cookie", csrf: "grocery-test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct GroceryCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}
