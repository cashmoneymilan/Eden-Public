import Foundation
import Observation

struct ActivityEntry: Codable, Identifiable {
    enum Source: String, Codable { case you, coach, fastPath }
    var id = UUID()
    var time: Date
    var summary: String
    var source: Source
    var undone = false
}

/// Persisted history; undo handles are intentionally session-only and shared with cards and toasts.
@Observable
final class ActivityModel {
    private(set) var entries: [ActivityEntry] = []
    @ObservationIgnored private var handles: [UUID: (() -> Bool, () -> Void)] = [:]

    func append(time: Date, summary: String, source: ActivityEntry.Source,
                canUndo: @escaping () -> Bool, undo: @escaping () -> Void) -> UUID {
        let entry = ActivityEntry(time: time, summary: summary, source: source)
        entries.insert(entry, at: 0)
        handles[entry.id] = (canUndo, undo)
        entries = Array(entries.prefix(200))
        let kept = Set(entries.map(\.id))
        handles = handles.filter { kept.contains($0.key) }
        return entry.id
    }

    func canUndo(_ id: UUID) -> Bool {
        guard entries.contains(where: { $0.id == id && !$0.undone }), let handle = handles[id] else { return false }
        return handle.0()
    }

    @discardableResult
    func undo(_ id: UUID) -> Bool {
        guard canUndo(id), let handle = handles.removeValue(forKey: id),
              let i = entries.firstIndex(where: { $0.id == id }) else { return false }
        handle.1()
        entries[i].undone = true
        return true
    }

    func load(_ entries: [ActivityEntry]) {
        self.entries = Array(entries.sorted { $0.time > $1.time }.prefix(200))
        handles = [:]
    }
}
