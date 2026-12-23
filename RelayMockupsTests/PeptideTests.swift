import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct PeptideTests {
    private var plan: PeptidePlan { .init(id: "Retatrutide", product: "Retatrutide", doseMg: 2, weekdays: [7], timing: "evening") }
    private var vial: PeptideVial { .init(id: "vial-1", serverID: "vial-1", revision: 3, product: "Retatrutide", strengthMg: 10, waterML: 2, mixedOn: "2026-09-27", dosesBeforeTracking: 1) }
    private func date(_ text: String) -> Date { LiveMapper.date(text)! }
    private func dose(_ day: String = "2026-10-04", site: String = "Left thigh", amount: Double = 2) -> PeptideDose {
        .init(product: "Retatrutide", amountMg: amount, site: site, vialID: "vial-1", drawML: 0.4, day: day, time: date(day + " 19:42"))
    }
    private func store(live: Bool = false) -> AppStore {
        let store = AppStore(usesLiveData: live, persists: false)
        store.settings.doseCalculator = true
        store.care.peptides = [plan]; store.care.vials = [vial]; store.care.peptideDoses = [dose()]
        return store
    }
    private func json(_ text: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }

    @Test func arithmeticUsesVialAndRecordedAmounts() throws {
        #expect(PeptideMath.concentration(vial) == 5)
        let draw = try #require(PeptideMath.drawML(2, vial))
        #expect(draw == 0.4 && PeptideMath.syringeUnits(draw) == 40)
        #expect(String(format: "%.2f", draw) == "0.40")
        #expect(PeptideMath.mgUsed(vial, doses: [dose()], planDose: 2) == 4)
        #expect(PeptideMath.mgUsed(vial, doses: [dose()]) == 2)
        #expect(PeptideMath.dosesLeft(vial, doses: [dose()], doseMg: 2) == 3)
        #expect(PeptideMath.dosesLeft(vial, doses: [dose(amount: 20)], doseMg: 2) == 0)
        #expect(PeptideMath.dosesLeft(vial, doses: [], doseMg: 0) == 0)
        var invalid = vial; invalid.waterML = 0
        #expect(PeptideMath.drawML(2, invalid) == nil)
        #expect(PeptideMath.drawML(.nan, vial) == nil)
        var other = vial; other.id = "other"; other.serverID = "other"
        #expect(PeptideMath.mgUsed(other, doses: [dose()], planDose: 2) == 2)
        var newer = vial; newer.id = "vial-2"; newer.mixedOn = "2026-10-11"
        #expect(PeptideMath.activeVial(plan.product, vials: [vial, newer])?.id == "vial-2")
        newer.finishedOn = "2026-10-11"
        #expect(PeptideMath.activeVial(plan.product, vials: [newer, vial])?.id == vial.id)
    }

    @Test func sitesUseNeverUsedThenLeastRecent() {
        #expect(PeptideSites.next(after: []) == "Left belly")
        #expect(PeptideSites.next(after: [dose("2026-10-01", site: "Left belly"), dose("2026-10-02", site: "Right belly")]) == "Left thigh")
        var history = PeptideSites.all.enumerated().map { dose("2026-10-0\($0.offset + 1)", site: $0.element) }
        history.append(dose("2026-10-10", site: "Left belly"))
        #expect(PeptideSites.next(after: Array(history.reversed())) == "Right belly")
    }

    @Test func sundayScheduleDueTakenOverdueAndNextWeek() {
        #expect(PeptideSchedule.isDue(plan, doses: [], today: "2026-10-11"))
        #expect(PeptideSchedule.nextDue(plan, doses: [], today: "2026-10-11") == "2026-10-11")
        #expect(!PeptideSchedule.isDue(plan, doses: [dose("2026-10-11")], today: "2026-10-11"))
        #expect(PeptideSchedule.nextDue(plan, doses: [dose("2026-10-11")], today: "2026-10-11") == "2026-10-18")
        #expect(PeptideSchedule.nextDue(plan, doses: [dose()], today: "2026-10-12") == "2026-10-11")
        #expect(!PeptideSchedule.isDue(plan, doses: [], today: "2026-10-12"))
        #expect(PeptideSchedule.nextDue(plan, doses: [dose("2026-10-12")], today: "2026-10-13") == "2026-10-18")
        var multi = plan; multi.weekdays = [1, 7]
        #expect(PeptideSchedule.nextDue(multi, doses: [dose("2026-10-11")], today: "2026-10-12") == "2026-10-12")
        multi.weekdays = []
        #expect(PeptideSchedule.nextDue(multi, doses: [], today: "2026-10-11") == nil)
    }

    @Test func mapsWorkspaceAndCareWithoutDroppingUnsentOrDuplicatingReceipts() throws {
        let store = store(live: true)
        var unsent = dose("2026-10-10"); unsent.requestID = "local-request"
        store.care.peptideDoses = [unsent]
        var localVial = vial; localVial.id = "local-vial"; localVial.serverID = nil; localVial.requestID = "local-vial-request"
        store.care.vials = [localVial]
        store.liveExtras.care = try json(#"""
        {"planItems":[
          {"id":"plan-1","revision":4,"state":"confirmed","kind":"peptide","title":"Retatrutide","product_id":"Retatrutide","schedule":{"type":"weekdays","days":[7]},"detail":"2 mg · evening"},
          {"id":"plan-void","state":"void","kind":"peptide","title":"Removed"},
          {"id":"plan-pending","state":"pending","kind":"peptide","title":"Unconfirmed"},
          {"id":"habit","state":"confirmed","kind":"habit","title":"Walk"}]}
        """#)
        var cache = ServiceCache()
        cache.workspace = try json(#"""
        {"records":{"peptide-vials":[
          {"id":"vial-1","revision":3,"request_id":"mix-request","state":"confirmed","product":"Retatrutide","strength_mg":10,"water_ml":2,"mixed_on":"2026-09-27","doses_before_tracking":1},
          {"id":"void-vial","state":"void","product":"Retatrutide","strength_mg":10,"water_ml":2,"mixed_on":"2026-10-10"}],
        "peptides":[
          {"id":"dose-1","revision":2,"request_id":"dose-request","state":"confirmed","date":"2026-10-04","time":"19:42","product":"Retatrutide","amount":2,"unit":"mg","route":"subcutaneous","site":"Left thigh","vial_id":"vial-1","draw_ml":0.4,"consumed":true},
          {"id":"dose-void","state":"void","date":"2026-10-04","time":"19:42","product":"Retatrutide","amount":2,"unit":"mg","consumed":true},
          {"id":"not-taken","date":"2026-10-04","product":"Retatrutide","amount":2,"unit":"mg","consumed":false},
          {"id":"no-product","date":"2026-10-04","amount":2,"unit":"mg","consumed":true}]}}
        """#)
        LiveMapper.apply(cache, to: store)
        #expect(store.care.peptides.count == 1 && store.care.peptides[0].doseMg == 2)
        #expect(store.care.peptides[0].weekdays == [7] && store.care.peptides[0].timing == "evening")
        #expect(store.care.commandments == ["Walk"])
        #expect(store.care.vials.count == 2 && store.care.vials.contains(localVial))
        #expect(store.care.peptideDoses.count == 2 && store.care.peptideDoses.contains(unsent))
        let mapped = try #require(store.care.peptideDoses.first { $0.serverID == "dose-1" })
        #expect(mapped.amountMg == 2 && mapped.drawML == 0.4 && mapped.site == "Left thigh")
        #expect(PeptideSchedule.format(mapped.time, "HH:mm") == "19:42")
        var receipt = mapped.payload.object; receipt["id"] = .string("receipt"); receipt["request_id"] = .string("local-request")
        cache.workspace = .object(["records": .object(["peptides": .array([.object(receipt)])])])
        LiveMapper.apply(cache, to: store)
        #expect(store.care.peptideDoses.count == 1 && store.care.peptideDoses[0].id == unsent.id)
        var micro = mapped.payload.object; micro["amount"] = .number(2000); micro["unit"] = .string("mcg")
        #expect(LiveMapper.peptideDose(.object(micro), vials: [vial])?.amountMg == 2)
        micro["amount"] = .number(0.4); micro["unit"] = .string("mL")
        #expect(LiveMapper.peptideDose(.object(micro), vials: [vial])?.amountMg == 2)
        #expect(LiveMapper.peptideDose(.object(micro), vials: []) == nil)
        let daily = try #require(LiveMapper.peptidePlan(try json(#"{"title":"Example","schedule":{"type":"daily"},"detail":"2 mg"}"#)))
        #expect(daily.weekdays == Array(1...7) && daily.timing.isEmpty)
    }

    @Test func oldSavedCareDecodesWithEmptyPeptides() throws {
        let model = store().care
        let data = try JSONEncoder.proto.encode(model.data)
        let restored = try JSONDecoder.proto.decode(CareModel.Data.self, from: data)
        #expect(restored.peptides == model.peptides && restored.peptideDoses == model.peptideDoses && restored.vials == model.vials)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "peptides"); object.removeValue(forKey: "peptideDoses"); object.removeValue(forKey: "vials")
        model.load(try JSONDecoder.proto.decode(CareModel.Data.self, from: JSONSerialization.data(withJSONObject: object)))
        #expect(model.peptides.isEmpty && model.peptideDoses.isEmpty && model.vials.isEmpty)
    }

    @Test func logAndDeleteBuildWritesAndUndo() throws {
        let store = store(live: true), actions = ActionRegistry(store: store)
        let old = store.care.peptideDoses
        let logged = try actions.perform(.logPeptide(product: "Retatrutide", amountMg: nil, site: "Left thigh"))
        let write = try #require(logged.writes.first)
        let command = try #require(LiveCommands.build(write).first)
        #expect(command.resource == "peptides")
        #expect(command.payload["amount"] == .number(2) && command.payload["unit"] == .string("mg"))
        #expect(command.payload["site"] == .string("Left thigh") && command.payload["vial_id"] == .string("vial-1"))
        #expect(command.payload["draw_ml"] == .number(0.4) && command.payload["consumed"] == .bool(true))
        #expect(command.payload["route"] == .string("subcutaneous") && command.payload["evidence"] == .string("Logged in Life"))
        let new = try #require(store.care.peptideDoses.last)
        let removal = try actions.perform(.removePeptideDose(new.id))
        #expect(removal.writes.first?.removal == true && store.care.peptideDoses == old)
        removal.undo(); #expect(store.care.peptideDoses.contains(new))
        logged.undo(); #expect(store.care.peptideDoses == old)
        #expect(throws: ActionRegistry.Failure.self) { try actions.perform(.logPeptide(product: "Retatrutide", amountMg: -1, site: nil)) }
    }

    @Test func mixFinishesOldCreatesNewAndUndoRestoresBoth() throws {
        let store = store(live: true), actions = ActionRegistry(store: store)
        let before = store.care.vials
        let applied = try actions.perform(.mixVial(product: "Retatrutide", strengthMg: 10, waterML: 2, dosesBefore: 0))
        #expect(applied.writes.count == 2 && store.care.vials.count == 2)
        let finish = try #require(LiveCommands.build(applied.writes[0]).first)
        #expect(finish.correction?["id"] == .string("vial-1") && finish.correction?["expected_revision"] == .number(3))
        #expect(finish.payload["finished_on"] == .string(PeptideSchedule.day(store.clock.now)))
        let create = try #require(LiveCommands.build(applied.writes[1]).first)
        #expect(create.correction == nil && create.resource == "peptide-vials")
        #expect(create.payload["mixed_on"] == .string(PeptideSchedule.day(store.clock.now)))
        #expect(store.care.activeVial("Retatrutide")?.id != vial.id)
        applied.undo(); #expect(store.care.vials == before)
        #expect(throws: ActionRegistry.Failure.self) { try actions.perform(.mixVial(product: "Retatrutide", strengthMg: 10, waterML: 0, dosesBefore: 0)) }
    }

    @Test func planPayloadChangesAndUndo() throws {
        let store = store(live: true); store.care.peptides = []
        let actions = ActionRegistry(store: store)
        let applied = try actions.perform(.peptidePlan(.init(action: .add, product: "Retatrutide", doseMg: 2, weekdays: [7], timing: "evening")))
        let command = try #require(applied.writes.first.flatMap { LiveCommands.build($0).first })
        #expect(command.resource == "plan-items" && command.payload["kind"] == .string("peptide"))
        #expect(command.payload["title"] == .string("Retatrutide") && command.payload["product_id"] == .string("Retatrutide"))
        #expect(command.payload["detail"] == .string("2 mg · evening") && command.payload["confirmed_by_user"] == .bool(true))
        #expect(command.payload["schedule"] == .object(["type": .string("weekdays"), "days": .array([.number(7)])]))
        let changed = try actions.perform(.peptidePlan(.init(action: .change, product: "Retatrutide", doseMg: 3)))
        #expect(store.care.peptides[0].doseMg == 3 && changed.writes.first?.previousRequestID == applied.writes.first?.requestID)
        changed.undo(); #expect(store.care.peptides[0].doseMg == 2)
        applied.undo(); #expect(store.care.peptides.isEmpty)
    }

    @Test func receiptsAndRefreshOverlaysKeepVialAndDoseIdentity() throws {
        let care = CareModel()
        var local = vial; local.id = UUID().uuidString; local.serverID = nil; local.requestID = "mix-local"
        care.vials = [local]
        var injection = dose(); injection.vialID = local.id; injection.requestID = "dose-local"
        care.peptideDoses = [injection]
        let mix = LiveWrite(requestID: "mix-local", target: "peptide-vial:" + local.id, content: .record(resource: "peptide-vials", payload: local.payload))
        care.stampPeptide(mix, serverID: "saved-vial", revision: 1)
        #expect(care.vials[0].id == "saved-vial" && care.peptideDoses[0].vialID == "saved-vial")
        let log = LiveWrite(requestID: "dose-local", target: "peptide:" + injection.id.uuidString, content: .record(resource: "peptides", payload: care.peptideDoses[0].payload))
        care.stampPeptide(log, serverID: "saved-dose", revision: 2)
        #expect(care.peptideDoses[0].serverID == "saved-dose" && care.peptideDoses[0].revision == 2)
        care.removePeptide(log, serverID: "saved-dose"); #expect(care.peptideDoses.isEmpty)
        care.restorePeptide(log); #expect(care.peptideDoses[0].id == injection.id)
    }

    @Test func remindersUseTorontoDueDaysAndActualIntakes() throws {
        let now = date("2026-10-11 10:00")
        var snapshot = CareReminderSnapshot(enabled: true, plans: [plan], doses: [dose()], vials: [vial])
        let sunday = try #require(CareReminders.plan(snapshot, now: now).first { $0.id == "care.peptide.2026-10-11.Retatrutide" })
        #expect(PeptideSchedule.format(sunday.fireDate, "HH:mm") == "19:00" && sunday.title == "Retatrutide tonight")
        #expect(sunday.body == "2 mg · suggested site: Left belly · 3 doses left in this vial")
        #expect(CareReminders.plan(snapshot, now: now).allSatisfy { PeptideSchedule.day($0.fireDate) <= "2026-10-18" })
        snapshot.doses.append(dose("2026-10-11"))
        #expect(!CareReminders.plan(snapshot, now: now).contains { $0.id == sunday.id })
        snapshot.enabled = false; #expect(CareReminders.plan(snapshot, now: now).isEmpty)
        snapshot.enabled = true; snapshot.plans = []
        snapshot.supplements = [.init(id: "mag", name: "Magnesium", dose: "", timing: "", aliases: []), .init(id: "creatine", name: "Creatine", dose: "", timing: "", aliases: [])]
        let supplement = try #require(CareReminders.plan(snapshot, now: now).first)
        #expect(supplement.id == "care.supps.2026-10-11.1200" && supplement.body == "Not ticked yet: Magnesium, Creatine")
        #expect(PeptideSchedule.format(supplement.fireDate, "HH:mm") == "20:00")
        snapshot.supplementDoses = snapshot.supplements.map { .init(supplementID: $0.id, day: "2026-10-11", time: now, dose: "") }
        #expect(CareReminders.plan(snapshot, now: now).map(\.id) == ["care.supps.2026-10-12.1200"])
        snapshot.supplementDoses = []
        #expect(CareReminders.plan(snapshot, now: date("2026-10-11 20:01")).map(\.id) == ["care.supps.2026-10-12.1200"])
    }

    @Test func coachShowsApprovalAndStateAndRejectsUnknownProduct() throws {
        let store = store(), runner = ToolRunner(store: store)
        let outcome = runner.run(name: "propose_peptide_dose", arguments: #"{"product":"Retatrutide","site":"Left thigh","user_statement":"took my reta left thigh"}"#)
        let card = try #require(outcome.blocks.first?.proposal)
        #expect(outcome.ok && card.kind == .log && card.status == .pending && !card.autoSave)
        #expect(card.payload == .logPeptide(product: "Retatrutide", amountMg: 2, site: "Left thigh"))
        #expect(card.lines.map(\.amount) == ["2 mg", "Left thigh", "0.40 mL (40 units)"])
        #expect(store.care.peptideDoses.count == 1)
        let unknown = runner.run(name: "propose_peptide_dose", arguments: #"{"product":"Unknown","user_statement":"took it"}"#)
        #expect(!unknown.ok && unknown.output.contains("Retatrutide"))
        let result = try json(runner.run(name: "get_care", arguments: "{}").output)
        #expect(result["peptides"].array.first?["vial"]["draw_ml_per_dose"] == .number(0.4))
        let change = runner.run(name: "propose_peptide_plan", arguments: #"{"action":"change","product":"Retatrutide","dose_mg":3}"#)
        #expect(change.ok && change.blocks.first?.proposal?.kind == .plan)
        #expect(AppAction.removePeptideDose(UUID()).grAlwaysAsks)
        #expect(AppAction.peptidePlan(.init(action: .remove, product: "Retatrutide")).grAlwaysAsks)
        store.chat.guardrails.set(.plan, .tell)
        #expect(store.chat.guarded(outcome).blocks.first?.proposal?.status == .pending)
    }

    @Test func localAliasesAreNarrowAndScreenRoutesToCare() throws {
        let store = store()
        for text in ["took my reta", "took retatrutide left thigh", "injected retat", "did my reta", "took reta 2 mg"] {
            #expect(store.chat.localLog(text)?.payload.grAreas == [.plan])
        }
        for text in ["should I take reta?", "I didn't take reta", "took my reta yesterday", "took reta and eggs", "took reta 4", "took my ret"] {
            #expect(PeptideMatcher.match(text, plans: [plan]) == nil)
        }
        #expect(PeptideMatcher.match("took my reta", plans: []) == nil)
        var destination: LTShell.CoachDestination?
        _ = try LTShell.route(.init(screen: .peptides), store: store) { destination = $0 }
        #expect(destination == .peptides)
    }
}

@MainActor
struct PeptideLiveTests {
    private func waitUntil(_ step: Int = 0, _ predicate: () -> Bool) async throws {
        for _ in 0..<300 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(predicate(), "Peptide write did not settle at step \(step)")
    }
    private func remap(_ store: AppStore) async throws {
        let live = try #require(store.live)
        await live.refresh()
        store.liveExtras.care = try await live.foodRead("/api/care")
        store.liveWriter?.settle()
        LiveMapper.apply(live.cache, to: store)
        store.liveWriter?.overlay()
    }

    @Test func queuedVialLinksInjectionAndServerUndoRestoresPreviousVial() async throws {
        let transport = PeptideTransport()
        let directory = FileManager.default.temporaryDirectory.appending(path: "peptide-tests-" + UUID().uuidString)
        let live = LiveStore(transport: transport, vault: PeptideVault(), credentials: PeptideCredentials(), connectivity: nil,
                             cacheDirectory: directory, legacyCacheFile: nil, persistenceDebounce: .zero, observeLifecycle: false)
        await live.refresh()
        let store = AppStore(usesLiveData: true, persists: false, liveStore: live)
        store.settings.doseCalculator = true
        let actions = ActionRegistry(store: store)
        let setup = try actions.perform(.peptidePlan(.init(action: .add, product: "Retatrutide", doseMg: 2, weekdays: [7], timing: "evening")))
        let firstMix = try actions.perform(.mixVial(product: "Retatrutide", strengthMg: 10, waterML: 2, dosesBefore: 1))
        let logged = try actions.perform(.logPeptide(product: "Retatrutide", amountMg: nil, site: "Left thigh"))
        // All three actions happen before the first suspension: the injection begins with a local vial UUID.
        try await waitUntil(1) { store.liveWrites.count == 3 && store.liveWrites.allSatisfy(\.settled) }
        try await remap(store)
        let original = try #require(store.care.activeVial("Retatrutide"))
        let dose = try #require(store.care.peptideDoses.first)
        #expect(original.serverID != nil && original.id == original.serverID && dose.vialID == original.id)
        let commands = await transport.commands
        let injection = try #require(commands.first { $0.resource == "peptides" })
        #expect(injection.payload["vial_id"] == .string(original.id))
        #expect(PeptideMath.dosesLeft(original, doses: store.care.peptideDoses, doseMg: 2) == 3)
        #expect(logged.canUndo())

        let nextMix = try actions.perform(.mixVial(product: "Retatrutide", strengthMg: 10, waterML: 2, dosesBefore: 0))
        let nextIDs = Set(nextMix.writes.map(\.requestID))
        try await waitUntil(2) { store.liveWrites.filter { nextIDs.contains($0.requestID) }.allSatisfy(\.settled) }
        try await remap(store)
        #expect(store.care.vials.first { $0.id == original.id }?.finishedOn != nil)
        #expect(nextMix.canUndo()); nextMix.undo()
        try await waitUntil(3) { store.liveWrites.filter { nextIDs.contains($0.requestID) }.allSatisfy(\.undoFinished) }
        try await remap(store)
        #expect(store.care.vials.count == 1 && store.care.activeVial("Retatrutide")?.id == original.id)
        logged.undo()
        let logID = try #require(logged.writes.first?.requestID)
        try await waitUntil(4) { store.liveWrites.first { $0.requestID == logID }?.undoFinished == true }
        try await remap(store)
        #expect(store.care.peptideDoses.isEmpty)
        // This older create no longer owns the vial's revision after mixing and undoing another vial.
        #expect(!firstMix.canUndo())
        #expect(setup.canUndo()); setup.undo()
        let setupID = try #require(setup.writes.first?.requestID)
        try await waitUntil(5) { store.liveWrites.first { $0.requestID == setupID }?.undoFinished == true }
        try await remap(store)
        #expect(store.care.peptides.isEmpty)
        let finalCommands = await transport.commands
        #expect(finalCommands.contains { $0.resource == "peptides" && $0.payload["void"].bool })
    }
}

private actor PeptideTransport: HTTPTransport {
    var commands: [ServiceCommand] = []
    private var records: [String: [String: JSONValue]] = [:]
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        var value: JSONValue = .object([:])
        let environment: JSONValue = .object(["name": .string("PRODUCTION"), "workbook": .string(LiveStore.workbook), "writesEnabled": .bool(true)])
        if path == "/api/commands" {
            let command = try JSONDecoder().decode(ServiceCommand.self, from: request.httpBody!)
            commands.append(command)
            let id = command.correction?["id"].string ?? "peptide-record-\(commands.count)"
            let revision = command.correction?["expected_revision"].number ?? 0
            if command.correction != nil && records[command.resource]?[id]?["revision"].number != revision {
                return (Data(#"{"error":"revision conflict"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!)
            }
            var row = records[command.resource]?[id]?.object ?? [:]
            row.merge(command.payload.object) { _, new in new }
            row["id"] = .string(id); row["revision"] = .number(revision + 1)
            row["request_id"] = .string(command.id); row["state"] = .string(command.payload["void"].bool ? "void" : "confirmed")
            records[command.resource, default: [:]][id] = .object(row)
            value = .object(["entryId": .string(id), "revision": .number(revision + 1), "status": .string("saved"), "record": .object(row)])
        } else if path.hasPrefix("/api/records/") {
            let parts = path.split(separator: "/")
            value = .object(["record": records[String(parts[2])]?[String(parts[3])] ?? .null])
        } else if path == "/api/workspace" {
            let rows = records.mapValues { JSONValue.array(Array($0.values)) }
            value = .object(["environment": environment, "records": .object(rows.merging(["peptides": rows["peptides"] ?? .array([]), "peptide-vials": rows["peptide-vials"] ?? .array([])]) { _, new in new })])
        } else if path == "/api/care" {
            value = .object(["planItems": .array(Array((records["plan-items"] ?? [:]).values))])
        } else if path == "/api/native/training" {
            value = .object(["environment": environment, "records": .array([])])
        }
        return (try JSONEncoder().encode(value), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct PeptideVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "peptide-test-cookie", csrf: "peptide-test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct PeptideCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}
