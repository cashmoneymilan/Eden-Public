import Foundation
import Observation

/// What Coach may change on its own, per area. Kept on this device only (UserDefaults).
enum GRMode: String, CaseIterable, Codable {
    case ask, tell, off

    var title: String {
        switch self {
        case .ask: return "Ask first"
        case .tell: return "Tell me after"
        case .off: return "Off"
        }
    }

    /// The one line under each area's picker.
    var line: String {
        switch self {
        case .ask: return "Shows a card; nothing changes until you approve."
        case .tell: return "Saves right away, with Undo in What Eden did."
        case .off: return "Eden can't change this and will say so."
        }
    }

    /// Off is strictest, then Ask first.
    var strictness: Int { switch self { case .tell: 0; case .ask: 1; case .off: 2 } }
}

enum GRArea: String, CaseIterable, Codable {
    case food, workouts, plan, checkIns

    var title: String {
        switch self {
        case .food: return "Food logs"
        case .workouts: return "Workouts"
        case .plan: return "Plan & supplements"
        case .checkIns: return "Check-ins"
        }
    }

    var defaultMode: GRMode {
        switch self {
        case .food, .workouts: return .tell
        case .plan, .checkIns: return .ask
        }
    }
}

@Observable
final class GRSettings {
    private(set) var modes: [GRArea: GRMode]
    /// nil keeps the settings in memory only (tests, demos).
    @ObservationIgnored private let defaults: UserDefaults?
    static let key = "gr.modes"

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let saved = (defaults?.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
        var m: [GRArea: GRMode] = [:]
        for a in GRArea.allCases { m[a] = saved[a.rawValue].flatMap(GRMode.init(rawValue:)) ?? a.defaultMode }
        modes = m
    }

    func mode(_ a: GRArea) -> GRMode { modes[a] ?? a.defaultMode }

    func set(_ a: GRArea, _ mode: GRMode) {
        modes[a] = mode
        defaults?.set(Dictionary(uniqueKeysWithValues: modes.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: Self.key)
    }
}
