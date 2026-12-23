// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
// Copied from the Life app (HealthPanel/SIWC), originally the life-wt/siwc-probe package.
import Foundation

nonisolated public struct SIWCSSEEvent: Sendable, Equatable {
    public var event: String?
    public var data: String
}

/// Line-oriented Server-Sent Events parser (WHATWG semantics, minus id/retry).
nonisolated public struct SIWCSSEParser: Sendable {
    private var event: String?
    private var dataLines: [String] = []

    public init() {}

    /// Feed one line without its terminator. Returns an event when a blank line dispatches one.
    public mutating func push(line rawLine: String) -> SIWCSSEEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty { return dispatch() }
        if line.hasPrefix(":") { return nil }
        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(line)
            value = ""
        }
        switch field {
        case "event": event = String(value)
        case "data": dataLines.append(String(value))
        default: break
        }
        return nil
    }

    /// Flush at end of stream.
    public mutating func finish() -> SIWCSSEEvent? { dispatch() }

    private mutating func dispatch() -> SIWCSSEEvent? {
        defer { event = nil; dataLines = [] }
        guard !dataLines.isEmpty else { return nil }
        return SIWCSSEEvent(event: event, data: dataLines.joined(separator: "\n"))
    }

    /// Convenience: parse a whole buffer (tests).
    public static func parseAll(_ text: String) -> [SIWCSSEEvent] {
        var p = SIWCSSEParser()
        var out: [SIWCSSEEvent] = []
        for line in text.components(separatedBy: "\n") {  // UTF-16 split: "\r\n" is one Character in Swift
            if let e = p.push(line: String(line)) { out.append(e) }
        }
        if let e = p.finish() { out.append(e) }
        return out
    }
}

/// Responses API stream events we care about.
nonisolated public enum ResponseStreamEvent: Sendable, Equatable {
    case textDelta(String)
    case completed(responseId: String?)
    /// `response.output_item.done`: the finished output item (message, reasoning, function_call…) as raw JSON.
    case outputItemDone(itemType: String, item: Data)
    case failed(SIWCError)
    case other(type: String)

    public static func decode(_ sse: SIWCSSEEvent) -> ResponseStreamEvent? {
        if sse.data == "[DONE]" { return nil }
        guard let o = (try? JSONSerialization.jsonObject(with: Data(sse.data.utf8))) as? [String: Any] else {
            return nil
        }
        let type = (o["type"] as? String) ?? sse.event ?? ""
        switch type {
        case "response.output_text.delta":
            return .textDelta(o["delta"] as? String ?? "")
        case "response.output_item.done":
            guard let item = o["item"] as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: item, options: [.sortedKeys]) else {
                return .other(type: type)
            }
            return .outputItemDone(itemType: (item["type"] as? String) ?? "", item: data)
        case "response.completed":
            return .completed(responseId: (o["response"] as? [String: Any])?["id"] as? String)
        case "response.failed", "response.incomplete":
            let resp = o["response"] as? [String: Any]
            let err = resp?["error"] as? [String: Any]
            if let err {
                return .failed(.fromAPI(status: nil, code: err["code"] as? String, message: err["message"] as? String))
            }
            let reason = (resp?["incomplete_details"] as? [String: Any])?["reason"] as? String
            return .failed(.api(status: nil, code: type, message: reason))
        case "error":
            if let err = o["error"] as? [String: Any] {
                return .failed(.fromAPI(status: nil, code: (err["code"] as? String) ?? (err["type"] as? String),
                                        message: err["message"] as? String))
            }
            return .failed(.fromAPI(status: nil, code: o["code"] as? String, message: o["message"] as? String))
        default:
            return .other(type: type)
        }
    }

    /// Raw event type name (for diagnostics).
    public var typeName: String {
        switch self {
        case .textDelta: "response.output_text.delta"
        case .completed: "response.completed"
        case .outputItemDone: "response.output_item.done"
        case .failed: "error/failed"
        case .other(let t): t
        }
    }
}
