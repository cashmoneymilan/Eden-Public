// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

nonisolated public struct SIWCModel: Sendable, Equatable, Identifiable, Hashable {
    public var slug: String
    public var displayName: String
    public var id: String { slug }

    /// Parses `{"models":[{slug, display_name, visibility}]}` keeping `visibility == "list"`.
    public static func parseList(_ data: Data) throws(SIWCError) -> [SIWCModel] {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let models = o["models"] as? [[String: Any]] else { throw .decoding("models list") }
        return models.compactMap { m in
            guard (m["visibility"] as? String) == "list", let slug = m["slug"] as? String else { return nil }
            return SIWCModel(slug: slug, displayName: (m["display_name"] as? String) ?? slug)
        }
    }
}

/// GET /v1/models with the ChatGPT OAuth access token.
nonisolated public struct ModelsClient: Sendable {
    let config: SIWCConfig
    let http: HTTPClient

    public init(config: SIWCConfig, http: HTTPClient) {
        self.config = config
        self.http = http
    }

    public func list(accessToken: String) async throws(SIWCError) -> [SIWCModel] {
        var req = URLRequest(url: config.apiBaseURL.appendingPathComponent("models"))
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await http.send(req)
        guard resp.statusCode == 200 else { throw SIWCError.fromHTTPBody(status: resp.statusCode, body: data) }
        return try SIWCModel.parseList(data)
    }
}

/// POST /v1/responses (store:false, stream:true). Success only on `response.completed`.
/// There is deliberately no API-key fallback.
nonisolated public struct ResponsesClient: Sendable {
    let config: SIWCConfig
    let session: URLSession

    public init(config: SIWCConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    public static func body(model: String, prompt: String, instructions: String?) -> [String: Any] {
        var b: [String: Any] = [
            "model": model,
            "input": [["role": "user", "content": prompt]],
            "store": false,
            "stream": true,
        ]
        if let instructions { b["instructions"] = instructions }
        return b
    }

    public func stream(accessToken: String, model: String, prompt: String,
                       instructions: String? = nil) -> AsyncThrowingStream<ResponseStreamEvent, Error> {
        let body = (try? JSONSerialization.data(withJSONObject: Self.body(model: model, prompt: prompt, instructions: instructions))) ?? Data()
        return stream(accessToken: accessToken, bodyData: body)
    }

    /// Streams an arbitrary pre-encoded request body (must contain store:false, stream:true).
    public func stream(accessToken: String, bodyData: Data) -> AsyncThrowingStream<ResponseStreamEvent, Error> {
        let config = self.config, session = self.session
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var req = URLRequest(url: config.apiBaseURL.appendingPathComponent("responses"))
                    req.httpMethod = "POST"
                    req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    req.httpBody = bodyData
                    let (bytes, resp) = try await session.bytes(for: req)
                    guard let http = resp as? HTTPURLResponse else { throw SIWCError.network("non-HTTP response") }
                    guard http.statusCode == 200 else {
                        var body = Data()
                        for try await b in bytes { body.append(b); if body.count > 64 * 1024 { break } }
                        throw SIWCError.fromHTTPBody(status: http.statusCode, body: body)
                    }
                    var parser = SIWCSSEParser()
                    var line = Data()
                    var completed = false
                    func handle(_ sse: SIWCSSEEvent?) throws {
                        guard let sse, let ev = ResponseStreamEvent.decode(sse) else { return }
                        if case .failed(let e) = ev { throw e }
                        if case .completed = ev { completed = true }
                        continuation.yield(ev)
                    }
                    for try await byte in bytes {
                        if byte == 0x0A {
                            try handle(parser.push(line: String(decoding: line, as: UTF8.self)))
                            line.removeAll(keepingCapacity: true)
                        } else {
                            line.append(byte)
                        }
                    }
                    if !line.isEmpty { try handle(parser.push(line: String(decoding: line, as: UTF8.self))) }
                    try handle(parser.finish())
                    guard completed else { throw SIWCError.streamEndedWithoutCompletion }
                    continuation.finish()
                } catch let e as SIWCError {
                    continuation.finish(throwing: e)
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: SIWCError.network(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
