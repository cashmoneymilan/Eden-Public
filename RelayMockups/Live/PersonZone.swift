import Foundation
import os

/// The time zone that decides "what day it is" for this person: which day a meal, a dose or a WHOOP night
/// belongs to. It follows the iPhone's zone; LiveStore tells the server when the two differ, so the app and
/// the server agree on day boundaries. Replaces the old fixed America/Toronto.
nonisolated enum PersonZone {
    static let key = "life.timeZone"

    private static let zone = OSAllocatedUnfairLock(initialState:
        UserDefaults.standard.string(forKey: key).flatMap(TimeZone.init(identifier:)))
    static var current: TimeZone { zone.withLock { $0 } ?? .current }

    private struct Settings {
        let zone: TimeZone
        let calendar: Calendar
        let dayFormatter: DateFormatter
        init(_ zone: TimeZone) {
            self.zone = zone
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            self.calendar = calendar
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = zone
            formatter.dateFormat = "yyyy-MM-dd"
            dayFormatter = formatter
        }
    }
    private static let settings = OSAllocatedUnfairLock(initialState: Settings(current))
    private static var currentSettings: Settings {
        let zone = current
        return settings.withLock { cached in
            if cached.zone != zone { cached = Settings(zone) }
            return cached
        }
    }
    static var calendar: Calendar { currentSettings.calendar }
    static func day(_ date: Date) -> String { currentSettings.dayFormatter.string(from: date) }

    static func adopt(_ identifier: String) {
        guard let adopted = TimeZone(identifier: identifier) else { return }
        zone.withLock {
            UserDefaults.standard.set(identifier, forKey: key)
            $0 = adopted
        }
    }
}

/// GET /api/me: the signed-in person.
nonisolated struct PersonAccount: Equatable, Sendable {
    var id: String
    var name: String?
    var email: String?
    var timeZone: String?
    var units: WeightUnit
    var legacyOwner: Bool
    /// Agents (Poke, the Mac bridge) can read but not change account settings.
    var canEdit: Bool

    init(_ json: JSONValue) {
        id = json["id"].string
        name = json["name"].string
        email = json["email"].string
        timeZone = json["time_zone"].string
        units = WeightUnit(rawValue: json["units"].string) ?? .lb
        legacyOwner = json["legacy_owner"].bool
        canEdit = json["agent"] == .null
    }
}

/// GET /api/whoop: this person's own WHOOP sign-in on the server.
nonisolated struct WhoopConnection: Equatable, Sendable {
    var configured: Bool
    var connected: Bool
    /// The legacy owner's days also arrive through his private bridge.
    var bridge: Bool
    var needsReconnect: Bool
    var lastSync: Date?

    init(_ json: JSONValue) {
        configured = json["configured"].bool
        connected = json["connected"].bool
        bridge = json["bridge"].bool
        needsReconnect = json["needsReconnect"].bool
        lastSync = json["lastSyncAt"].number.map { Date(timeIntervalSince1970: $0) }
    }
}

extension PersonZone {
    /// "Toronto · EDT"
    static var cityName: String {
        let zone = current
        let city = zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
        return city + " · " + (zone.abbreviation() ?? "")
    }
}
