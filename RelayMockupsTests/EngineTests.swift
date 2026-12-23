import Foundation
import Testing
@testable import RelayMockups

// Tool layer, block-spec decoding, proposals, number check and the model loop. No network: the loop runs
// against a fake transport.

@MainActor
private func freshStore() -> AppStore {
    let s = AppStore()
    s.seed()
    return s
}

private func json(_ s: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
}

private func args(_ o: [String: Any]) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self)
}

// MARK: Block specs

@MainActor
struct BlockSpecDecodingTests {
    @Test func chartSpecDefaultsAndLooseNames() throws {
        let s = try ChartSpec(args: ["metric": "resting heart rate", "range_days": "month"])
        #expect(s.metric == .rhr)
        #expect(s.days == 30)
        #expect(s.compare == .none)
        #expect(s.highlight == .latest)
        let f = try ChartSpec(args: ["metric": "kcal"])
        #expect(f.metric == .calories && f.days == 14)
    }

    @Test func chartSpecClampsAndParsesCompare() throws {
        let s = try ChartSpec(args: ["metric": "strain", "range_days": 500, "compare": "previous_period", "highlight": "MAX"])
        #expect(s.days == 60)
        #expect(s.compare == .previous_period)
        #expect(s.highlight == .max)
        #expect(try ChartSpec(args: ["metric": "sleep", "range_days": 1]).days == 3)
    }

    @Test func chartSpecRejectsUnknownMetric() {
        #expect(throws: EngineSpecError.unknownMetric("vibes")) { try ChartSpec(args: ["metric": "vibes"]) }
        #expect(throws: EngineSpecError.missing("metric")) { try ChartSpec(args: [:]) }
    }

    @Test func metricRowDedupesAndCaps() throws {
        let s = try MetricRowSpec(args: ["metrics": ["sleep", "hrv", "sleep", "rhr", "strain", "steps"], "day": "yesterday"],
                                  resolveDay: { $0 == "yesterday" ? "2026-10-06" : nil })
        #expect(s.metrics == [.sleep, .hrv, .rhr, .strain])
        #expect(s.day == "2026-10-06")
    }

    @Test func tableCapsAtThree() throws {
        let s = try TableSpec(args: ["metrics": ["strain", "recovery", "hrv", "rhr"], "range_days": 30])
        #expect(s.metrics.count == 3 && s.days == 30)
    }

    @Test func pageLinkShorthands() throws {
        let strain = try PageLinkSpec(args: ["page": "strain"], resolveDay: { _ in nil })
        #expect(strain.page == .metric && strain.metric == .strain)
        let weight = try PageLinkSpec(args: ["page": "weight"], resolveDay: { _ in nil })
        #expect(weight.page == .body)
        let food = try PageLinkSpec(args: ["page": "food_day", "day": ""], resolveDay: { _ in "2026-10-07" })
        #expect(food.page == .food_day && food.day == "2026-10-07")
        #expect(throws: EngineSpecError.missing("exercise")) { try PageLinkSpec(args: ["page": "exercise"], resolveDay: { _ in nil }) }
        #expect(throws: (any Error).self) { try PageLinkSpec(args: ["page": "nowhere"], resolveDay: { _ in nil }) }
    }

    @Test func blockSpecRoundTrips() throws {
        let p = Proposal(kind: .target, title: "New daily targets", rows: [.init(label: "Protein", old: "190 g", new: "200 g")],
                         payload: .target(TargetsChange(old: .init(), new: .init(kcal: 2000, protein: 200, proteinFloor: 180, carbs: 200, fat: 70))))
        let blocks: [BlockSpec] = [.chart(ChartSpec(metric: .strain, days: 30, compare: .normal, highlight: .max)),
                                   .metricRow(MetricRowSpec(metrics: [.sleep])), .table(TableSpec(metrics: [.hrv], days: 14)),
                                   .workout(WorkoutCardSpec(routine: "Upper A")), .page(PageLinkSpec(page: .exercise, exercise: "Bench Press")),
                                   .proposal(p)]
        let data = try JSONEncoder().encode(blocks)
        #expect(try JSONDecoder().decode([BlockSpec].self, from: data) == blocks)
    }
}

// MARK: Tools

@MainActor
struct ToolRunnerTests {
    @Test func toolSpecsAreNamespacedAndComplete() throws {
        let tools = EngineTools.toolsJSON(format: .namespaced)
        #expect(tools.count == 1)
        #expect(tools[0]["type"] as? String == "namespace")
        let names = (tools[0]["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        #expect(Set(names) == Set(EngineTools.allNames))
        #expect(EngineTools.toolsJSON(format: .flat).count == EngineTools.allNames.count)
    }

    @Test func todaySummaryReadsTheStore() {
        let store = freshStore()
        let out = ToolRunner(store: store).run(name: "life.get_today_summary", arguments: "{}")
        #expect(out.ok)
        let o = json(out.output)
        let food = o["food"] as? [String: Any]
        #expect(food?["kcal"] as? Int == Int(store.totalsSoFar(store.todayKey).kcal.rounded()))
        #expect((food?["targets"] as? [String: Any])?["protein_floor_g"] as? Int == 180)
        #expect(o["recovery_pct"] != nil)
    }

    @Test func bodySeriesMatchesStoreValues() {
        let store = freshStore()
        let out = ToolRunner(store: store).run(name: "get_body_series", arguments: args(["metric": "hrv", "range_days": 14]))
        let o = json(out.output)
        let days = o["days"] as? [[String: Any]] ?? []
        #expect(days.count == 14)
        // Newest first; today's HRV equals the store's.
        #expect(days.first?["value"] as? Int == Int(store.body.today!.hrv))
        #expect(o["normal_range"] != nil)
        #expect(o["previous_period_mean"] != nil)
    }

    @Test func missingDataIsNotZero() {
        let store = freshStore()
        let out = ToolRunner(store: store).run(name: "get_body_series", arguments: args(["metric": "protein", "range_days": 30]))
        let days = json(out.output)["days"] as? [[String: Any]] ?? []
        #expect(days.contains { $0["value"] as? String == "no data" })
        #expect(json(out.output)["note"] != nil)
    }

    @Test func unknownToolAndBadArgsComeBackAsData() {
        let store = freshStore()
        let r = ToolRunner(store: store)
        let a = r.run(name: "delete_everything", arguments: "{}")
        #expect(!a.ok && (json(a.output)["error"] as? String)?.contains("Unknown tool") == true)
        let b = r.run(name: "get_body_series", arguments: args(["metric": "mood", "range_days": 7]))
        #expect(!b.ok)
        let c = r.run(name: "get_food_diary", arguments: "not json")
        #expect(c.ok)   // defaults to today
    }

    @Test func showToolsReturnBlocksAndSummaries() {
        let store = freshStore()
        let r = ToolRunner(store: store)
        let chart = r.run(name: "show_chart", arguments: args(["metric": "strain", "range_days": 30, "compare": "previous_period", "highlight": "max"]))
        #expect(chart.blocks == [.chart(ChartSpec(metric: .strain, days: 30, compare: .previous_period, highlight: .max))])
        #expect(json(chart.output)["stats_excluding_partial_today"] != nil)
        let work = r.run(name: "show_workout_card", arguments: args(["routine": "upper a"]))
        #expect(work.blocks == [.workout(WorkoutCardSpec(routine: "Upper A"))])
        #expect(store.training.active == nil)   // showing never starts it
        let page = r.run(name: "show_page", arguments: args(["page": "exercise", "day": "", "exercise": "bench"]))
        #expect(page.blocks == [.page(PageLinkSpec(page: .exercise, exercise: "Bench Press"))])
    }

    @Test func proposeLogUsesTheLibraryAndChangesNothing() throws {
        let store = freshStore()
        let before = store.food.entries.count
        let out = ToolRunner(store: store).run(name: "propose_log", arguments: args(["text": "2 eggs and toast", "meal": "breakfast"]))
        #expect(out.ok)
        let p = try #require(out.blocks.first?.proposal)
        guard case .log(let l) = p.payload else { Issue.record("not a log"); return }
        #expect(l.meal == .breakfast)
        #expect(l.foods.map(\.foodID).contains("egg"))
        let egg = FoodLibrary.food("egg")!
        #expect(l.foods.first { $0.foodID == "egg" }?.kcal == egg.kcal * 2)
        #expect(store.food.entries.count == before)
        let bad = ToolRunner(store: store).run(name: "propose_log", arguments: args(["text": "the quarterly report", "meal": ""]))
        #expect(!bad.ok)
    }

    @Test func proposalValidation() {
        let store = freshStore()
        let r = ToolRunner(store: store)
        #expect(!r.run(name: "propose_supplement_change", arguments: args(["action": "add", "name": "magnesium", "dose": "500 mg", "timing": ""])).ok)
        let dose = r.run(name: "propose_supplement_change", arguments: args(["action": "change_dose", "name": "magnesium", "dose": "500 mg", "timing": ""]))
        #expect(dose.blocks.first?.proposal?.rows.first?.old == "400 mg")
        #expect(!r.run(name: "propose_supplement_change", arguments: args(["action": "add", "name": "Ashwagandha", "dose": "", "timing": ""])).ok)
        #expect(!r.run(name: "propose_target_change", arguments: args(["kcal": 9000, "protein": 0, "protein_floor": 0, "reason": ""])).ok)
        #expect(!r.run(name: "propose_target_change", arguments: args(["kcal": 0, "protein": 0, "protein_floor": 0, "reason": ""])).ok)
        let plan = r.run(name: "propose_plan_change", arguments: args(["action": "remove", "item": "3", "new_text": "", "backing": "manual"]))
        #expect(plan.blocks.first?.proposal?.rows.first?.old == store.care.commandments[2])
    }
}

// MARK: Applying proposals

@MainActor
struct ProposalApplierTests {
    func proposal(_ store: AppStore, _ name: String, _ a: [String: Any]) -> Proposal {
        ToolRunner(store: store).run(name: name, arguments: args(a)).blocks.first!.proposal!
    }

    @Test func logApplyAndUndo() throws {
        let store = freshStore()
        let before = store.food.entries.count
        let p = proposal(store, "propose_log", ["text": "2 eggs and toast", "meal": ""])
        let applied = try ProposalApplier(store: store).apply(p)
        #expect(store.food.entries.count == before + 1)
        applied.undo()
        #expect(store.food.entries.count == before)
    }

    @Test func planRemoveShiftsTicksAndUndoRestores() throws {
        let store = freshStore()
        let day = store.clock.key(-1)
        store.care.done[day] = [0, 2, 3]
        let items = store.care.commandments
        let p = proposal(store, "propose_plan_change", ["action": "remove", "item": "2", "new_text": "", "backing": "manual"])
        let applied = try ProposalApplier(store: store).apply(p)
        #expect(store.care.commandments.count == items.count - 1)
        #expect(store.care.done[day] == [0, 1, 2])
        applied.undo()
        #expect(store.care.commandments == items)
        #expect(store.care.done[day] == [0, 2, 3])
    }

    @Test func staleProposalFails() {
        let store = freshStore()
        let p = proposal(store, "propose_plan_change", ["action": "remove", "item": "2", "new_text": "", "backing": "manual"])
        store.care.commandments[1] = "Changed meanwhile."
        #expect(throws: ProposalApplier.Failure.self) { try ProposalApplier(store: store).apply(p) }
    }

    /// the user could only change calories and protein; carbs and fat (and the floor) must be editable too.
    @Test func carbsAndFatTargetsCanChangeAndUndo() throws {
        let store = freshStore()
        let before = store.food.targets
        let card = proposal(store, "propose_target_change", ["kcal": 0, "protein": 0, "protein_floor": 0, "carbs": 150, "fat": 80, "reason": "Lower carbs"])
        #expect(card.rows.map(\.label) == ["Carbs", "Fat"])
        let applied = try ProposalApplier(store: store).apply(card)
        #expect(store.food.targets.carbs == 150 && store.food.targets.fat == 80)
        #expect(store.food.targets.kcal == before.kcal && store.food.targets.protein == before.protein)
        applied.undo()
        #expect(store.food.targets.carbs == before.carbs && store.food.targets.fat == before.fat)
        let r = ToolRunner(store: store)
        #expect(!r.run(name: "propose_target_change", arguments: args(["kcal": 0, "protein": 0, "protein_floor": 0, "carbs": 5, "fat": 0, "reason": ""])).ok)
        #expect(!r.run(name: "propose_target_change", arguments: args(["kcal": 0, "protein": 0, "protein_floor": 0, "carbs": 0, "fat": 900, "reason": ""])).ok)
    }

    @Test func targetsAndSupplementsUndo() throws {
        let store = freshStore()
        let t = try ProposalApplier(store: store).apply(proposal(store, "propose_target_change", ["kcal": 0, "protein": 200, "protein_floor": 0, "reason": ""]))
        #expect(store.food.targets.protein == 200)
        t.undo()
        #expect(store.food.targets.protein == 190)
        let s = try ProposalApplier(store: store).apply(proposal(store, "propose_supplement_change", ["action": "change_dose", "name": "magnesium", "dose": "500 mg", "timing": ""]))
        #expect(store.care.supplement("magnesium")?.dose == "500 mg")
        s.undo()
        #expect(store.care.supplement("magnesium")?.dose == "400 mg")
    }

    @Test func lighterStartsTheWorkoutWithLowerWeights() throws {
        let store = freshStore()
        let r = store.training.nextRoutine!
        let a = try ProposalApplier(store: store).apply(proposal(store, "propose_workout_change", ["action": "lighter", "routine": "", "percent": 10]))
        let first = store.training.active?.exercises.first?.sets.first { !$0.warmup }?.weight
        let last = store.training.lastPerformance(of: r.exercises[0].name)?.1.topSet?.weight ?? r.exercises[0].weight!
        #expect(first == ToolRunner.lighter(last, 10))
        a.undo()
        #expect(store.training.active == nil)
    }
}

// MARK: Number check

struct NumberCheckTests {
    @Test func tracesNumbersAgainstEvidence() {
        let ev = [#"{"mean": 10.4, "max": {"value": 14.7}, "kcal": 1849.6, "sleep": {"text": "7h 02m", "hours": 7.03}}"#]
        #expect(NumberCheck.untraced(in: "Strain averaged 10.4, high 14.7, about 1,850 kcal, slept 7h 02m.", evidence: ev).isEmpty)
        #expect(NumberCheck.untraced(in: "You lost 2.4 lb and slept 9h 10m.", evidence: ev) == ["9h 10m", "2.4"])
    }

    @Test func ignoresSmallCountsTimesAndYears() {
        #expect(NumberCheck.untraced(in: "3 of 7 days, at 7:40 AM in 2026.", evidence: []).isEmpty)
        #expect(NumberCheck.untraced(in: "You did 45 sets.", evidence: []) == ["45"])
    }
}

// MARK: The loop

@MainActor
private final class FakeTransport: ChatTransport {
    let label = "Fake"
    let model: String? = "fake-model"
    var bodies: [[String: Any]] = []
    var fail: SIWCError?

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        bodies.append(json(String(decoding: body, as: UTF8.self)))
        if let fail { throw fail }
        var t = ResponseTurn()
        if bodies.count == 1 {
            let call: [String: Any] = ["type": "function_call", "call_id": "c1", "name": "show_chart", "namespace": "life",
                                       "arguments": args(["metric": "sleep", "range_days": 7, "compare": "target", "highlight": "min"])]
            t.consume(.outputItemDone(itemType: "reasoning", item: try JSONSerialization.data(withJSONObject: ["type": "reasoning", "id": "r1", "encrypted_content": "xyz", "status": "completed"])))
            t.consume(.outputItemDone(itemType: "function_call", item: try JSONSerialization.data(withJSONObject: call)))
        } else {
            onDelta("Sleep is under target. You averaged 99 hours.")
            t.consume(.textDelta("Sleep is under target. You averaged 99 hours."))
        }
        t.consume(.completed(responseId: "x"))
        return t
    }
}

@MainActor
struct ChatLoopTests {
    @Test func loopRunsToolsRendersBlocksAndChecksNumbers() async {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        let fake = FakeTransport()
        engine.demoTransport = fake
        engine.prepare(context: store.todayAskContext)
        engine.send("How did I sleep this week?")
        while engine.busy { try? await Task.sleep(for: .milliseconds(20)) }

        #expect(fake.bodies.count == 2)
        let first = fake.bodies[0]
        #expect(first["store"] as? Bool == false && first["stream"] as? Bool == true)
        #expect((first["include"] as? [String]) == ["reasoning.encrypted_content"])
        #expect(((first["tools"] as? [[String: Any]])?.first?["type"] as? String) == "namespace")
        let firstUser = ((first["input"] as? [[String: Any]])?.last?["content"] as? [[String: Any]])?.first?["text"] as? String
        #expect(firstUser?.hasPrefix("(Asked from the Today page.") == true)
        // Second request replays the reasoning (without status) and the call, then the output.
        let input2 = fake.bodies[1]["input"] as? [[String: Any]] ?? []
        #expect(input2.contains { $0["type"] as? String == "reasoning" && $0["status"] == nil })
        #expect(input2.contains { $0["type"] as? String == "function_call_output" && $0["call_id"] as? String == "c1" })

        let reply = engine.current!.messages.last!
        #expect(reply.status == .complete)
        #expect(reply.blocks == [.chart(ChartSpec(metric: .sleep, days: 7, compare: .target, highlight: .min))])
        #expect(reply.untraced == ["99"])
        #expect(engine.current?.messages.first?.contextTitle == "Today")
    }

    @Test func usageLimitIsReportedNotRetried() async {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        let fake = FakeTransport()
        fake.fail = .usageLimitExceeded("limit")
        engine.demoTransport = fake
        engine.send("Hi")
        while engine.busy { try? await Task.sleep(for: .milliseconds(20)) }
        let reply = engine.current!.messages.last!
        #expect(reply.status == .error)
        #expect(reply.error == ChatGPTConnection.usageLimitMessage)
        #expect(fake.bodies.count == 1)
    }

    @Test func scriptedFallbackWhenNotConnected() async {
        let store = freshStore()
        // ChatGPT chosen explicitly: with it disconnected, no engine is available, so Coach answers scripted
        // (Automatic would pick Apple Intelligence on a Mac that has it).
        store.settings.coachEngine = .chatgpt
        let engine = ChatEngine(store: store, fileURL: nil)
        #expect(engine.isScripted || engine.connection.isConnected)
        guard engine.isScripted else { return }
        engine.send("Sleep this week")
        while engine.busy { try? await Task.sleep(for: .milliseconds(20)) }
        let reply = engine.current!.messages.last!
        #expect(reply.mode == .scripted)
        #expect(!reply.text.isEmpty)
        #expect(reply.blocks.first == .chart(ChartSpec(metric: .sleep, days: 14, compare: .target)))
    }

    @Test func approveDeclineUndo() async {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        for a in GRArea.allCases { engine.guardrails.set(a, .ask) }   // every card waits for Approve
        engine.demoTransport = DemoTransport()
        engine.send(DemoTransport.questions[3])
        while engine.busy { try? await Task.sleep(for: .milliseconds(20)) }
        let ps = engine.current!.messages.last!.blocks.compactMap(\.proposal)
        #expect(ps.count == 5)
        engine.approve(ps[0].id)
        #expect(store.care.supplement("magnesium")?.dose == "500 mg")
        #expect(engine.canUndo(ps[0].id))
        engine.undo(ps[0].id)
        #expect(store.care.supplement("magnesium")?.dose == "400 mg")
        engine.decline(ps[1].id)
        let after = engine.current!.messages.last!.blocks.compactMap(\.proposal)
        #expect(after[0].status == .undone && after[1].status == .declined && after[2].status == .pending)
    }
}

// MARK: Registry and local fast path

@MainActor
struct RegistryTests {
    @Test func fastPathLogsSimpleThingsLocally() async {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        let fake = FakeTransport()
        engine.demoTransport = fake
        #expect(engine.localLog("185 for 8") != nil)
        #expect(engine.localLog("creatine 5 grams") != nil)
        #expect(engine.localLog("2 eggs and toast") != nil)
        #expect(engine.localLog("I'm upping magnesium to 500 mg") == nil)
        #expect(engine.localLog("How much protein is in 2 eggs?") == nil)
        #expect(engine.localLog("a sense of calm") == nil)
        let before = store.food.entries.count
        engine.send("2 eggs and toast")
        #expect(!engine.busy)
        #expect(fake.bodies.isEmpty)   // no model round-trip
        let reply = engine.current!.messages.last!
        #expect(reply.mode == .local)
        let p = reply.blocks.first!.proposal!
        #expect(p.status == .pending && store.food.entries.count == before)
        engine.approve(p.id)
        #expect(store.food.entries.count == before + 1)
    }

    @Test func trustedUsualCountsDown() {
        let store = freshStore()
        let engine = ChatEngine(store: store, fileURL: nil)
        store.settings.countdown = 5
        engine.send("the usual eggs and toast")
        let p = engine.current!.messages.last!.blocks.first!.proposal!
        #expect(p.autoSave)
        #expect(engine.autoSaveDeadline[p.id] != nil)
        engine.stopAutoSave(p.id)
        #expect(engine.autoSaveDeadline[p.id] == nil)
        #expect(engine.current!.messages.last!.blocks.first!.proposal!.autoSave == false)
    }

    @Test func everyProposeToolMapsToAnAction() {
        let store = freshStore()
        store.training.start(store.training.nextRoutine!, at: store.now)
        let ex = store.training.active!.exercises[0]
        _ = ActionRegistry(store: store).perform
        let r = ToolRunner(store: store)
        let calls: [(String, [String: Any])] = [
            ("propose_pin_chart", ["metric": "hrv", "range_days": 30]),
            ("propose_check_in", ["text": "slept badly, legs sore", "note": ""]),
            ("propose_journal_entry", ["text": "Felt strong today."]),
            ("propose_plan_tick", ["item": "8", "on": true]),
            ("propose_workout_change", ["action": "finish", "routine": "", "percent": 0]),
            ("propose_remove_food", ["entry_id": store.food.entries.last!.id.uuidString]),
        ]
        var undos: [() -> Void] = []
        for (n, a) in calls {
            let out = r.run(name: n, arguments: args(a))
            #expect(out.ok, "\(n): \(out.output)")
            if n == "propose_workout_change" { _ = try? ActionRegistry(store: store).perform(.toggleSet(exercise: ex.id, set: ex.sets.first { !$0.warmup }!.id)) }
            if let p = out.blocks.first?.proposal, let applied = try? ProposalApplier(store: store).apply(p) { undos.append(applied.undo) }
            else { Issue.record("\(n) did not apply") }
        }
        #expect(store.training.active == nil)
        #expect(store.care.checkIn(on: store.todayKey) != nil)
        for u in undos.reversed() { u() }
        #expect(store.care.checkIn(on: store.todayKey) == nil)
        #expect(store.training.active != nil)
    }
}
