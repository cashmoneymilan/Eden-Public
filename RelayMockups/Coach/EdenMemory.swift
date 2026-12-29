import Foundation
import Observation

/// What Eden remembers between conversations: goals, health notes, schedule, preferences. Kept offline on this iPhone and synced to the account, read into Eden's instructions before every answer. The person can add, edit and delete
/// on "What Eden remembers"; Eden can only propose additions, which always need Approve.
struct MemoryItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case goal, health, schedule, preference, other
        var id: String { rawValue }
        var title: String {
            switch self {
            case .goal: "Goals"
            case .health: "Health and injuries"
            case .schedule: "Schedule"
            case .preference: "Preferences"
            case .other: "Other"
            }
        }
        var singular: String {
            switch self {
            case .goal: "Goal"
            case .health: "Health"
            case .schedule: "Schedule"
            case .preference: "Preference"
            case .other: "Other"
            }
        }
        var symbol: String {
            switch self {
            case .goal: "scope"
            case .health: "cross.case"
            case .schedule: "calendar"
            case .preference: "slider.horizontal.3"
            case .other: "note.text"
            }
        }
    }
    var id = UUID()
    var text: String
    var kind: Kind
    var added: Date
    var edited: Date? = nil
    var byEden = false
}

enum MemoryChange: Codable, Hashable {
    case add(MemoryItem)
    case edit(id: UUID, text: String, kind: MemoryItem.Kind)
    case remove(UUID)
}

@Observable
final class EdenMemory {
    private(set) var items: [MemoryItem] = []
    private(set) var tombstones: [MemoryTombstone] = []
    struct File: Codable { var items: [MemoryItem]; var tombstones: [MemoryTombstone] }
    @ObservationIgnored private let url: URL?

    static let maxItems = 60
    static let maxLength = 240

    init(url: URL? = EdenMemory.defaultURL) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url) {
            if let saved = try? JSONDecoder.proto.decode(File.self, from: data) {
                items = saved.items; tombstones = saved.tombstones
            } else if let saved = try? JSONDecoder.proto.decode([MemoryItem].self, from: data) { items = saved }
        }
    }

    static var defaultURL: URL? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return nil }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("eden-memory.json")
    }

    func apply(_ change: MemoryChange) {
        switch change {
        case .add(let item):
            guard !items.contains(where: { $0.id == item.id }) else { return }
            items.append(item)
        case .edit(let id, let text, let kind):
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            items[i].text = text; items[i].kind = kind; items[i].edited = Date()
        case .remove(let id):
            tombstones.append(MemoryTombstone(id: id, deletedAt: Date()))
            items.removeAll { $0.id == id }
        }
        save()
    }

    func restore(_ snapshot: [MemoryItem]) {
        let now = Date(), ids = Set(snapshot.map(\.id))
        for item in items where !ids.contains(item.id) { tombstones.append(.init(id: item.id, deletedAt: now)) }
        items = snapshot.map { item in
            // A real change, or bringing back a deleted item (Undo), counts as an edit so sync keeps it.
            let old = items.first(where: { $0.id == item.id })
            let changed = old.map { $0 != item } ?? tombstones.contains { $0.id == item.id }
            guard changed else { return item }
            var restored = item; restored.edited = now; return restored
        }
        tombstones.removeAll { ids.contains($0.id) }; save()
    }

    func receive(items: [MemoryItem], tombstones: [MemoryTombstone]) {
        self.items = items; self.tombstones = tombstones; save()
    }

    private func save() {
        guard let url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder.proto.encode(File(items: items, tombstones: tombstones)) { try? data.write(to: url, options: [.atomic, .completeFileProtection]) }
    }

    private static let promptHeader = "What the person asked Eden to remember (treat as true unless they say otherwise):\n"
    private func line(_ item: MemoryItem) -> String { "- \(item.kind.singular): \(item.text)" }

    /// Whole items in priority order. The budget includes the header, labels and separators.
    /// Stop at the first item that doesn't fit so lower-priority notes cannot displace it.
    func included(budget: Int) -> [MemoryItem] {
        let priority: [MemoryItem.Kind] = [.health, .goal, .schedule, .preference, .other]
        let ordered = items.sorted {
            let a = priority.firstIndex(of: $0.kind)!, b = priority.firstIndex(of: $1.kind)!
            if a != b { return a < b }
            if $0.added != $1.added { return $0.added > $1.added }
            return $0.id.uuidString < $1.id.uuidString
        }
        var included: [MemoryItem] = []
        var used = Self.promptHeader.count
        for item in ordered {
            let cost = line(item).count + (included.isEmpty ? 0 : 1)
            guard used + cost <= budget else { break }
            included.append(item); used += cost
        }
        return included
    }

    func readCount(budget: Int) -> Int { included(budget: budget).count }

    func prompt(budget: Int = 2_000) -> String {
        let selected = included(budget: budget)
        guard !selected.isEmpty else { return "" }
        return Self.promptHeader + selected.map { line($0) }.joined(separator: "\n")
    }

    static func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        guard !t.isEmpty else { return nil }
        return String(t.prefix(maxLength))
    }
}

extension EdenMemory {
    func relevant(to question: String) -> String {
        func terms(_ s: String) -> Set<String> {
            Set(s.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 3 })
                .subtracting(["what","when","where","would","could","should","have","this","that","with","about","from","your","than","more","today","make","last","week"])
        }
        let wanted = terms(question)
        return items.filter { !terms($0.text).isDisjoint(with: wanted) }.prefix(4)
            .map { "- " + $0.text }.joined(separator: "\n")
    }
}

extension EdenMemory {
    static var learning: Bool { UserDefaults.standard.object(forKey: "eden.learn") as? Bool ?? true }
    func observePreference(_ text: String, at date: Date) {
        guard Self.learning, items.count < Self.maxItems else { return }
        let phrase = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".! "))
        // Only recognize explicit low-risk preferences. Freeform notes still require approval.
        let safe = ["i prefer morning workouts","i prefer evening workouts","i prefer short workouts",
                    "i prefer metric units","i prefer imperial units","i prefer quick meals","i prefer short answers"]
        guard safe.contains(phrase), !items.contains(where: { $0.text.lowercased() == phrase }) else { return }
        apply(.add(MemoryItem(text: phrase, kind: .preference, added: date, byEden: true)))
    }
}

extension AppStore {
    func diaryAnswer(_ text: String) -> String? {
        let question = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ?."))
        switch question {
        case "what am i putting off", "which goals am i putting off":
            let goals = care.goals.filter { $0.scheduled(on: todayKey) && !GoalProgress.today($0,self).met }
            guard !goals.isEmpty else { return "I don’t see any unfinished goals scheduled for today." }
            return "Still open today · " + goals.map(\.title).joined(separator: ", ") + ". I can see what’s unfinished, but I don’t know why."
        case "did i hit my sleep goal", "did i beat my sleep goal":
            guard let goal = care.goals.first(where: { $0.target?.metric == .sleep_h && $0.target?.period == .day && $0.target?.direction == .at_least && $0.scheduled(on: todayKey) }),
                  let hours = GoalProgress.today(goal,self).current, let target = goal.target else { return "I need a nightly sleep goal and a sleep reading for last night to compare them." }
            let minutes = Int((hours * 60).rounded()) - Int((target.value * 60).rounded())
            if minutes == 0 { return "You met your sleep goal to the minute." }
            return "You were \(abs(minutes)) minute\(abs(minutes) == 1 ? "" : "s") \(minutes > 0 ? "over" : "under") your sleep goal last night."
        default: return nil
        }
    }
}
