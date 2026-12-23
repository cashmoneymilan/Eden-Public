import SwiftUI
import Observation

// Onboarding (Life Next): a quick tour, then "Set up my plan" from his real data. Shown once after the first
// successful sign-in, re-openable from Settings → Tour. Every plan change runs through `ActionRegistry`, so it's in
// What Coach did with Undo; supplements go to the server's plan items through the existing `.supplement` action.
// Routine names, what ticks a plan item and what's tracked today are kept on this iPhone.
//
// Debug launch arg: --ob-open tour|plan   shows onboarding on launch.

enum OBStart: String, Identifiable { case tour, plan; var id: String { rawValue } }

/// Who's asking to show onboarding (Settings → Tour, first sign-in, the launch arg).
@MainActor @Observable
final class OBCenter {
    static let shared = OBCenter()
    var open: OBStart?
    /// Bumped when a device-only choice changes, so views reading UserDefaults-backed choices redraw.
    var revision = 0
}

/// Device-only onboarding choices (UserDefaults).
@MainActor
enum OBPrefs {
    static var defaults: UserDefaults = .standard
    static let seenKey = "ob.seen.v1"
    static let routineNamesKey = "ob.routineNames"
    static let untrackedKey = "ob.untracked"

    static var seen: Bool {
        get { defaults.bool(forKey: seenKey) }
        set { defaults.set(newValue, forKey: seenKey) }
    }

    /// Routine renames, original name → his name. Re-applied whenever the routines are re-read from the server.
    static var routineNames: [String: String] {
        get { defaults.dictionary(forKey: routineNamesKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: routineNamesKey); NotificationCenter.default.post(name: .docTrainingChanged, object: nil) }
    }

    /// Plan items he chose not to track on a day (by wording). Only the current day is kept.
    static func untracked(on day: DayKey) -> Set<String> {
        _ = OBCenter.shared.revision
        let all = defaults.dictionary(forKey: untrackedKey) as? [String: [String]] ?? [:]
        return Set(all[day] ?? [])
    }

    static func setUntracked(_ set: Set<String>, on day: DayKey) {
        defaults.set(set.isEmpty ? [:] : [day: Array(set).sorted()], forKey: untrackedKey)
        OBCenter.shared.revision += 1
    }

    /// Puts his routine names back over freshly read routines. Duplicates (an old and a new name both in history)
    /// collapse into one.
    static func applyRoutineNames(_ store: AppStore) {
        let map = routineNames
        guard !map.isEmpty else { return }
        var seen = Set<String>()
        var out: [Routine] = []
        var changed = false
        for var r in store.training.routines {
            if let new = map[r.name] { r.name = new; changed = true }
            if seen.insert(r.name.lowercased()).inserted { out.append(r) } else { changed = true }
        }
        if changed { store.training.routines = out }
    }
}

extension AppStore {
    /// Plan items tracked today (all, unless he set some aside in onboarding).
    var lbTrackedPlan: [Int] {
        let off = OBPrefs.untracked(on: todayKey)
        return care.commandments.indices.filter { i in
            guard !off.contains(care.commandments[i]) else { return false }
            guard care.planItemIDs.indices.contains(i), let id = care.planItemIDs[i], let goal = care.goal(id) else { return true }
            return goal.scheduled(on: todayKey)
        }
    }

    var lbPlanTotal: Int { lbTrackedPlan.count }
}

// MARK: Actions (device-only, undoable)

extension ActionRegistry {
    func obRenameRoutine(from old: String, to raw: String) throws -> Applied {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure(message: "A routine needs a name.") }
        guard let i = store.training.routines.firstIndex(where: { $0.name == old }) else {
            throw Failure(message: "\(old) isn't one of your routines any more.")
        }
        guard name != old else { throw Failure(message: "That's already its name.") }
        guard !store.training.routines.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.name != old }) else {
            throw Failure(message: "You already have a routine called \(name).")
        }
        let before = store.training.routines, beforeMap = OBPrefs.routineNames
        var map = beforeMap
        let original = map.first { $0.value == old }?.key ?? old
        map[original] = original == name ? nil : name
        OBPrefs.routineNames = map
        store.training.routines[i].name = name
        let id = store.training.routines[i].id
        return Applied(summary: "Routine renamed to \(name) (on this iPhone)",
                       canUndo: { [store] in store.training.routines.first { $0.id == id }?.name == name }) { [store] in
            OBPrefs.routineNames = beforeMap
            if let j = store.training.routines.firstIndex(where: { $0.id == id }) {
                store.training.routines[j].name = before.first { $0.id == id }?.name ?? old
            }
        }
    }

    func obPlanBacking(_ text: String, _ backing: PlanBacking) throws -> Applied {
        guard store.care.commandments.contains(text) else { throw Failure(message: "That plan item changed.") }
        let before = store.chat.planBacking[text]
        store.chat.setBacking(text, backing)
        return Applied(summary: "\(text): \(backing.title.prefix(1).lowercased() + backing.title.dropFirst())") {
            store.chat.setBacking(text, before)
        }
    }

    func obTrackPlan(_ text: String, day: DayKey, on: Bool) throws -> Applied {
        guard store.care.commandments.contains(text) else { throw Failure(message: "That plan item changed.") }
        guard day == store.todayKey else { throw Failure(message: "The day has changed.") }
        let before = OBPrefs.untracked(on: day)
        var set = before
        if on { set.remove(text) } else { set.insert(text) }
        guard set != before else { throw Failure(message: on ? "Already tracked today." : "Already set aside today.") }
        OBPrefs.setUntracked(set, on: day)
        return Applied(summary: on ? "Tracking \(text) today" : "Not tracking \(text) today",
                       canUndo: { OBPrefs.untracked(on: day) == set }) {
            OBPrefs.setUntracked(before, on: day)
        }
    }
}
