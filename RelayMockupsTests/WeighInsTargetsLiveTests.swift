import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct WeighInsTargetsLiveTests {
    private var time: Date { LiveMapper.date("2026-10-09 23:42:09")! }
    private var targets: FoodModel.Targets { .init(kcal: 2200, protein: 185, proteinFloor: 170, carbs: 230, fat: 70) }
    private func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
    private func row(_ id: String, at: String = "2026-10-09 09:00", pounds: Double = 210.5,
                     revision: Int = 1, state: String = "confirmed", request: String = "") -> JSONValue {
        .object(["id": .string(id), "measuredAt": .string(at), "date": .string(String(at.prefix(10))),
                 "pounds": .number(pounds), "revision": .number(Double(revision)),
                 "state": .string(state), "request_id": .string(request)])
    }
    private func body(_ rows: [JSONValue]) -> JSONValue {
        .object(["appWeighIns": .object(["status": .string("available"), "records": .array(rows)])])
    }
    private func rig() async -> (AppStore, WeighTargetsTransport) {
        let transport = WeighTargetsTransport()
        let live = LiveStore(transport: transport, vault: WeighTargetsVault(), credentials: WeighTargetsCredentials(),
            connectivity: nil, cacheDirectory: FileManager.default.temporaryDirectory.appending(path: "weigh-target-tests-" + UUID().uuidString),
            legacyCacheFile: nil, observeLifecycle: false)
        await live.refresh()
        return (AppStore(usesLiveData: true, persists: false, liveStore: live), transport)
    }
    private func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<300 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(predicate(), "Writer did not settle within three seconds")
    }

    @Test func weighInShapeAndDeterministicRequestIdentity() throws {
        let entry = WeighIn(day: "2026-10-09", time: time, weight: 210.5)
        let write = LiveWrite.weighIn(entry)
        let command = try #require(LiveCommands.build(write).first)
        let wire = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(command))
        #expect(write.requestID == "life-weigh-" + entry.id.uuidString.lowercased())
        #expect(write.requestID == LiveWrite.weighIn(entry).requestID)
        #expect(wire["resource"] == .string("weigh-ins") && wire["correction"] == .null)
        #expect(wire["payload"] == .object(["date": .string("2026-10-09"), "measured_at": .string("2026-10-09 23:42"),
            "pounds": .number(210.5), "source": .string("life-app")]))
    }

    @Test func createReadbackRefreshAndActivityUndoVoid() async throws {
        let (store, transport) = await rig()
        let applied = try ActionRegistry(store: store).perform(.weighIn(210.5))
        let write = try #require(applied.writes.first)
        try await waitUntil { store.liveWrites.first?.settled == true }
        store.liveWriter?.settle()
        LiveMapper.apply(store.live!.cache, to: store)
        store.liveWriter?.overlay()
        #expect(store.body.weighIns.count == 1)
        #expect(store.body.weighIns.first?.serverID != nil && store.body.weighIns.first?.revision == 1)
        #expect(applied.canUndo()) // Receipt metadata and mapping must not disable the activity Undo.
        applied.undo()
        try await waitUntil { store.liveWrites.first?.undoFinished == true }
        #expect(store.body.weighIns.isEmpty)
        let commands = await transport.commands
        #expect(commands.count == 2 && commands.first?.id == write.requestID)
        #expect(commands.last?.resource == "weigh-ins" && commands.last?.payload["void"] == .bool(true))
        #expect(commands.last?.correction?["expected_revision"] == .number(1))
        #expect(commands.last?.id != write.requestID)
    }

    @Test func removeUsesServerRevisionAndUndoRestoresWithNewRecord() async throws {
        let (store, transport) = await rig()
        let entry = WeighIn(serverID: "existing", revision: 4, day: "2026-10-09", time: time, weight: 210.5)
        store.body.weighIns = [entry]
        let applied = try ActionRegistry(store: store).perform(.removeWeighIn(entry.id))
        #expect(store.body.weighIns.isEmpty)
        try await waitUntil { store.liveWrites.first?.settled == true }
        let removal = try #require(await transport.commands.first)
        #expect(removal.resource == "weigh-ins" && removal.payload["void"] == .bool(true))
        #expect(removal.correction == LiveCommands.correction(id: "existing", revision: 4))
        applied.undo()
        try await waitUntil { store.liveWrites.first?.undoFinished == true }
        let restore = try #require(await transport.commands.last)
        #expect(restore.correction == nil && restore.payload["pounds"] == .number(210.5))
        #expect(restore.id != removal.id && store.body.weighIns.count == 1)
    }

    @Test func mapperSkipsVoidsKeepsPendingAndDeduplicatesRequests() {
        let store = AppStore(usesLiveData: true, persists: false)
        let pending = WeighIn(requestID: "pending", day: "2026-10-09", time: time, weight: 209)
        let acknowledged = WeighIn(requestID: "saved", day: "2026-10-09", time: time, weight: 210.5)
        let voided = WeighIn(requestID: "voided", day: "2026-10-09", time: time, weight: 211)
        store.body.weighIns = [pending, acknowledged, voided]
        var cache = ServiceCache()
        cache.body = body([row("saved-id", request: "saved"), row("void-id", state: "void", request: "voided")])
        LiveMapper.apply(cache, to: store)
        LiveMapper.apply(cache, to: store)
        #expect(store.body.weighIns.count == 2)
        #expect(store.body.weighIns.contains(pending))
        #expect(store.body.weighIns.first { $0.requestID == "saved" }?.id == acknowledged.id)
        #expect(store.body.weighIns.first { $0.requestID == "saved" }?.serverID == "saved-id")
        cache.body = .object(["appWeighIns": .object(["status": .string("unavailable"), "records": .array([])])])
        LiveMapper.apply(cache, to: store)
        #expect(store.body.weighIns.count == 2)
    }

    @Test func dailyWeightsUseLatestTimeAndAppRevisionTies() throws {
        let whoop = try json("""
        {"date":"2026-10-09","sleep_hours":7.5,"sleep_start":"2026-10-09 00:00","sleep_end":"2026-10-09 07:30",
        "stages_min":{"deep":90,"rem":120,"light":240,"awake":30},"hrv":48,"rhr":55,"recovery":82,"strain":12}
        """)
        var data = body([row("older", pounds: 211), row("tie-new", at: "2026-10-09 10:00", pounds: 209, revision: 3),
                         row("tie-old", at: "2026-10-09 10:00", pounds: 210),
                         row("void", at: "2026-10-09 23:59", pounds: 240, state: "void")]).object
        data["dailyLog"] = .object(["records": .array([.object(["date": .string("2026-10-09"), "pounds": .number(215)])])])
        data["scale"] = .object(["records": .array([row("scale", at: "2026-10-09 10:00", pounds: 212)])])
        #expect(LiveMapper.bodyDays([whoop], body: .object(data), steps: [:]).first?.weight == 209)
        data["scale"] = .object(["records": .array([row("scale", at: "2026-10-09 11:00", pounds: 208)])])
        #expect(LiveMapper.bodyDays([whoop], body: .object(data), steps: [:]).first?.weight == 208)
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache(); cache.body = .object(data)
        LiveMapper.apply(cache, to: store)
        #expect(store.body.weight(on: "2026-10-09") == 208)
        store.body.weighIns.append(WeighIn(day: "2026-10-09", time: time, weight: 207))
        #expect(store.body.weight(on: "2026-10-09") == 207)
        store.body.weighIns.removeLast()
        #expect(store.body.weight(on: "2026-10-09") == 208)
    }

    @Test func targetsShapeLocalApplyAndUndoMetadata() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let before = store.food.targets
        store.food.targetsSource = "workbook"
        let applied = try ActionRegistry(store: store).perform(.target(.init(old: before, new: targets)))
        let command = try #require(applied.writes.first.flatMap { LiveCommands.build($0).first })
        #expect(command.resource == "targets" && command.correction == nil)
        #expect(command.payload == .object(["effective_date": .string(JSONValue.personDay(store.clock.now)),
            "kcal": .number(2200), "protein_g": .number(185), "protein_floor_g": .number(170),
            "carbs_g": .number(230), "fat_g": .number(70), "reason": .string("Changed in Eden"),
            "schedule": .null]))
        #expect(store.food.targets == targets && store.food.targetsSource == "app")
        applied.undo()
        #expect(store.food.targets == before && store.food.targetsSource == "workbook" && store.food.effectiveDate == nil)
    }

    @Test func targetsSavedAndUndoVoidsRatherThanCorrectingWorkbook() async throws {
        let (store, transport) = await rig()
        let before = store.food.targets
        let applied = try ActionRegistry(store: store).perform(.target(.init(old: before, new: targets)))
        try await waitUntil { store.liveWrites.first?.settled == true }
        store.liveExtras.merge(await LiveMapper.fetchExtras(store.live!))
        LiveMapper.apply(store.live!.cache, to: store)
        store.liveWriter?.overlay()
        #expect(store.food.targets == targets && applied.canUndo())
        applied.undo()
        try await waitUntil { store.liveWrites.first?.undoFinished == true }
        let commands = await transport.commands
        #expect(commands.count == 2)
        #expect(commands.last?.resource == "targets" && commands.last?.payload["void"] == .bool(true))
        #expect(commands.last?.correction?["expected_revision"] == .number(1))
        #expect(store.food.targets == before)
    }

    @Test func pendingWritesSurviveRefreshAndImmediateUndoCancelsSending() async throws {
        let (store, transport) = await rig()
        let registry = ActionRegistry(store: store)
        let target = try registry.perform(.target(.init(old: store.food.targets, new: targets)))
        let weight = try registry.perform(.weighIn(210.5))
        var stale = ServiceCache()
        stale.workspace = try json("""
        {"summary":{"targets":{"kcal":2000,"protein_g":180,"protein_floor_g":170,"source":"workbook"}}}
        """)
        stale.body = body([])
        LiveMapper.apply(stale, to: store)
        store.liveWriter?.overlay()
        #expect(store.food.targets == targets && store.food.targetsSource == "app")
        #expect(store.body.weighIns.count == 1 && weight.canUndo() && target.canUndo())
        weight.undo(); target.undo()
        try await waitUntil { store.liveWrites.allSatisfy(\.undoFinished) }
        #expect(await transport.commands.isEmpty)
        #expect(store.body.weighIns.isEmpty)
    }

    @Test func optionalMacrosStayAbsentAndInclusiveBoundsAreAccepted() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let registry = ActionRegistry(store: store)
        var changed = store.food.targets
        changed.kcal = 800; changed.protein = 0; changed.proteinFloor = 0
        let applied = try registry.perform(.target(.init(old: store.food.targets, new: changed)))
        let command = try #require(applied.writes.first.flatMap { LiveCommands.build($0).first })
        #expect(command.payload["carbs_g"] == .null && command.payload["fat_g"] == .null)
        applied.undo()
        let maximum = FoodModel.Targets(kcal: 6000, protein: 500, proteinFloor: 500, carbs: 1000, fat: 1000)
        let maxChange = try registry.perform(.target(.init(old: store.food.targets, new: maximum)))
        #expect(store.food.targets == maximum)
        maxChange.undo()
        for pounds in [50.0, 700.0] {
            let weight = try registry.perform(.weighIn(pounds))
            #expect(weight.writes.first?.resource == "weigh-ins")
            weight.undo()
        }
        let zeroMacros = FoodModel.Targets(kcal: 800, protein: 0, proteinFloor: 0, carbs: 0, fat: 0)
        let explicit = try registry.perform(.target(.init(old: store.food.targets, new: zeroMacros)))
        let payload = try #require(explicit.writes.first.flatMap { LiveCommands.build($0).first?.payload })
        #expect(payload["carbs_g"] == .number(0) && payload["fat_g"] == .number(0))
    }

    @Test func invalidLiveValuesRefuseBeforeAnyMutation() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let registry = ActionRegistry(store: store), before = store.food.targets
        var invalid: [FoodModel.Targets] = []
        for key in [\FoodModel.Targets.kcal, \.protein, \.proteinFloor, \.carbs, \.fat] {
            for value in [-1.0, 6001, .infinity, .nan] {
                var changed = targets; changed[keyPath: key] = value; invalid.append(changed)
            }
        }
        var low = targets; low.kcal = 799; invalid.append(low)
        var floor = targets; floor.proteinFloor = floor.protein + 1; invalid.append(floor)
        for changed in invalid {
            #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.target(.init(old: before, new: changed))) }
        }
        for weight in [49.9, 700.1, .infinity, .nan] {
            #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.weighIn(weight)) }
        }
        #expect(store.food.targets == before && store.food.targetHistory.isEmpty && store.body.weighIns.isEmpty)
        #expect(store.liveWrites.isEmpty)
    }

    @Test func weeklyAcceptedWritesReasonAndKeptDoesNotWrite() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        let registry = ActionRegistry(store: store)
        let before = store.food.targets
        var record = CheckInRecord(day: store.todayKey, weekTitle: "Oct 2 – Oct 8", completeDays: 5,
            avgIntake: 2300, trendChange: -0.5, expenditure: 2550, oldKcal: before.kcal, newKcal: targets.kcal,
            accepted: true, reason: "Adjust carbs based on this week's intake and weight trend.")
        let applied = try registry.perform(.weeklyCheckIn(record: record, targets: targets))
        let command = try #require(applied.writes.first.flatMap { LiveCommands.build($0).first })
        #expect(command.resource == "targets" && command.payload["reason"] == .string(record.reason!))
        #expect(store.food.targets == targets && store.food.checkInRecords.count == 1)
        applied.undo()
        #expect(store.food.targets == before && store.food.checkInRecords.isEmpty && store.food.weeklyCheckIns.isEmpty)
        var invalid = targets; invalid.proteinFloor = 501
        #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.weeklyCheckIn(record: record, targets: invalid)) }
        #expect(store.food.checkInRecords.isEmpty)
        record.reason = String(repeating: "x", count: 301)
        #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.weeklyCheckIn(record: record, targets: targets)) }
        record.accepted = false
        #expect(throws: ActionRegistry.Failure.self) { try registry.perform(.weeklyCheckIn(record: record, targets: targets)) }
        #expect(try registry.perform(.weeklyCheckIn(record: record, targets: nil)).writes.isEmpty)
    }

    @Test func targetSourceDateMacrosMapAndOldJSONDecodes() throws {
        let store = AppStore(usesLiveData: true, persists: false)
        var cache = ServiceCache()
        cache.workspace = try json("""
        {"summary":{"targets":{"kcal":2200,"protein_g":185,"protein_floor_g":170,"carbs_g":230,"fat_g":70,
        "source":"app","effective_date":"2026-10-09","record_id":"target"}}}
        """)
        LiveMapper.apply(cache, to: store)
        #expect(store.food.targets == targets && store.food.targetsSource == "app" && store.food.effectiveDate == "2026-10-09")
        let saved = try JSONDecoder().decode(FoodModel.Data.self, from: JSONEncoder().encode(store.food.data))
        #expect(saved.targetsSource == "app" && saved.effectiveDate == "2026-10-09")
        cache.workspace = try json("""
        {"summary":{"targets":{"kcal":2000,"protein_g":190,"protein_floor_g":180,"source":"workbook","effective_date":null}}}
        """)
        LiveMapper.apply(cache, to: store)
        #expect(store.food.targetsSource == "workbook" && store.food.effectiveDate == nil)
        #expect(store.food.targets.carbs == 0 && store.food.targets.fat == 0)
        let oldWeigh = Data(#"{"id":"01234567-89AB-CDEF-0123-456789ABCDEF","day":"2026-10-09","time":0,"weight":210.5}"#.utf8)
        let entry = try JSONDecoder().decode(WeighIn.self, from: oldWeigh)
        #expect(entry.weight == 210.5 && entry.serverID == nil && entry.revision == nil && entry.requestID == nil)
        let oldFood = Data(#"{"entries":[],"targets":{"kcal":2000,"protein":190,"proteinFloor":180,"carbs":200,"fat":70},"trust":{},"savedMeals":[],"weeklyCheckIns":{}}"#.utf8)
        let food = try JSONDecoder().decode(FoodModel.Data.self, from: oldFood)
        store.food.load(food)
        #expect(store.food.targets.kcal == 2000 && store.food.targetsSource == nil && store.food.effectiveDate == nil)
    }

    @Test func sampleWeighInsTargetsAndWeeklyRemainLocal() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        let registry = ActionRegistry(store: store)
        let weight = try registry.perform(.weighIn(40)) // Preserve Life A's existing positive-only validation.
        let entry = try #require(store.body.weighIns.last)
        #expect(weight.writes.isEmpty && entry.requestID == nil)
        weight.undo()
        #expect(!store.body.weighIns.contains { $0.id == entry.id })
        let before = store.food.targets
        var changed = before; changed.kcal = 700
        let target = try registry.perform(.target(.init(old: before, new: changed)))
        #expect(target.writes.isEmpty && store.food.targets == changed)
        target.undo()
        #expect(store.food.targets == before && store.liveWriter == nil)
        let record = CheckInRecord(day: store.todayKey, weekTitle: "Oct 2 – Oct 8", completeDays: 5,
            avgIntake: 2300, trendChange: -0.5, expenditure: 2550, oldKcal: before.kcal, newKcal: changed.kcal, accepted: true)
        let weekly = try registry.perform(.weeklyCheckIn(record: record, targets: changed))
        #expect(weekly.writes.isEmpty && store.food.targets == changed)
        weekly.undo()
        #expect(store.food.targets == before)
    }
}

private actor WeighTargetsTransport: HTTPTransport {
    var commands: [ServiceCommand] = []
    private var records: [String: JSONValue] = [:]
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        var value: JSONValue = .object([:])
        let environment: JSONValue = .object(["name": .string("PRODUCTION"), "workbook": .string(LiveStore.workbook), "writesEnabled": .bool(true)])
        if path == "/api/commands" {
            let command = try JSONDecoder().decode(ServiceCommand.self, from: request.httpBody!)
            commands.append(command)
            let id = command.correction?["id"].string ?? "record-\(commands.count)"
            let revision = (command.correction?["expected_revision"].number ?? 0) + 1
            var record = command.payload.object
            record["id"] = .string(id); record["revision"] = .number(revision)
            record["request_id"] = .string(command.id); record["state"] = .string(command.payload["void"].bool ? "void" : "confirmed")
            record["measuredAt"] = record["measured_at"]
            records[command.resource + "/" + id] = .object(record)
            value = .object(["entryId": .string(id), "revision": .number(revision), "status": .string("saved"), "record": .object(record)])
        } else if path.hasPrefix("/api/records/") {
            value = .object(["record": records[String(path.dropFirst("/api/records/".count))] ?? .null])
        } else if path == "/api/native/body" {
            value = .object(["appWeighIns": .object(["status": .string("available"),
                "records": .array(records.filter { $0.key.hasPrefix("weigh-ins/") }.map(\.value))])])
        } else if path == "/api/targets/history" {
            value = .object(["records": .array(records.filter { $0.key.hasPrefix("targets/") }.map(\.value))])
        } else if path == "/api/workspace" {
            var summary: [String: JSONValue] = [:]
            if let target = records.first(where: { $0.key.hasPrefix("targets/") && $0.value["state"].string != "void" })?.value {
                var fields = target.object; fields["source"] = .string("app"); fields["record_id"] = target["id"]
                summary["targets"] = .object(fields)
            }
            value = .object(["environment": environment, "summary": .object(summary)])
        } else if path == "/api/native/training" { value = .object(["environment": environment, "records": .array([])]) }
        return (try JSONEncoder().encode(value), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct WeighTargetsVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "test-cookie", csrf: "test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct WeighTargetsCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}

struct SupplementNameTests {
    @Test func everydayNamesFindTheProduct() {
        let mag = SupplementNames.aliases(name: "Webber Naturals magnesium bisglycinate", code: "MAG")
        #expect(mag.contains("magnesium") && mag.contains("mag"))
        let d = SupplementNames.aliases(name: "Webber Naturals D3 softgel", code: "D3")
        #expect(d.contains("vitamin d") && d.contains("d3"))
        let b = SupplementNames.aliases(name: "Webber Naturals B12 gummy", code: "B12")
        #expect(b.contains("b12") && b.contains("vitamin b12"))
        // Brand words alone never become aliases (they'd match every Webber product).
        #expect(!mag.contains("webber") && !mag.contains("naturals"))
    }

    @MainActor @Test func matcherFindsMagnesiumAndUsesTheDefaultDose() {
        let sups = [Supplement(id: "MAG", name: "Webber Naturals magnesium bisglycinate", dose: "1 capsule", timing: "",
                               aliases: SupplementNames.aliases(name: "Webber Naturals magnesium bisglycinate", code: "MAG")),
                    Supplement(id: "B12", name: "Webber Naturals B12 gummy", dose: "1 gummy", timing: "",
                               aliases: SupplementNames.aliases(name: "Webber Naturals B12 gummy", code: "B12"))]
        let parse = Matcher.parse("I took magnesium and vitamin b12", supplements: sups)
        #expect(Set(parse.supplements.map(\.supplement.id)) == ["MAG", "B12"])
    }
}
