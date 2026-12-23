// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// A function tool definition (JSON-schema parameters as raw JSON).
nonisolated public struct FunctionToolSpec: Sendable, Equatable {
    public var name: String
    public var description: String
    public var parametersJSON: Data

    public init(name: String, description: String, parametersJSON: Data) {
        self.name = name
        self.description = description
        self.parametersJSON = parametersJSON
    }

    public init(name: String, description: String, parameters: [String: Any]) {
        self.init(name: name, description: description,
                  parametersJSON: (try? JSONSerialization.data(withJSONObject: parameters, options: [.sortedKeys])) ?? Data("{}".utf8))
    }

    var json: [String: Any] {
        [
            "type": "function",
            "name": name,
            "description": description,
            "parameters": (try? JSONSerialization.jsonObject(with: parametersJSON)) ?? [:],
        ]
    }
}

/// How tools are put into the request. Plan-usage preview requires function tools to be
/// grouped in a namespace; `.flat` (top-level function tools) is kept as a fallback.
nonisolated public enum ToolFormat: String, Sendable, Codable, CaseIterable {
    case namespaced
    case flat
}

/// Where the developer guidance goes. `instructions` and developer messages are allowed by the
/// plan-usage preview; explicit system-role messages are rejected.
nonisolated public enum GuidancePlacement: String, Sendable, Codable, CaseIterable {
    case instructions
    case developerMessage
    case userPreamble
}

/// A function call emitted by the model.
nonisolated public struct FunctionCallItem: Sendable, Equatable {
    public var callId: String
    public var name: String
    public var namespace: String?
    public var arguments: String
}

/// Accumulates one streamed Responses turn.
nonisolated public struct ResponseTurn: Sendable {
    public var text = ""
    public var responseId: String?
    public var completed = false
    public var functionCalls: [FunctionCallItem] = []
    /// Raw output items (JSON) in stream order, for replay in the next request (store:false).
    public var outputItems: [Data] = []
    /// Distinct event types in first-seen order.
    public var eventTypes: [String] = []

    public init() {}

    public mutating func consume(_ ev: ResponseStreamEvent) {
        let t = ev.typeName
        if !eventTypes.contains(t) { eventTypes.append(t) }
        switch ev {
        case .textDelta(let d): text += d
        case .completed(let id): responseId = id; completed = true
        case .outputItemDone(let type, let data):
            outputItems.append(data)
            if type == "function_call",
               let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let callId = o["call_id"] as? String, let name = o["name"] as? String {
                functionCalls.append(FunctionCallItem(callId: callId, name: name, namespace: o["namespace"] as? String,
                                                      arguments: (o["arguments"] as? String) ?? "{}"))
            }
        default: break
        }
    }
}

/// Builds `/v1/responses` bodies for the plan-usage flow (always store:false, stream:true;
/// never temperature / max_output_tokens / previous_response_id).
nonisolated public enum ResponsesRequest {
    public static func toolsJSON(_ tools: [FunctionToolSpec], format: ToolFormat,
                                 namespace: String, namespaceDescription: String) -> [[String: Any]] {
        switch format {
        case .flat:
            return tools.map(\.json)
        case .namespaced:
            return [[
                "type": "namespace",
                "name": namespace,
                "description": namespaceDescription,
                "tools": tools.map(\.json),
            ]]
        }
    }

    public static func userMessage(_ text: String) -> [String: Any] {
        ["type": "message", "role": "user", "content": [["type": "input_text", "text": text]]]
    }

    /// A user turn with one photo (JPEG), sent inline as a data URL. Only the current turn carries the image.
    public static func userMessage(_ text: String, jpeg: Data) -> [String: Any] {
        ["type": "message", "role": "user", "content": [
            ["type": "input_text", "text": text],
            ["type": "input_image", "image_url": "data:image/jpeg;base64," + jpeg.base64EncodedString(), "detail": "high"],
        ]]
    }

    public static func assistantMessage(_ text: String) -> [String: Any] {
        ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": text]]]
    }

    public static func developerMessage(_ text: String) -> [String: Any] {
        ["type": "message", "role": "developer", "content": [["type": "input_text", "text": text]]]
    }

    public static func functionCallOutput(callId: String, output: String) -> [String: Any] {
        ["type": "function_call_output", "call_id": callId, "output": output]
    }

    /// Prepares streamed output items for replay as input with store:false:
    /// - drops `id`/`status` from messages and function calls (they were never stored),
    /// - keeps reasoning items only when they carry `encrypted_content` (unless `dropReasoning`).
    public static func replayItems(_ items: [Data], dropReasoning: Bool = false) -> [[String: Any]] {
        items.compactMap { data in
            guard var o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            switch o["type"] as? String {
            case "reasoning":
                guard !dropReasoning, o["encrypted_content"] is String else { return nil }
                o.removeValue(forKey: "status")
                return o
            case "web_search_call":
                // Server-side search results aren't replayable with store:false; the message text already has them.
                return nil
            case "function_call", "message", "custom_tool_call":
                o.removeValue(forKey: "id")
                o.removeValue(forKey: "status")
                return o
            default:
                return o
            }
        }
    }

    /// Applies guidance per placement: returns (instructions, inputPrefix).
    public static func guidance(_ text: String?, placement: GuidancePlacement) -> (String?, [[String: Any]]) {
        guard let text, !text.isEmpty else { return (nil, []) }
        switch placement {
        case .instructions: return (text, [])
        case .developerMessage: return (nil, [developerMessage(text)])
        case .userPreamble: return (nil, [userMessage("Context and rules for this conversation:\n\n" + text)])
        }
    }

    public static func body(model: String, input: [[String: Any]], instructions: String? = nil,
                            tools: [[String: Any]]? = nil, includeEncryptedReasoning: Bool = false) -> Data {
        var b: [String: Any] = ["model": model, "input": input, "store": false, "stream": true]
        if let instructions { b["instructions"] = instructions }
        if let tools, !tools.isEmpty { b["tools"] = tools }
        if includeEncryptedReasoning { b["include"] = ["reasoning.encrypted_content"] }
        return (try? JSONSerialization.data(withJSONObject: b, options: [.sortedKeys])) ?? Data()
    }
}
