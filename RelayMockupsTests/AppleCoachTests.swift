import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct AppleCoachTests {
    final class Generator: AppleStepGenerating {
        var results: [Result<AppleStep, AppleCoachError>]
        var prompts: [String] = []
        var budget = 4096
        var snapshots: [String] = []

        init(_ results: [Result<AppleStep, AppleCoachError>]) { self.results = results }
        func contextSize() async throws -> Int { budget }
        func tokenCount(_ text: String) async throws -> Int { ApplePrompt.estimatedTokens(text) }
        func generate(prompt: String, onReply: @escaping @MainActor (String) -> Void) async throws -> AppleStep {
            prompts.append(prompt)
            for snapshot in snapshots { onReply(snapshot) }
            guard !results.isEmpty else { throw AppleCoachError.generationFailed }
            return try results.removeFirst().get()
        }
    }

    private func body(_ input: [[String: Any]], kind: AppleTransport.Kind = .onDevice,
                      format: ToolFormat = .namespaced, instructions: String = "Read data through tools.") -> Data {
        ResponsesRequest.body(model: kind == .onDevice ? "apple-on-device" : "apple-private-cloud", input: input,
                              instructions: instructions,
                              tools: EngineTools.toolsJSON(format: format) + [["type": "web_search"]])
    }

    @Test func promptFiltersToolsAndTruncatesOutputsForBothBodyFormats() throws {
        for format in [ToolFormat.namespaced, .flat] {
            var request = try ApplePrompt(body: body([
                ResponsesRequest.userMessage("Log my usual eggs and toast"),
                ["type": "function_call", "call_id": "lookup", "name": "get_today_summary", "arguments": "{}"],
                ResponsesRequest.functionCallOutput(callId: "lookup", output: String(repeating: "x", count: 1500) + "END")
            ], format: format), kind: .onDevice)
            #expect(request.answerNow) // after one lookup the on-device model must answer
            request.answerNow = false  // inspect the tool-step prompt
            #expect(Set(request.tools.map(\.name)) == Set(EngineTools.appleOnDeviceTools))
            #expect(Set(EngineTools.appleOnDeviceTools).isSubset(of: Set(EngineTools.allNames)))
            let prompt = request.render()
            #expect(prompt.contains("You: Log my usual eggs and toast"))
            #expect(prompt.contains("Tool get_today_summary returned: " + String(repeating: "x", count: 1200)))
            #expect(!prompt.contains(String(repeating: "x", count: 1201)))
            #expect(!prompt.contains("web_search"))
            #expect(!prompt.contains("propose_peptide_dose"))
            #expect(prompt.contains("find_food —"))
            #expect(prompt.contains("query"))
        }
        let cloud = try ApplePrompt(body: body([], kind: .privateCloud), kind: .privateCloud)
        #expect(Set(cloud.tools.map(\.name)) == Set(EngineTools.allNames))
        #expect(!cloud.render().contains("web_search"))
    }

    @Test func trimsOldestWholeTurnsToMeasuredBudget() async throws {
        let request = try ApplePrompt(body: body([
            ResponsesRequest.userMessage("OLD QUESTION " + String(repeating: "old ", count: 1600)),
            ["type": "function_call", "call_id": "old", "name": "get_nutrition", "arguments": "{}"],
            ResponsesRequest.functionCallOutput(callId: "old", output: "OLD RESULT"),
            ResponsesRequest.assistantMessage("OLD ANSWER"),
            ResponsesRequest.userMessage("What's left today?")
        ]), kind: .onDevice)
        let budget = ApplePrompt.estimatedTokens(request.render(dropping: 1))
        var measurements = 0
        let prompt = try await request.fitted(to: budget) {
            measurements += 1
            return ApplePrompt.estimatedTokens($0)
        }
        #expect(measurements > 1)
        #expect(ApplePrompt.estimatedTokens(prompt) <= budget)
        #expect(!prompt.contains("OLD"))
        #expect(prompt.contains("You: What's left today?"))
    }

    @Test func onDeviceFoodCorrectionCanReadDiaryPantryAndNutritionBeforeProposal() throws {
        var input = [ResponsesRequest.userMessage("Can you correct yesterday’s lunch?")]
        func addResult(_ name: String, _ output: String) {
            input.append(["type": "function_call", "call_id": name, "name": name, "arguments": "{}"])
            input.append(ResponsesRequest.functionCallOutput(callId: name, output: output))
        }
        addResult("get_food_diary", #"{"ok":true}"#)
        let diary = try ApplePrompt(body: body(input), kind: .onDevice)
        #expect(!diary.answerNow && diary.tools.contains { $0.name == "propose_replace_food" })
        addResult("match_pantry_food", #"{"needs_clarification":false}"#)
        addResult("find_food", #"{"ok":true}"#)
        #expect(try !ApplePrompt(body: body(input), kind: .onDevice).answerNow)
        addResult("propose_replace_food", #"{"ok":true}"#)
        #expect(try ApplePrompt(body: body(input), kind: .onDevice).answerNow)

        input = [ResponsesRequest.userMessage("I ate Oikos Pro yogurt")]
        addResult("match_pantry_food", #"{"needs_clarification":true}"#)
        #expect(try ApplePrompt(body: body(input), kind: .onDevice).answerNow)
    }

    @Test func streamsReplySnapshotsAsDeltasAndReturnsTextOnly() async throws {
        let generator = Generator([.success(AppleStep(reply: "Here is today.", toolName: nil, toolArgumentsJSON: nil))])
        generator.snapshots = ["Here", "Here is", "Here is today."]
        var deltas: [String] = []
        var calls: [FunctionCallItem] = []
        let turn = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
            body([ResponsesRequest.userMessage("How am I doing today?")]),
            onDelta: { deltas.append($0) }, onToolCall: { calls.append($0) })
        #expect(deltas.joined() == "Here is today.")
        #expect(turn.text == "Here is today." && turn.completed)
        #expect(turn.functionCalls.isEmpty && turn.outputItems.isEmpty && calls.isEmpty)
    }

    @Test func validToolCallIsAnnouncedAndReplayable() async throws {
        let generator = Generator([.success(AppleStep(reply: "", toolName: "get_nutrition", toolArgumentsJSON: "{}"))])
        var announced: [FunctionCallItem] = []
        let transport = AppleTransport(kind: .onDevice, generator: generator)
        let turn = try await transport.runTurn(body([ResponsesRequest.userMessage("Protein today?")]),
                                              onDelta: { #expect($0.isEmpty) }, onToolCall: { announced.append($0) })
        let call = try #require(turn.functionCalls.first)
        #expect(call.name == "get_nutrition" && call.arguments == "{}")
        #expect(call.callId.hasPrefix("apple-") && turn.functionCalls.count == 1)
        #expect(announced == [call] && turn.completed && turn.text.isEmpty)
        let replay = try #require(ResponsesRequest.replayItems(turn.outputItems).first)
        #expect(replay["type"] as? String == "function_call")
        #expect(replay["call_id"] as? String == call.callId)
        #expect(replay["name"] as? String == call.name)
        #expect(replay["arguments"] as? String == call.arguments)
    }

    @Test func invalidCallsRetryExactlyOnceThenFailWithoutCallingTools() async throws {
        for step in [AppleStep(reply: "", toolName: "unknown", toolArgumentsJSON: "{}"),
                     AppleStep(reply: "", toolName: "get_nutrition", toolArgumentsJSON: "not json")] {
            let generator = Generator([.success(step), .success(step)])
            var calls: [FunctionCallItem] = []
            do {
                _ = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
                    body([ResponsesRequest.userMessage("Protein today?")]), onDelta: { _ in }, onToolCall: { calls.append($0) })
                Issue.record("Invalid tool call should fail")
            } catch let error as AppleCoachError {
                guard case .invalidStep = error else { Issue.record("Unexpected error: \(error)"); continue }
            }
            #expect(generator.prompts.count == 2 && calls.isEmpty)
            #expect(generator.prompts.last?.contains("Correct the previous step:") == true)
        }
    }

    @Test func correctedCallSucceedsWithoutReplayingInvalidCall() async throws {
        let generator = Generator([
            .success(AppleStep(reply: "", toolName: "web_search", toolArgumentsJSON: "{}")),
            .success(AppleStep(reply: "", toolName: "get_today_summary", toolArgumentsJSON: "{}"))
        ])
        let turn = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
            body([ResponsesRequest.userMessage("How am I doing today?")]), onDelta: { _ in })
        #expect(generator.prompts.count == 2)
        #expect(turn.functionCalls.map(\.name) == ["get_today_summary"])
        #expect(turn.outputItems.count == 1)
    }

    @Test func contextFailureRetriesWithOnlyLastUserMessage() async throws {
        let generator = Generator([.failure(.contextTooLarge),
                                   .success(AppleStep(reply: "Please ask a smaller question.", toolName: nil, toolArgumentsJSON: nil))])
        _ = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(body([
            ResponsesRequest.userMessage("OLD QUESTION"), ResponsesRequest.assistantMessage("OLD ANSWER"),
            ResponsesRequest.userMessage("What's left today?"),
            ["type": "function_call", "call_id": "lookup", "name": "get_today_summary", "arguments": "{}"],
            ResponsesRequest.functionCallOutput(callId: "lookup", output: "TODAY RESULT")
        ]), onDelta: { _ in })
        #expect(generator.prompts.count == 2)
        #expect(generator.prompts[0].contains("OLD"))
        #expect(!generator.prompts[1].contains("OLD"))
        #expect(generator.prompts[1].contains("You: What's left today?") && generator.prompts[1].contains("TODAY RESULT"))
    }

    @Test func persistentContextFailureStopsAndQuotaDoesNotRetry() async throws {
        for error in [AppleCoachError.contextTooLarge, .quota, .network, .privateCloudNotEnabled] {
            let generator = Generator([.failure(error), .failure(error)])
            await #expect(throws: error) {
                _ = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
                    body([ResponsesRequest.userMessage("What's left today?")]), onDelta: { _ in })
            }
            #expect(generator.prompts.count == (error == .contextTooLarge ? 2 : 1))
        }
    }

    @Test func promptThatCannotFitFailsWithoutInvokingModel() async throws {
        let generator = Generator([])
        generator.budget = 800
        await #expect(throws: AppleCoachError.contextTooLarge) {
            _ = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
                body([ResponsesRequest.userMessage(String(repeating: "question ", count: 500))]), onDelta: { _ in })
        }
        #expect(generator.prompts.isEmpty)
    }

    @Test func photoIsNotSilentlyTreatedAsText() async throws {
        let generator = Generator([])
        await #expect(throws: AppleCoachError.photoUnsupported) {
            _ = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
                body([ResponsesRequest.userMessage("Log this meal", jpeg: Data([1, 2, 3]))]), onDelta: { _ in })
        }
        #expect(generator.prompts.isEmpty)
    }

    @Test func contextRetryNeverSplicesDifferentAnswers() async throws {
        let generator = Generator([.failure(.contextTooLarge),
                                   .success(AppleStep(reply: "Different answer", toolName: nil, toolArgumentsJSON: nil))])
        generator.snapshots = ["Partial answer"]
        var visible = ""
        await #expect(throws: AppleCoachError.generationFailed) {
            _ = try await AppleTransport(kind: .onDevice, generator: generator).runTurn(
                body([ResponsesRequest.userMessage("What's left today?")]), onDelta: { visible += $0 })
        }
        #expect(generator.prompts.count == 2)
        #expect(visible == "Partial answer")
    }

    @Test func engineResolutionMatrix() {
        for connected in [false, true] {
            for device in [false, true] {
                for cloud in [false, true] {
                    let expected: CoachEngine? = connected ? .chatgpt : (cloud ? .applePrivateCloud : (device ? .appleOnDevice : nil))
                    #expect(CoachEngine.auto.resolved(chatGPTConnected: connected, onDeviceAvailable: device, privateCloudAvailable: cloud) == expected)
                    #expect(CoachEngine.chatgpt.resolved(chatGPTConnected: connected, onDeviceAvailable: device, privateCloudAvailable: cloud) == (connected ? .chatgpt : nil))
                    #expect(CoachEngine.appleOnDevice.resolved(chatGPTConnected: connected, onDeviceAvailable: device, privateCloudAvailable: cloud) == (device ? .appleOnDevice : nil))
                    #expect(CoachEngine.applePrivateCloud.resolved(chatGPTConnected: connected, onDeviceAvailable: device, privateCloudAvailable: cloud) == (cloud ? .applePrivateCloud : nil))
                }
            }
        }
        #expect(!AppleTransport.isAvailable(.privateCloud)) // This distribution has no managed entitlement.
    }

    @Test func compactInstructionsAndSettingsPersistence() throws {
        let suite = "apple-coach-tests-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsModel(defaults: defaults)
        #expect(settings.coachEngine == .auto)
        for engine in CoachEngine.allCases {
            settings.coachEngine = engine
            #expect(SettingsModel(defaults: defaults).coachEngine == engine)
        }
        defaults.set("future-engine", forKey: "coachEngine")
        #expect(SettingsModel(defaults: defaults).coachEngine == .auto)
        let store = AppStore(usesLiveData: false, persists: false, settings: settings)
        for mode in [CoachMode.normal, .freshStart] {
            let instructions = ChatEngine.compactInstructions(store: store, mode: mode)
            #expect(ApplePrompt.estimatedTokens(instructions) <= 900)
            #expect(!instructions.localizedCaseInsensitiveContains("Milan"))
            #expect(instructions.contains(store.todayKey) && instructions.contains(store.clock.timeText))
        }
    }

    @Test func appleMessageRoundTripAndLegacyDecode() throws {
        var message = ChatMessage(role: .assistant, text: "Your summary", mode: .apple)
        message.transportLabel = AppleTransport.label(for: .onDevice)
        let decoded = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        #expect(decoded.mode == .apple && decoded.transportLabel == message.transportLabel)
        let legacy = try JSONDecoder().decode(ChatMessage.self, from: Data(#"{"role":"assistant","text":"Old reply"}"#.utf8))
        #expect(legacy.mode == .chatgpt && legacy.transportLabel == nil)
    }
}

/// Oct 2026 simulator trial: the on-device model picked tools badly, so Life routes questions to one lookup and the
/// model only writes the answer.
@Suite struct AppleRoutingTests {
    @Test func questionsRouteToTheRightLookup() {
        #expect(ApplePrompt.route("You: How much protein have I had today?").0 == "get_food_diary")
        #expect(ApplePrompt.route("You: How did I sleep this week?") == ("get_body_series", #"{"metric": "sleep", "range_days": 7}"#))
        #expect(ApplePrompt.route("You: What's in my pantry?").0 == "get_groceries")
        #expect(ApplePrompt.route("You: Did I take creatine?").0 == "get_care")
        #expect(ApplePrompt.route("You: When is my next workout?").0 == "get_training_history")
        #expect(ApplePrompt.route("You: How am I doing?").0 == "get_today_summary")
    }

    @Test func logsAreNotQuestions() {
        #expect(!ApplePrompt.isQuestion("You: I had 2 eggs and toast"))
        #expect(!ApplePrompt.isQuestion("You: log a protein shake"))
        #expect(ApplePrompt.isQuestion("You: how much protein today"))
    }
}
