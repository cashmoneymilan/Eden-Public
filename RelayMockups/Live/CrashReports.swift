import Foundation
#if os(iOS)
import MetricKit
#endif

nonisolated struct DiagnosticReport: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case crash, hang, cpu, disk, launch, metrics }

    let kind: Kind
    let appVersion: String
    let osVersion: String
    let payload: JSONValue

    enum CodingKeys: String, CodingKey {
        case kind, payload
        case appVersion = "app_version"
        case osVersion = "os_version"
    }

    init(kind: Kind, appVersion: String, osVersion: String, json: Data) throws {
        self.kind = kind
        self.appVersion = String(appVersion.unicodeScalars.prefix(32))
        self.osVersion = String(osVersion.unicodeScalars.prefix(64))
        payload = try JSONDecoder().decode(JSONValue.self, from: json)
    }
}

actor DiagnosticQueue {
    private nonisolated struct Pending: Codable {
        let id: UUID
        let report: DiagnosticReport
        var owner: String?
    }

    private let url: URL
    private let live: LiveStore
    private var pending: [Pending]?
    private var draining = false
    private var drainRequested = false

    init(url: URL, live: LiveStore) {
        self.url = url
        self.live = live
    }

    func enqueue(_ reports: [DiagnosticReport]) async {
        load()
        let owner = await live.me?.id
        pending?.append(contentsOf: reports.map { Pending(id: UUID(), report: $0, owner: owner) })
        // Record the payload before attempting delivery so it survives termination or loss of connectivity.
        do { try persist() } catch { return }
        await retry()
    }

    func retry() async {
        if draining { drainRequested = true; return }
        draining = true
        defer { draining = false }
        load()
        guard pending?.isEmpty == false else { return }
        do { try persist() } catch { return }
        repeat {
            drainRequested = false
            guard let owner = await live.me?.id else { return }
            for item in pending ?? [] where item.owner == nil || item.owner == owner {
                do {
                    if item.owner == nil, let index = pending?.firstIndex(where: { $0.id == item.id }) {
                        pending?[index].owner = owner
                        try persist()
                    }
                    let body = try JSONEncoder().encode(item.report)
                    _ = try await live.personalRequest("/api/me/diagnostics", method: "POST", body: body, owner: owner)
                    pending?.removeAll { $0.id == item.id }
                    try persist()
                } catch { return }
            }
        } while drainRequested
    }

    private func load() {
        guard pending == nil else { return }
        pending = (try? JSONDecoder().decode([Pending].self, from: Data(contentsOf: url))) ?? []
    }

    private func persist() throws {
        try CacheFiles.writeAtomically(JSONEncoder().encode(pending ?? []), to: url)
    }
}

#if os(iOS)
nonisolated final class CrashReports: NSObject, MXMetricManagerSubscriber, Sendable {
    let queue: DiagnosticQueue
    private let osVersion = ProcessInfo.processInfo.operatingSystemVersionString

    init(queue: DiagnosticQueue) {
        self.queue = queue
    }

    @MainActor func register() {
        MXMetricManager.shared.add(self)
        Task { await queue.retry() }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var reports: [DiagnosticReport] = []
        for payload in payloads {
            let diagnostics: [(DiagnosticReport.Kind, [MXDiagnostic])] = [
                (.crash, payload.crashDiagnostics ?? []),
                (.hang, payload.hangDiagnostics ?? []),
                (.cpu, payload.cpuExceptionDiagnostics ?? []),
                (.disk, payload.diskWriteExceptionDiagnostics ?? []),
                (.launch, payload.appLaunchDiagnostics ?? [])
            ]
            for (kind, items) in diagnostics {
                reports += items.compactMap {
                    try? DiagnosticReport(kind: kind, appVersion: $0.applicationVersion,
                                          osVersion: $0.metaData.osVersion, json: $0.jsonRepresentation())
                }
            }
        }
        submit(reports)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        submit(payloads.compactMap {
            try? DiagnosticReport(kind: .metrics, appVersion: $0.latestApplicationVersion,
                                  osVersion: $0.metaData?.osVersion ?? osVersion, json: $0.jsonRepresentation())
        })
    }

    private func submit(_ reports: [DiagnosticReport]) {
        guard !reports.isEmpty else { return }
        Task { await queue.enqueue(reports) }
    }
}
#endif
