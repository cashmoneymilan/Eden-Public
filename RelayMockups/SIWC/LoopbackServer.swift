// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation
import Network

/// One-shot HTTP listener on 127.0.0.1 that receives the OAuth redirect
/// (`GET /auth/callback?...`), validates `state`, answers with a small HTML page and stops.
///
/// Binds to the preferred port (1455) when free, otherwise an ephemeral port. The
/// redirect URI sent to the authorize and token endpoints must use the returned port.
nonisolated public final class LoopbackServer: @unchecked Sendable {
    public struct Pages: Sendable {
        public var success = "Signed in. You can go back to Life."
        public var failure = "Sign-in did not finish. Go back to Life and try again."
        public init() {}
    }

    private let queue = DispatchQueue(label: "siwc.loopback")
    private let callbackPath: String
    private let expectedState: String
    private let pages: Pages
    // All mutable state below is confined to `queue`.
    private var listener: NWListener?
    private var result: Result<CallbackParams, SIWCError>?
    private var waiter: CheckedContinuation<CallbackParams, Error>?

    public init(expectedState: String, callbackPath: String = "/auth/callback", pages: Pages = Pages()) {
        self.expectedState = expectedState
        self.callbackPath = callbackPath
        self.pages = pages
    }

    deinit { listener?.cancel() }

    /// Starts listening. Returns the bound port.
    public func start(preferredPort: UInt16?) async throws(SIWCError) -> UInt16 {
        if let preferredPort, let p = NWEndpoint.Port(rawValue: preferredPort),
           let port = try? await listen(on: p) {
            return port
        }
        return try await listen(on: .any)
    }

    private func listen(on port: NWEndpoint.Port) async throws(SIWCError) -> UInt16 {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        params.allowLocalEndpointReuse = true
        let listener: NWListener
        do { listener = try NWListener(using: params) } catch {
            throw .loopbackUnavailable(error.localizedDescription)
        }
        let once = Once()
        do {
            return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    switch state {
                    case .ready:
                        if once.fire() {
                            self?.listener = listener
                            cont.resume(returning: listener?.port?.rawValue ?? 0)
                        }
                    case .failed(let e), .waiting(let e):
                        listener?.cancel()
                        if once.fire() { cont.resume(throwing: SIWCError.loopbackUnavailable("\(e)")) }
                        else { self?.finish(.failure(.loopbackUnavailable("\(e)"))) }
                    case .cancelled:
                        if once.fire() { cont.resume(throwing: SIWCError.loopbackUnavailable("cancelled")) }
                    default:
                        break
                    }
                }
                listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
                listener.start(queue: queue)
            }
        } catch let e as SIWCError {
            throw e
        } catch {
            throw .loopbackUnavailable(error.localizedDescription)
        }
    }

    /// Waits for the callback. Throws state/authorization errors, or whatever `cancel(_:)` passes.
    public func waitForCallback() async throws(SIWCError) -> CallbackParams {
        do {
            return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<CallbackParams, Error>) in
                queue.async {
                    if let r = self.result { cont.resume(with: r.mapError { $0 as Error }) }
                    else { self.waiter = cont }
                }
            }
        } catch let e as SIWCError {
            throw e
        } catch {
            throw .network(error.localizedDescription)
        }
    }

    /// Aborts waiting (user dismissed the browser, timeout, ...).
    public func cancel(_ error: SIWCError) {
        queue.async { self.finish(.failure(error)) }
    }

    public func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
        }
    }

    // MARK: - queue-confined

    private func finish(_ r: Result<CallbackParams, SIWCError>) {
        guard result == nil else { return }
        result = r
        listener?.cancel()
        listener = nil
        if let w = waiter {
            waiter = nil
            w.resume(with: r.mapError { $0 as Error })
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }
            if let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                self.process(conn, head: buf[..<headerEnd.lowerBound])
            } else if error != nil || isComplete || buf.count > 64 * 1024 {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    private func process(_ conn: NWConnection, head: Data) {
        let text = String(decoding: head, as: UTF8.self)
        let requestLine = text.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let params = CallbackParams.parse(requestTarget: String(parts[1]), expectedPath: callbackPath) else {
            respond(conn, status: "404 Not Found", title: "Not found", then: nil)
            return
        }
        if result != nil {
            respond(conn, status: "410 Gone", title: pages.failure, then: nil)
            return
        }
        do throws(SIWCError) {
            let ok = try params.validated(expectedState: expectedState)
            respond(conn, status: "200 OK", title: pages.success) { self.finish(.success(ok)) }
        } catch {
            let status = (error == .stateMismatch) ? "400 Bad Request" : "200 OK"
            respond(conn, status: status, title: pages.failure) { self.finish(.failure(error)) }
        }
    }

    private func respond(_ conn: NWConnection, status: String, title: String, then: (@Sendable () -> Void)?) {
        let escaped = title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let body = """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">\
        <title>\(escaped)</title><style>body{font:17px -apple-system,system-ui;display:flex;min-height:90vh;\
        align-items:center;justify-content:center;text-align:center;margin:0 24px}</style></head>\
        <body><h2>\(escaped)</h2></body></html>
        """
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\n" +
            "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(header.utf8) + bodyData, completion: .contentProcessed { _ in
            conn.cancel()
            then?()
        })
    }
}

/// Thread-safe one-shot flag.
nonisolated final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func fire() -> Bool {
        lock.withLock {
            if done { return false }
            done = true
            return true
        }
    }
}
