import Foundation

// Lossless transport for versioned service records, including unknown fields.
nonisolated enum JSONValue: Codable, Equatable, Sendable {
    case object([String: JSONValue]), array([JSONValue]), string(String), number(Double), bool(Bool), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else { self = .array(try c.decode([JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
    subscript(_ key: String) -> JSONValue { if case .object(let d) = self { return d[key] ?? .null }; return .null }
    var array: [JSONValue] { if case .array(let a) = self { return a }; return [] }
    var object: [String: JSONValue] { if case .object(let a) = self { return a }; return [:] }
    var string: String { if case .string(let s) = self { return s }; return "" }
    var number: Double? { if case .number(let n) = self { return n }; return nil }
    var bool: Bool { self == .bool(true) }
    var display: String {
        switch self { case .string(let s): return s; case .number(let n): return n.formatted(.number.precision(.fractionLength(0...2))); case .bool(let b): return b ? "Yes" : "No"; default: return "—" }
    }
    static func text(_ s: String) -> JSONValue { .string(s) }
    static func decimal(_ s: String) -> JSONValue { Double(s).map(JSONValue.number) ?? .null }
    static func personDay(_ date: Date = .now) -> String {
        PersonZone.day(date)
    }
}

nonisolated struct ServiceCommand: Codable, Identifiable, Sendable {
    var request_id: String = UUID().uuidString
    var resource: String
    var payload: JSONValue
    var correction: JSONValue? = nil
    var id: String { request_id }
}

/// Observable lifecycle of one write, keyed by its stable request ID.
/// queued → sending → saved / needsAnswer (removed from the queue after readback),
/// or → failed (server rejected it; stays in the queue until discarded or edited and resent).
nonisolated enum RequestState: Codable, Equatable, Sendable {
    case queued
    case sending
    case saved(recordID: String)
    case needsAnswer(recordID: String, questions: [String])
    case failed(message: String, status: Int?)

    var isSettled: Bool {
        switch self { case .saved, .needsAnswer: return true; default: return false }
    }
    var label: String {
        switch self {
        case .queued: return "Queued"
        case .sending: return "Saving…"
        case .saved: return "Saved"
        case .needsAnswer: return "Needs answer"
        case .failed: return "Not saved"
        }
    }
}

nonisolated struct PendingCommand: Codable, Identifiable, Sendable {
    var command: ServiceCommand
    var message: String = "Waiting to sync"
    /// Server rejected the request (4xx). Kept for source compatibility; mirrors `state == .failed`.
    var blocked = false
    var state: RequestState = .queued
    var attempts = 0
    var nextAttemptAt: Date? = nil
    var createdAt: Date = .now
    var lastStatus: Int? = nil
    var id: String { command.id }

    init(command: ServiceCommand, message: String = "Waiting to sync", blocked: Bool = false) {
        self.command = command; self.message = message; self.blocked = blocked
        self.state = blocked ? .failed(message: message, status: nil) : .queued
    }
    private enum CodingKeys: String, CodingKey { case command, message, blocked, state, attempts, nextAttemptAt, createdAt, lastStatus }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        command = try c.decode(ServiceCommand.self, forKey: .command)
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? "Waiting to sync"
        blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked) ?? false
        let decoded = try c.decodeIfPresent(RequestState.self, forKey: .state)
        // An interrupted send is just queued again on the next launch; the server dedupes by request_id.
        switch decoded {
        case .some(.failed(let m, let s)): state = .failed(message: m, status: s)
        case .some, .none: state = blocked ? .failed(message: message, status: nil) : .queued
        }
        attempts = try c.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
        nextAttemptAt = try c.decodeIfPresent(Date.self, forKey: .nextAttemptAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        lastStatus = try c.decodeIfPresent(Int.self, forKey: .lastStatus)
    }
}

/// Result of a write that has left the queue (server acknowledged and read back).
nonisolated struct SaveReceipt: Codable, Identifiable, Sendable, Equatable {
    var requestID: String
    var resource: String
    var state: RequestState
    var payload: JSONValue
    var settledAt: Date = .now
    var id: String { requestID }
}

/// Identity of the last production workbook this device verified against the server.
nonisolated struct VerifiedWorkspace: Codable, Equatable, Sendable {
    var workbook: String
    var environment: String
    var account: String
    var checkedAt: Date
    /// The server's own write switch at verification time.
    var writesEnabled: Bool
}

nonisolated struct ServiceCache: Codable, Sendable {
    var workspace: JSONValue = .null
    var health: JSONValue = .null
    var context: JSONValue = .null
    var outbox: [PendingCommand] = []
    var training: JSONValue? = nil
    var groceries: JSONValue? = nil
    // MARK: Trends & body (/api/native/trends, /api/native/body)
    var trends: JSONValue? = nil
    var body: JSONValue? = nil
}

nonisolated enum SourceRules {
    static func observedStrain(_ r: JSONValue) -> Double? {
        guard usableWhoop(r), r["manual_override"]["invalid"].bool == false,
              let strain = r["cycle"]["strain"].number, strain.isFinite, (0...21).contains(strain) else { return nil }
        return strain
    }
    static func usableWhoop(_ r: JSONValue) -> Bool {
        r["data_status"].string == "finalized" && r["valid_for_model"].bool
    }
    static func completedEnergy(_ r: JSONValue) -> Bool {
        usableWhoop(r) && r["day_completion"].string == "completed_day" && r["calories_valid_for_weight_loss_model"].bool
    }
    static func activeCatalog(_ records: [JSONValue]) -> [JSONValue] {
        let superseded = Set(records.filter { $0["state"].string == "confirmed" || $0["state"].string == "void" }.map { $0["supersedes"].string }.filter { !$0.isEmpty })
        return records.filter { $0["state"].string != "void" && !superseded.contains($0["id"].string) }
    }
}

nonisolated struct HealthPoint: Identifiable {
    let date: Date
    let value: Double
    var id: Date { date }
}
nonisolated enum HealthSeries {
    static func date(_ value: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        iso.formatOptions.insert(.withFractionalSeconds)
        if let date = iso.date(from: value) { return date }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = PersonZone.current; f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
        return f.date(from: value)
    }
    static func whoop(_ rows: [JSONValue], section: String, key: String, divisor: Double = 1) -> [HealthPoint] {
        rows.compactMap { r in
            guard SourceRules.usableWhoop(r), section != "cycle" || SourceRules.completedEnergy(r),
                  let date = date(r["date"].string), let n = r[section][key].number, n.isFinite, n >= 0, divisor > 0 else { return nil }
            return HealthPoint(date: date, value: n/divisor)
        }.sorted { $0.date < $1.date }
    }
    static func weights(_ rows: [JSONValue]) -> [HealthPoint] {
        rows.compactMap { r in
            guard let date = date(r["measuredAt"].string), let n = r["pounds"].number, n.isFinite, n > 0 else { return nil }
            return HealthPoint(date: date, value: n)
        }.sorted { $0.date < $1.date }
    }
    static func stageMinutes(_ text: String) -> Double? {
        let pieces = text.split(separator: " "); var minutes = 0.0
        guard !pieces.isEmpty else { return nil }
        for piece in pieces {
            guard let value = Double(piece.dropLast()), value >= 0 else { return nil }
            if piece.last == "h" { minutes += value*60 } else if piece.last == "m" { minutes += value } else { return nil }
        }
        return minutes
    }
}

/// A plain-language failure from the Life service layer (ported from the production app's Models.swift).
nonisolated enum EntryError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}
