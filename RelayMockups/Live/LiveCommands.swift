import Foundation
import CryptoKit

/// A snapshot of what an action changed, retained across refreshes and self-test relaunches.
struct LiveWrite: Codable {
    enum Content: Codable {
        case food(FoodEntry), workout(Workout), dose(SupplementDose), checkIn(CheckIn), journal(JournalEntry), weighIn(WeighIn)
        case record(resource: String, payload: JSONValue)
    }
    var requestID = "lifeproto-" + UUID().uuidString.lowercased()
    var target: String
    var content: Content
    var serverID: String? = nil
    var revision: Int? = nil
    var previousRequestID: String? = nil
    var previous: Content? = nil
    var removal = false
    var cancelOnlyUndo: Bool? = nil
    var settled = false
    var reverted = false
    var commands: [ServiceCommand] = []
    var undoCommands: [ServiceCommand] = []
    var undoFinished = false
    /// When this change was made on the phone (nil for writes saved before this field existed).
    var createdAt: Date? = nil
    // Pantry events and lot corrections retain snapshots across refresh and Undo.
    var pantryBefore: GroceryModel.Pantry? = nil
    var pantryAfter: GroceryModel.Pantry? = nil
    // Targets are new ledger records (Undo voids), with a separate optimistic UI snapshot.
    var targetsBefore: FoodModel.Targets? = nil
    var targetsSourceBefore: String? = nil
    var targetsDateBefore: DayKey? = nil
    /// Saved and confirmed, or undone everywhere: nothing left to send for it.
    var finished: Bool { reverted ? undoFinished : settled }

    var isPantryWrite: Bool { pantryBefore != nil || pantryAfter != nil }

    var resource: String {
        switch content {
        case .food: "intakes"
        case .workout: "workouts"
        case .dose: "supplements"
        case .checkIn: "checkins"
        case .journal: "journal"
        case .weighIn: "weigh-ins"
        case .record(let resource, _): resource
        }
    }
    static func food(_ e: FoodEntry, removal: Bool = false) -> Self {
        Self(target: "food:\(e.id)", content: .food(e), serverID: e.serverID, revision: e.revision,
             previousRequestID: e.requestID, previous: removal ? .food(e) : nil, removal: removal)
    }
    static func workout(_ w: Workout, before: Workout? = nil) -> Self {
        Self(target: "workout:\(w.id)", content: .workout(w), serverID: w.serverID, revision: w.revision,
             previousRequestID: w.requestID, previous: before.map(Content.workout))
    }
    static func dose(_ d: SupplementDose) -> Self {
        Self(target: "dose:\(d.id)", content: .dose(d))
    }
    static func checkIn(_ c: CheckIn, before: CheckIn?) -> Self {
        Self(target: "checkin:\(c.day)", content: .checkIn(c), serverID: before?.serverID,
             revision: before?.revision, previousRequestID: before?.requestID, previous: before.map(Content.checkIn))
    }
    static func weighIn(_ e: WeighIn, removal: Bool = false) -> Self {
        Self(requestID: removal ? "lifeproto-" + UUID().uuidString.lowercased() : "life-weigh-" + e.id.uuidString.lowercased(),
             target: "weigh-in:\(e.id)", content: .weighIn(e), serverID: e.serverID, revision: e.revision,
             previousRequestID: removal ? e.requestID : nil, previous: removal ? .weighIn(e) : nil, removal: removal)
    }
    static func journal(_ j: JournalEntry) -> Self { Self(target: "journal:\(j.id)", content: .journal(j)) }
}

/// Pure command construction: no store, queue, clock reads or network. All dates come from the snapshots.
@MainActor
enum LiveCommands {
    static func build(_ write: LiveWrite, foods: [FoodDef] = [], library: [FoodDef] = [],
                      test: Bool = false, appName: String = "Life") -> [ServiceCommand] {
        if write.removal {
            guard let id = write.serverID else { return [] }
            return [void(requestID: write.requestID, resource: write.resource, id: id,
                         revision: write.revision, reason: write.target.hasPrefix("half-saved:") ? "Cleared in Fresh start" : "Removed in \(appName)", test: test)]
        }
        var payload: [String: JSONValue] = [:]
        var prerequisites: [ServiceCommand] = []
        switch write.content {
        case .food(let e):
            var estimated = false, unknownWeight = false
            let components: [JSONValue] = e.items.enumerated().map { index, item in
                if let capture = item.capture {
                    estimated = estimated || capture.payload["verification_status"].string == "estimate"
                    if capture.existingID == nil && !prerequisites.contains(where: { $0.id == capture.requestID }) {
                        prerequisites.append(ServiceCommand(request_id: capture.requestID, resource: "foods", payload: capture.payload))
                    }
                    return .object(["kind": .string("foods"), "id": .string(capture.foodID),
                                    "quantity": .number(item.qty), "unit": .string(capture.unit)])
                }
                let definition = (foods + library).first { $0.id == item.foodID }
                let knownGrams = definition.map { item.qty * $0.grams }
                    ?? (item.foodID?.hasPrefix("srv:") == true ? item.qty : nil)
                let grams = knownGrams.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 100
                unknownWeight = unknownWeight || knownGrams == nil
                let match = item.source == .estimate ? nil : foods.first { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
                let foodID: String
                if let id = item.foodID, id.hasPrefix("srv:") {
                    foodID = String(id.dropFirst(4))
                    estimated = estimated || definition?.estimate == true || item.source == .estimate || item.source == .photo
                } else if let match {
                    foodID = String(match.id.dropFirst(4))
                    estimated = estimated || match.estimate
                } else {
                    estimated = true
                    let request = "lifeproto-" + uuid5(write.requestID + ":estimate:\(index)")
                    foodID = uuid5(request + ":foods")
                    let nutrients: JSONValue = .object(["kcal": .number(item.kcal), "protein_g": .number(item.protein),
                                                       "carbs_g": .number(item.carbs), "fat_g": .number(item.fat)])
                    let evidence = "Reviewed estimate in \(appName). " + (knownGrams == nil ? "portion weight not measured" : item.amount)
                        + (item.sourceURL.map { "; numbers from \($0)" } ?? "")
                    prerequisites.append(ServiceCommand(request_id: request, resource: "foods", payload: .object([
                        "name": .string(item.name), "preparation": .string("as eaten"), "basis_quantity": .number(grams),
                        "basis_unit": .string("g"), "nutrients": nutrients, "verification_status": .string("estimate"),
                        "provider": .string("ai"), "estimate_confidence": .string(item.estimateConfidence ?? "low"),
                        "estimate_description": .string(String((e.heard ?? item.name).prefix(500))),
                        "evidence": .string(tag(evidence, test: test))])))
                }
                return .object(["kind": .string("foods"), "id": .string(foodID), "quantity": .number(grams), "unit": .string("g")])
            }
            payload = dateTime(e.time)
            payload["consumed"] = .bool(true); payload["components"] = .array(components)
            payload["evidence"] = .string((e.heard ?? "Logged in \(appName)") + (unknownWeight ? "; portion weight not measured" : ""))
            if estimated { payload["estimate_confirmed"] = .bool(true) }
        case .workout(let w):
            let exercises: [JSONValue] = w.exercises.compactMap { exercise in
                let sets = exercise.sets.filter { $0.done && !$0.warmup }
                guard !sets.isEmpty else { return nil }
                return .object(["name": .string(exercise.name), "sets": .array(sets.enumerated().map { index, set in
                    .object(["order": .string(String(index + 1)), "weight": .number(set.weight ?? 0), "reps": .number(Double(set.reps))])
                })])
            }
            payload = ["name": .string(w.name), "date": .string(format(w.start, "yyyy-MM-dd")),
                       "started_local": .string(format(w.start, "yyyy-MM-dd HH:mm:ss")),
                       "duration_seconds": .number(max(0, (w.end ?? w.start).timeIntervalSince(w.start))),
                       "weight_unit": .string("lb"), "exercises": .array(exercises),
                       "evidence": .string("Completed by the user in \(appName)")]
            if write.serverID == nil {
                payload["origin"] = .string("native"); payload["source_key"] = .string(w.id.uuidString)
            }
        case .dose(let d):
            payload = dateTime(d.time)
            payload["product_id"] = .string(d.supplementID); payload["consumed"] = .bool(true)
            if let (quantity, unit) = dose(d.dose) { payload["quantity"] = .number(quantity); payload["unit"] = .string(unit) }
            payload["evidence"] = .string("Taken in \(appName): \(d.dose)")
        case .checkIn(let c):
            payload = ["date": .string(format(c.time, "yyyy-MM-dd")), "kind": .string("daily")]
            var notes = [String]()
            for score in c.scores {
                if [.energy, .mood, .soreness].contains(score.kind) { payload[score.kind.rawValue] = .number(Double(score.value)) }
                if [.sleep, .stress].contains(score.kind) || score.quote?.isEmpty == false {
                    notes.append("\(score.kind.title) \(score.value)/5" + (score.quote.map { " (\($0))" } ?? ""))
                }
            }
            if let note = c.note, !note.isEmpty { notes.append(note) }
            payload["note"] = notes.isEmpty ? .null : .string(notes.joined(separator: "\n"))
            // Explicit nulls clear old values when correcting today's check-in.
            for key in ["energy", "mood", "soreness"] where payload[key] == nil { payload[key] = .null }
        case .weighIn(let e):
            payload = ["date": .string(format(e.time, "yyyy-MM-dd")),
                       "measured_at": .string(format(e.time, "yyyy-MM-dd HH:mm")),
                       "pounds": .number(e.weight), "source": .string("life-app")]
        case .journal(let j):
            payload = ["date": .string(format(j.date, "yyyy-MM-dd")), "body": .string(j.text)]
        case .record(_, let json): payload = json.object
        }
        if write.resource == "shopping", write.serverID != nil, case .record(_, let before) = write.previous {
            let keys = Set(payload.keys).union(before.object.keys)
            payload = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
                let value = payload[key] ?? .null
                return before[key] == value && !(key == "position" && payload[key] != nil) ? nil : (key, value)
            })
        }
        // Care accepts common `evidence` too (it is extracted before resource validation).
        if !["weigh-ins", "targets", "shopping"].contains(write.resource) {
            payload["evidence"] = .string(tag(payload["evidence"]?.string ?? "Saved in \(appName)", test: test))
        }
        let correction = write.serverID.map { correction(id: $0, revision: write.revision) }
        prerequisites.append(ServiceCommand(request_id: write.requestID, resource: write.resource,
                                            payload: .object(payload), correction: correction))
        return prerequisites
    }

    static func void(requestID: String, resource: String, id: String, revision: Int?, reason: String, test: Bool) -> ServiceCommand {
        // Catalog retirement accepts exactly these two payload fields; TEST belongs in the reason.
        ServiceCommand(request_id: requestID, resource: resource,
                       payload: resource == "shopping" ? .object(["void": .bool(true)]) : .object(["void": .bool(true), "reason": .string(tag(reason, test: test))]),
                       correction: correction(id: id, revision: revision))
    }
    static func correction(id: String, revision: Int?) -> JSONValue {
        .object(["id": .string(id), "expected_revision": .number(Double(revision ?? 1))])
    }
    nonisolated static func dose(_ text: String) -> (Double, String)? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard parts.count == 2, let value = Double(parts[0].replacingOccurrences(of: ",", with: "")), value.isFinite, value > 0 else { return nil }
        return (value, String(parts[1]))
    }
    static func schedule(dose: String, timing: String) -> JSONValue {
        let text = [dose, timing].filter { !$0.isEmpty }.joined(separator: " · ")
        guard !text.isEmpty else { return .object(["type": .string("daily")]) }
        return .object(["type": .string("weekly_plan"), "plan": .object(Dictionary(uniqueKeysWithValues:
            (1...7).map { (String($0), .string(text)) }))])
    }
    nonisolated static func scheduleParts(_ schedule: JSONValue) -> (dose: String, timing: String)? {
        guard schedule["type"].string == "weekly_plan", schedule["plan"].object.count == 7,
              Set(schedule["plan"].object.values.map(\.string)).count == 1 else { return nil }
        let text = schedule["plan"]["1"].string
        let pieces = text.components(separatedBy: " · ")
        guard pieces.count == 2, dose(pieces[0]) != nil else { return nil }
        return (pieces[0], pieces[1])
    }
    static func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = PersonZone.current; f.dateFormat = pattern
        return f.string(from: date)
    }
    private static func dateTime(_ date: Date) -> [String: JSONValue] {
        ["date": .string(format(date, "yyyy-MM-dd")), "time": .string(format(date, "HH:mm"))]
    }
    private static func tag(_ text: String, test: Bool) -> String { test && !text.hasPrefix("TEST ") ? "TEST " + text : text }
    /// Same UUIDv5 URL namespace as the production FoodCommands, for dependent estimate creates.
    static func uuid5(_ name: String) -> String {
        let namespace: [UInt8] = [0x6b, 0xa7, 0xb8, 0x11, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]
        var hash = Insecure.SHA1(); hash.update(data: Data(namespace)); hash.update(data: Data(name.utf8))
        var bytes = Array(hash.finalize().prefix(16)); bytes[6] = (bytes[6] & 15) | 80; bytes[8] = (bytes[8] & 63) | 128
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        return [hex.prefix(8), hex.dropFirst(8).prefix(4), hex.dropFirst(12).prefix(4), hex.dropFirst(16).prefix(4), hex.dropFirst(20)].map(String.init).joined(separator: "-")
    }
}
