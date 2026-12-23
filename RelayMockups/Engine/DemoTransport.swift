import Foundation

/// Launch hooks for the chat engine (screenshots and demos).
///
///     --ask-context today|food|training|care|trends   open Coach as if that page's orb was tapped
///     --coach-ask "…"                                 (existing) asks once Coach is open
///     --engine-demo [n]          DEBUG: canned transport, runs the first n demo questions (default all)
///     --show-earlier             expands earlier turns in the Coach sheet
///     --coach-push chatgpt|history                    opens that page inside Coach
///     --demo-slow [seconds]      DEBUG, with --engine-demo: holds each turn that calls show_* tools (default 6 s)
///                                after announcing the calls, so a screenshot catches the streaming skeletons
@MainActor
enum EngineLaunch {
    static func run(_ store: AppStore) async {
        if let c = LaunchArgs.value("--ask-context") {
            let ctx: AskContext? = switch c {
            case "today": store.todayAskContext
            case "food": store.foodAskContext
            case "training": store.trainingAskContext
            case "care": store.careAskContext
            case "trends": store.trendsAskContext
            default: nil
            }
            store.chat.prepare(context: ctx)
            store.ui.showCoach = true
        }
        #if DEBUG
        if LaunchArgs.has("--engine-demo") {
            let n = LaunchArgs.value("--engine-demo").flatMap(Int.init) ?? DemoTransport.questions.count
            store.chat.resetForDemo()
            store.chat.demoTransport = DemoTransport()
            // Life Next answers in its own stream; the Coach sheet would cover it.
            if Variant.current != .c && !LTShell.sampleReview { store.ui.showCoach = true }
            try? await Task.sleep(for: .milliseconds(500))
            for q in DemoTransport.questions.prefix(n) {
                store.chat.send(q)
                while store.chat.busy { try? await Task.sleep(for: .milliseconds(100)) }
            }
            if LaunchArgs.has("--demo-approve-all") {
                for m in store.chat.current?.messages ?? [] {
                    for b in m.blocks { if let p = b.proposal { store.chat.approve(p.id) } }
                }
            }
        }
        #endif
    }
}

#if DEBUG
/// DEBUG-only canned replies for screenshots. The tools, data and blocks are real: the "model" here just issues
/// fixed tool calls and writes its sentence from the tool outputs it gets back. Labelled "Demo replies" in the UI.
@MainActor
final class DemoTransport: ChatTransport {
    let label = "Demo replies"
    let model: String? = "demo"

    static let questions = [
        "How has my strain been this month?",
        "Pull up all my strain numbers",
        "Start my next workout here",
        "I'm upping magnesium to 500 mg and adding 10 minutes of stretching. Log 2 eggs and toast, bump protein to 200 and move today's workout.",
        "Test the number check",
    ]

    /// Deterministic tool rounds for exercising the real engine correction loop offline.
    struct Script {
        var rounds: [[(String, [String: Any])]]
        var reply: String
    }
    private let script: Script?
    private(set) var requests: [[String: Any]] = []
    init(script: Script? = nil) { self.script = script }
    private var callCounter = 0

    /// `--demo-slow [s]`: how long a show_* turn waits after announcing its calls (nil = no wait).
    static var slowSeconds: Double? {
        guard LaunchArgs.has("--demo-slow") else { return nil }
        return LaunchArgs.value("--demo-slow").flatMap(Double.init) ?? 6
    }

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        try await runTurn(body, onDelta: onDelta, onToolCall: { _ in })
    }

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void,
                 onToolCall: @escaping @MainActor (FunctionCallItem) -> Void) async throws -> ResponseTurn {
        let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        requests.append(o)
        if let script {
            var turn = ResponseTurn()
            let index = requests.count - 1
            if index < script.rounds.count {
                for (name, args) in script.rounds[index] {
                    callCounter += 1
                    let item: [String: Any] = ["type": "function_call", "call_id": "demo_\(callCounter)", "name": name,
                                               "namespace": EngineTools.namespace, "arguments": ToolRunner.json(args)]
                    turn.consume(.outputItemDone(itemType: "function_call", item: try JSONSerialization.data(withJSONObject: item)))
                }
            } else {
                onDelta(script.reply)
                turn.consume(.textDelta(script.reply))
            }
            turn.consume(.completed(responseId: "demo"))
            return turn
        }
        let input = o["input"] as? [[String: Any]] ?? []
        let lastUser = input.lastIndex { ($0["role"] as? String) == "user" } ?? 0
        let question = ((input[safe: lastUser]?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        let outputs = input[(lastUser + 1)...].compactMap { $0["type"] as? String == "function_call_output" ? $0["output"] as? String : nil }
        try await Task.sleep(for: .milliseconds(250))
        var turn = ResponseTurn()
        if outputs.isEmpty, let calls = calls(for: question) {
            for (name, args) in calls {
                callCounter += 1
                let item: [String: Any] = ["type": "function_call", "call_id": "demo_\(callCounter)", "name": name, "namespace": EngineTools.namespace,
                                           "arguments": String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)]
                turn.consume(.outputItemDone(itemType: "function_call", item: try JSONSerialization.data(withJSONObject: item)))
                if let call = turn.functionCalls.last { onToolCall(call) }
            }
            if let slow = Self.slowSeconds, calls.contains(where: { $0.0.hasPrefix("show_") }) {
                try await Task.sleep(for: .seconds(slow))
            }
        } else {
            let text = reply(for: question, outputs: outputs.map { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] ?? [:] })
            for word in text.split(separator: " ", omittingEmptySubsequences: false) {
                let d = String(word) + " "
                onDelta(d)
                turn.consume(.textDelta(d))
                try await Task.sleep(for: .milliseconds(12))
            }
        }
        turn.consume(.completed(responseId: "demo"))
        return turn
    }

    private func calls(for q: String) -> [(String, [String: Any])]? {
        let s = q.lowercased()
        if s.contains("strain been") {
            return [("get_body_series", ["metric": "strain", "range_days": 30]),
                    ("show_chart", ["metric": "strain", "range_days": 30, "compare": "previous_period", "highlight": "max"]),
                    ("show_metric_row", ["metrics": ["recovery", "strain", "sleep", "hrv"], "day": "today"])]
        }
        if s.contains("sleep and hrv") {
            return [("get_body_series", ["metric": "sleep", "range_days": 14]),
                    ("get_body_series", ["metric": "hrv", "range_days": 14]),
                    ("show_chart", ["metric": "sleep", "range_days": 14, "compare": "normal", "highlight": "latest"]),
                    ("show_table", ["metrics": ["sleep", "hrv"], "range_days": 14])]
        }
        if s.contains("strain numbers") {
            return [("show_table", ["metrics": ["strain", "recovery"], "range_days": 30]),
                    ("show_page", ["page": "strain", "day": "", "exercise": ""])]
        }
        if s.contains("workout here") {
            return [("get_active_workout", [:]), ("show_workout_card", ["routine": ""])]
        }
        if s.contains("magnesium") {
            return [("propose_supplement_change", ["action": "change_dose", "name": "magnesium", "dose": "500 mg", "timing": ""]),
                    ("propose_plan_change", ["action": "add", "item": "", "new_text": "Stretch 10 minutes", "backing": "manual"]),
                    ("propose_log", ["text": "2 eggs and toast", "meal": ""]),
                    ("propose_target_change", ["kcal": 0, "protein": 200, "protein_floor": 0, "reason": ""]),
                    ("propose_workout_change", ["action": "move_to_tomorrow", "routine": "", "percent": 0])]
        }
        return nil
    }

    private func reply(for q: String, outputs: [[String: Any]]) -> String {
        let s = q.lowercased()
        if s.contains("strain been"), let series = outputs.first {
            let st = series["stats_excluding_partial_today"] as? [String: Any]
            let mean = st?["mean"].map { "\($0)" } ?? "?"
            let mx = st?["max"] as? [String: Any]
            let change = (series["change_vs_previous_period"] as? Double) ?? 0
            let dir = change > 0.05 ? "up \(abs(change))" : (change < -0.05 ? "down \(abs(change))" : "about level")
            return "Steady month. Strain averaged \(mean) over the last 30 days, \(dir) on the month before. Your hardest day was \(mx?["day"] ?? "–") at \(mx?["value"] ?? "–")."
        }
        if s.contains("sleep and hrv"), outputs.count >= 2 {
            let sleep = (outputs[0]["stats_excluding_partial_today"] as? [String: Any])?["mean"] as? [String: Any]
            let hrv = outputs[1]["stats_excluding_partial_today"] as? [String: Any]
            guard let night = sleep?["text"] as? String else { return "There's no sleep data for the last two weeks." }
            var detail = ""
            if let mean = hrv?["mean"], let normal = outputs[1]["normal_range"] as? [Any], normal.count == 2 {
                detail = " HRV averaged \(mean) ms, against your normal of \(normal[0])–\(normal[1]) ms."
            }
            return "\(night) a night on average.\(detail)"
        }
        if s.contains("strain numbers") { return "Here's every day for the last 30 days, with recovery beside it. The full page has the whole history." }
        if s.contains("workout here"), let w = outputs.first {
            let next = (w["next_routine"] as? [String: Any])?["name"] as? String ?? "Your next routine"
            return "\(next) is next in your rotation. Tap Start and tick sets here as you go, or open the full workout."
        }
        if s.contains("magnesium") {
            let saved = outputs.filter { $0["applied"] != nil }.count
            let ok = outputs.filter { $0["ok"] as? Bool == true }.count - saved
            if saved > 0 { return "Done: \(saved) saved, with Undo on each card. \(ok) ready to approve." }
            return "Ready to approve: \(ok == 5 ? "five changes" : "\(ok) changes"). Nothing changes until you tap each card."
        }
        if s.contains("number check") {
            return "This demo reply quotes a figure no tool returned, 2.4 lb a week, so the number check flags it."
        }
        return "This demo only answers its scripted questions."
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
#endif

/// Offline sample lookup, also available to Life A without a connected Coach transport.
enum DemoFoodSearch {
    static func candidates(query: String) -> [JSONValue] {
        guard query.lowercased().contains("mountain dew") else { return [] }
        return [.object([
            "name": .string("Mountain Dew Zero Sugar"), "brand": .string("Mountain Dew"),
            "basis_quantity": .number(355), "basis_unit": .string("mL"), "provider": .string("off"),
            "preparation": .string("as sold"), "licence": .string("ODbL"),
            "evidence": .string("Sample database candidate for offline Coach review"),
            "nutrients": .object(["kcal": .number(0), "protein_g": .number(0), "carbs_g": .number(0), "fat_g": .number(0)])
        ])]
    }
}
