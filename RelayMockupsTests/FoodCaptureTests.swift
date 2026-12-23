import Foundation
import Testing
@testable import RelayMockups

@MainActor struct FoodCaptureTests {
    private var payload: JSONValue {
        .object(["name": .string("Cereal"), "brand": .string("Example brand"), "barcode": .string("012345678905"),
            "preparation": .string("as sold"), "basis_quantity": .number(100), "basis_unit": .string("g"),
            "serving_quantity": .number(40), "serving_unit": .string("g"),
            "nutrients": .object(["kcal": .number(400), "protein_g": .number(10), "carbs_g": .number(70), "fat_g": .number(8)]),
            "verification_status": .string("source_documented"), "provider": .string("off"), "licence": .string("ODbL"),
            "evidence": .string("Open Food Facts label"), "references": .array([.string("https://world.openfoodfacts.org/product/012345678905")])])
    }
    private func found(_ food: JSONValue? = nil) -> JSONValue {
        .object(["status": .string("found"), "barcode": .string("012345678905"), "food": food ?? payload,
            "product": .object(["name": .string("Cereal"), "brand": .string("Example brand")]),
            "complete": .bool(true), "label": .object(["rows": .array([
                .object(["key": .string("kcal"), "per_100": .number(400), "per_serving": .number(160)]),
                .object(["key": .string("protein_g"), "per_100": .number(10), "per_serving": .null])])])])
    }
    private func entry(_ item: FoodItem) -> LiveWrite {
        .food(FoodEntry(day: "2026-10-09", meal: .lunch, time: Date(timeIntervalSince1970: 1_791_547_200), items: [item]))
    }
    private func live(_ transport: CaptureTransport) -> LiveStore {
        LiveStore(transport: transport, vault: CaptureVault(), credentials: CaptureCredentials(), connectivity: nil,
            cacheDirectory: FileManager.default.temporaryDirectory.appending(path: "food-capture-tests-" + UUID().uuidString),
            legacyCacheFile: nil, observeLifecycle: false)
    }

    @Test func lookupFoundUsesOwnerSessionAndPreservesMissingValues() async throws {
        let transport = CaptureTransport(body: try JSONEncoder().encode(found()))
        let result = try await live(transport).barcode(" 012345678905 ")
        #expect(result.found && result.code == "012345678905" && result.name == "Cereal")
        #expect(result.serving == 40 && result.nutrient("kcal") == 160 && result.nutrient("protein_g") == nil)
        let request = try #require(await transport.requests.first)
        #expect(request.url?.path == "/api/foods/barcode/012345678905")
        #expect(request.value(forHTTPHeaderField: "Cookie") == "nutrition_session=test-cookie")
        #expect(request.value(forHTTPHeaderField: "x-csrf-token") == "test-csrf")
    }

    @Test func coachFindFoodUsesServerSearchAndItsDocumentedNutrition() async throws {
        var candidate = payload.object
        candidate["provider"] = .string("cnf")
        let response = JSONValue.object(["candidates": .array([.object(candidate)])])
        let transport = CaptureTransport(body: try JSONEncoder().encode(response))
        let store = AppStore(usesLiveData: true, persists: false, liveStore: live(transport))
        let runner = ToolRunner(store: store)
        let result = await runner.runAsync(name: "life.find_food", arguments: #"{"query":"Cereal & milk"}"#)
        let request = try #require(await transport.requests.first)
        let url = try #require(request.url)
        #expect(url.path == "/api/foods/search" && request.httpMethod == "GET")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(query?.first { $0.name == "q" }?.value == "Cereal & milk")
        #expect(query?.first { $0.name == "provider" }?.value == "all")
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(result.output.utf8))
        let match = try #require(body["candidates"].array.first)
        #expect(result.ok && match["provider"].string == "cnf" && match["kcal"].number == 400)
        let proposal = runner.run(name: "propose_log", arguments: ToolRunner.json(["items": [
            ["name": "Cereal", "amount_g_or_ml": 40, "source": "search", "candidate_id": match["candidate_id"].string]
        ]]))
        guard case .log(let log) = proposal.blocks.first?.proposal?.payload else {
            Issue.record("Expected a log proposal from the source candidate")
            return
        }
        #expect(log.foods.first?.kcal == 160 && log.foods.first?.protein == 4)
        #expect(store.food.entries.isEmpty)
    }
    @Test func lookupNotFoundAndPlain503RemainDifferent() async throws {
        let missing = CaptureTransport(body: Data(#"{"status":"not_found","barcode":"012345678905","next":"photograph_label"}"#.utf8))
        let result = try await live(missing).barcode("012345678905")
        #expect(!result.found)
        let failure = CaptureTransport(body: Data("Open Food Facts is down. Try again.".utf8), status: 503)
        do {
            _ = try await live(failure).barcode("012345678905")
            Issue.record("503 was mistaken for a successful lookup")
        } catch let error as ServiceFailure {
            #expect(error.status == 503 && error.message == "Open Food Facts is down. Try again.")
        }
    }
    @Test func lookupJSON503AndMalformedSuccess() async throws {
        let failure = CaptureTransport(body: Data(#"{"detail":"Open Food Facts timed out."}"#.utf8), status: 503)
        do { _ = try await live(failure).barcode("012345678905"); Issue.record("Expected 503") }
        catch let error as ServiceFailure { #expect(error.message == "Open Food Facts timed out.") }
        #expect(throws: ServiceFailure.self) { try BarcodeResult(.object([:])) }
    }
    @Test func serverNormalizedCodeIsTheSaveIdentity() async throws {
        let transport = CaptureTransport(body: try JSONEncoder().encode(found()))
        let result = try await live(transport).barcode("01234565")
        #expect(result.requestID == "lifeproto-barcode-012345678905")
        #expect(result.requestID != "lifeproto-barcode-01234565")
    }

    @Test func normalizedCodeDeterminesPrerequisiteAndUUIDAcrossIntakes() throws {
        let result = try BarcodeResult(found())
        let captured = try CapturedFood.barcode(result, records: [])
        let item = try captured.item(quantity: 80, source: .barcode)
        let commands = LiveCommands.build(entry(item))
        let again = LiveCommands.build(entry(item))
        #expect(commands.count == 2 && commands[0].resource == "foods" && commands[1].resource == "intakes")
        #expect(commands[0].id == "lifeproto-barcode-012345678905" && commands[0].id == again[0].id)
        #expect(commands[0].payload == payload)
        #expect(commands[1].id != again[1].id)
        let component = try #require(commands[1].payload["components"].array.first)
        #expect(component["id"].string == LiveCommands.uuid5("lifeproto-barcode-012345678905:foods"))
        #expect(component["quantity"] == .number(80) && component["unit"] == .string("g"))
        #expect(item.kcal == 320 && item.protein == 8)
        let persisted = try JSONDecoder().decode(FoodItem.self, from: JSONEncoder().encode(item))
        #expect(persisted.capture == captured && LiveCommands.build(entry(persisted))[0].payload == payload)
        #expect(item.with(qty: 40).kcal == 160 && item.with(qty: 40).capture == captured)
    }
    @Test func barcodeReusesExistingVolumeRecordAndIgnoresRetiredRecord() throws {
        var food = payload.object
        food["basis_unit"] = .string("mL"); food["serving_unit"] = .string("mL"); food["id"] = .string("saved-milk")
        var retired = food; retired["id"] = .string("retired"); retired["state"] = .string("void")
        let result = try BarcodeResult(found(.object(food)))
        let captured = try CapturedFood.barcode(result, records: [.object(retired), .object(food)])
        let commands = LiveCommands.build(entry(try captured.item(quantity: 250, source: .barcode)))
        #expect(commands.count == 1 && captured.foodID == "saved-milk")
        #expect(commands[0].payload["components"].array.first?["unit"] == .string("mL"))
        #expect(commands[0].payload["components"].array.first?["id"] == .string("saved-milk"))
    }
    @Test func volumeLabelSurvivesRefreshAndReLogging() throws {
        var food = payload.object
        food["id"] = .string("milk"); food["basis_unit"] = .string("mL"); food["serving_unit"] = .string("mL")
        food["provider"] = .string("label"); food["verification_status"] = .string("label_verified")
        let row: JSONValue = .object(["id": .string("intake"), "date": .string("2026-10-09"), "time": .string("12:00"),
            "components": .array([.object(["kind": .string("foods"), "id": .string("milk"),
                "quantity": .number(250), "unit": .string("mL")])])])
        let definition = try #require(LiveCatalog.food(.object(food)))
        #expect(Matcher.baseQty(food: definition, qty: 250, unit: "ml") == 250)
        #expect(Matcher.baseQty(food: definition, qty: 250, unit: "g").isNaN)
        #expect(Matcher.baseQty(food: definition, qty: 1, unit: "oz").isNaN)
        let entries = LiveMapper.foodEntries([row], records: .object(["foods": .array([.object(food)])]))
        let item = try #require(entries.first?.items.first)
        #expect(item.amount == "250 mL" && item.source == .label && item.kcal == 1000)
        let commands = LiveCommands.build(entry(item.with(qty: 125)))
        #expect(commands.count == 1)
        #expect(commands[0].payload["components"].array.first?["unit"] == .string("mL"))
        #expect(commands[0].payload["components"].array.first?["quantity"] == .number(125))
    }

    @Test func repeatPendingScanFreezesOriginalPayload() throws {
        let first = try CapturedFood.barcode(BarcodeResult(found()), records: [])
        var changed = payload.object; changed["evidence"] = .string("OFF changed after first scan")
        let repeated = try CapturedFood.barcode(BarcodeResult(found(.object(changed))), records: [], previous: [first])
        #expect(repeated == first)
    }
    @Test func noServingUsesPer100AndIncompleteMacrosCannotInventZero() throws {
        var food = payload.object; food.removeValue(forKey: "serving_quantity"); food.removeValue(forKey: "serving_unit")
        let result = try BarcodeResult(found(.object(food)))
        #expect(result.serving == nil && result.nutrient("kcal") == 400)
        food["nutrients"] = .object(["kcal": .number(400), "protein_g": .null])
        let captured = try CapturedFood(requestID: result.requestID, payload: .object(food))
        #expect(throws: EntryError.self) { try captured.item(quantity: 100, source: .barcode) }
    }
    @Test func labelSaveWithAndWithoutPhotoAndSaveOnly() throws {
        var draft = LabelDraft(NutritionLabelParser.parse(["Per 1 bar (40 g)", "Calories 160", "Fat 6g", "Carbohydrate 15g", "Protein 12g"]))
        draft.name = "My bar"; draft.brand = "My brand"; draft.amount = "2"
        for photo in [nil, "/api/evidence/" + String(repeating: "a", count: 64) + ".jpg"] as [String?] {
            let payload = try draft.payload(photo: photo)
            let captured = try CapturedFood(requestID: "lifeproto-label-fixed", payload: payload)
            let commands = LiveCommands.build(entry(try captured.item(quantity: draft.quantity(), source: .label)))
            #expect(commands.count == 2 && commands[0].resource == "foods" && commands[1].resource == "intakes")
            #expect(commands[0].id == "lifeproto-label-fixed" && commands[0].payload["basis_quantity"] == .number(40))
            #expect(commands[0].payload["verification_status"] == .string("label_verified"))
            #expect(commands[0].payload["provider"] == .string("label"))
            #expect(commands[0].payload["label_photo"] == (photo.map(JSONValue.string) ?? .null))
            #expect(commands[1].payload["components"].array.first?["quantity"] == .number(80))
            #expect(commands[1].payload["estimate_confirmed"] == .null)
            let only = LiveCommands.build(captured.saveOnly)
            #expect(only.count == 1 && only[0].resource == "foods" && only[0].id == captured.requestID)
        }
        draft.inServings = false; draft.amount = "25,5"
        #expect(try draft.quantity() == 25.5)
        draft.values[.protein] = ""
        #expect(throws: EntryError.self) { try draft.payload(photo: nil) }
    }
    @Test func failedEvidenceUploadLeavesFoodPayloadUsableWithoutPhoto() async throws {
        let transport = CaptureTransport(body: Data("Evidence temporarily unavailable".utf8), status: 503)
        let live = live(transport); await live.refresh()
        var photo: String?
        do { photo = try await live.retainEvidence(jpeg: Data([0xff, 0xd8])); Issue.record("Expected upload failure") }
        catch let failure as ServiceFailure { #expect(failure.message == "Evidence temporarily unavailable") }
        var draft = LabelDraft(NutritionLabelParser.parse(["Per bar (40 g)", "Calories 160", "Fat 6g", "Carbohydrate 15g", "Protein 12g"]))
        draft.name = "Bar"
        let captured = try CapturedFood(requestID: "lifeproto-label-upload-failure", payload: draft.payload(photo: photo))
        let commands = LiveCommands.build(entry(try captured.item(quantity: 40, source: .label)))
        #expect(commands.count == 2 && commands[0].payload["label_photo"] == .null)
        #expect(commands[0].payload["provider"] == .string("label"))
    }

    @Test func evidenceUploadUsesMultipartAndRejectsOversize() async throws {
        let reference = "/api/evidence/" + String(repeating: "a", count: 64) + ".jpg"
        let transport = CaptureTransport(body: try JSONEncoder().encode(JSONValue.object(["reference": .string(reference)])))
        let live = live(transport)
        await live.refresh() // fake workspace establishes the same writes-enabled gate as the app.
        let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])
        #expect(try await live.retainEvidence(jpeg: jpeg) == reference)
        let request = try #require(await transport.requests.first { $0.url?.path == "/api/evidence" })
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let body = try #require(request.httpBody)
        #expect(body.range(of: Data("name=\"retain\"\r\n\r\ntrue".utf8)) != nil)
        #expect(body.range(of: Data("name=\"image\"; filename=\"label.jpg\"".utf8)) != nil)
        #expect(body.range(of: jpeg) != nil)
        do { _ = try await live.retainEvidence(jpeg: Data(repeating: 1, count: 5_000_000 + 1)); Issue.record("Expected size rejection") }
        catch { #expect(error is EntryError) }
    }
}

private actor CaptureTransport: HTTPTransport {
    var requests: [URLRequest] = []
    let body: Data
    let status: Int
    init(body: Data, status: Int = 200) { self.body = body; self.status = status }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let path = request.url!.path
        let capture = path.hasPrefix("/api/foods/barcode/") || path == "/api/evidence" || path == "/api/foods/search"
        let json: JSONValue = .object(["environment": .object(["name": .string("PRODUCTION"),
            "workbook": .string(LiveStore.workbook), "writesEnabled": .bool(true)])])
        let response = HTTPURLResponse(url: request.url!, statusCode: capture ? status : 200, httpVersion: nil, headerFields: nil)!
        return (capture ? body : try JSONEncoder().encode(json), response)
    }
}
private nonisolated struct CaptureVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "test-cookie", csrf: "test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct CaptureCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}

@MainActor
struct PlatePhotoRequestTests {
    @Test func photoTurnCarriesTheImageAndTextOnlyHistory() throws {
        let msg = ResponsesRequest.userMessage("What's on this plate?", jpeg: Data([0xFF, 0xD8, 0xFF, 0x00]))
        let content = try #require(msg["content"] as? [[String: Any]])
        #expect(content.count == 2)
        #expect(content[0]["type"] as? String == "input_text")
        #expect(content[1]["type"] as? String == "input_image")
        #expect((content[1]["image_url"] as? String)?.hasPrefix("data:image/jpeg;base64,/9j/") == true)
    }

    @Test func oldChatsWithoutPhotosStillDecode() throws {
        // A message saved before photos existed: encode one and strip any photo key, then decode.
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(ChatMessage(role: .user, text: "hi"))) as? [String: Any])
        object["photoThumb"] = nil
        let m = try JSONDecoder().decode(ChatMessage.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(m.photoThumb == nil && m.text == "hi")
    }
}

struct BarcodeNameTests {
    @Test func shoutedNamesAreTidiedAndRenamesReachTheSavedFood() throws {
        #expect(BarcodeResult.tidy("PROTEIN SHAKE") == "Protein Shake")
        #expect(BarcodeResult.tidy("Sparkling Ice Noix de Coco et Ananas") == "Sparkling Ice Noix de Coco et Ananas")
        let r = try BarcodeResult(.object(["status": .string("found"), "barcode": .string("0016571951603"),
            "product": .object(["name": .string("Sparkling Ice Noix de Coco et Ananas")]),
            "food": .object(["name": .string("Sparkling Ice Noix de Coco et Ananas"), "basis_unit": .string("mL")])]))
        let renamed = r.renamed("Sparkling Ice Coconut Pineapple")
        #expect(renamed.name == "Sparkling Ice Coconut Pineapple" && renamed.food["name"].string == "Sparkling Ice Coconut Pineapple")
        #expect(renamed.code == r.code)
    }
}

struct BarcodeAmountTests {
    @Test func packageSizeIsReadInTheFoodsOwnUnitOnly() {
        #expect(BarcodeResult.packageAmount("355 mL", unit: "mL") == 355)
        #expect(BarcodeResult.packageAmount("12 x 355 ml", unit: "mL") == 355)
        #expect(BarcodeResult.packageAmount("1.75 L", unit: "mL") == 1750)
        #expect(BarcodeResult.packageAmount("500g", unit: "g") == 500)
        #expect(BarcodeResult.packageAmount("355 mL", unit: "g") == nil)   // never convert mL to g
        #expect(BarcodeResult.packageAmount("", unit: "g") == nil)
    }

    @Test func nutrientsScaleToTheChosenAmount() throws {
        let r = try BarcodeResult(.object(["status": .string("found"), "barcode": .string("0001"),
            "product": .object(["name": .string("Shake"), "quantity": .string("325 mL")]),
            "food": .object(["name": .string("Shake"), "basis_unit": .string("mL")]),
            "label": .object(["rows": .array([.object(["key": .string("protein_g"), "per_100": .number(9.23)])])])]))
        #expect(r.packageAmount == 325)
        #expect(abs((r.nutrient("protein_g", amount: 325) ?? 0) - 30) < 0.01)
    }
}
