import Foundation

/// The app variant comes from Info.plist, then DEBUG launch arguments, then the legacy bundle suffix.
/// Life A and B run on sample data; Life Next (c) and Life Canvas (d) run on live data.
enum Variant: String {
    case a, b, c, d

    static let current = resolve(info: Bundle.main.infoDictionary ?? [:],
                                 bundleID: Bundle.main.bundleIdentifier ?? "", args: LaunchArgs.all)

    static func resolve(info: [String: Any], bundleID: String, args: [String]) -> Variant {
        if let value = info["LifeVariant"] as? String, let variant = Variant(rawValue: value.lowercased()) {
            return variant
        }
        #if DEBUG
        if let i = args.firstIndex(of: "--variant"), args.indices.contains(i + 1),
           let variant = Variant(rawValue: args[i + 1].lowercased()) { return variant }
        #endif
        let id = bundleID.lowercased()
        if id.hasSuffix(".thread") { return .c }
        if id.hasSuffix(".canvas") { return .d }
        return id.hasSuffix("protob") ? .b : .a
    }

    var showsPrototypeUI: Bool {
        #if DEBUG
        return true
        #else
        return !usesLiveData
        #endif
    }

    var appName: String {
        switch self { case .a: "Life A"; case .b: "Life B"; case .c: "Eden"; case .d: "Life Canvas" }
    }
    var pitch: String {
        switch self {
        case .a: "One app, five tabs"
        case .b: "Do / Understand"
        case .c: "Today's conversation, pinned answers"
        case .d: "A page Eden composes"
        }
    }
    /// A public checkout uses the independent diary without a configured server.
    /// `--sample-data` (DEBUG only) shows a live variant on sample data, for simulator screenshots.
    var usesLiveData: Bool {
        guard let server = Bundle.main.object(forInfoDictionaryKey: "LifeServerURL") as? String,
              let service = URL(string: server), service.scheme == "https", service.host != nil else { return false }
        return (self == .c || self == .d) && !LaunchArgs.has("--sample-data")
    }
    /// Uses Life A's tab shell and its bar insets. Thread and Canvas borrow it until their own shells land.
    var layoutA: Bool { self != .b }
}

/// Launch arguments used for simulator demos and screenshots.
///
///     --variant a|b               which shell
///     --tab today|food|training|trends|care|do|understand
///     --look black|glass          appearance for this launch (also saved)
///     --accent green|indigo|...   accent for this launch (also saved)
///     --pretend now|morning|evening|monday
///     --open coach|settings|capture|workout
///     --demo-capture "2 eggs and toast"   runs the capture pipeline on typed text after launch
///     --start-workout             starts the next routine (shows the capsule)
///     --reset                     restores the seed before launch
///     --matcher-selfcheck         prints matcher results for sample phrases to the console
nonisolated enum LaunchArgs {
    #if DEBUG
    static let all = ProcessInfo.processInfo.arguments
    #else
    static let all: [String] = []
    #endif
    static func value(_ key: String) -> String? {
        #if DEBUG
        guard let i = all.firstIndex(of: key), i + 1 < all.count else { return nil }
        return all[i + 1]
        #else
        return nil
        #endif
    }
    static func has(_ key: String) -> Bool {
        #if DEBUG
        return all.contains(key)
        #else
        return false
        #endif
    }
}

/// The shipped app's identity, from Info.plist: the public build (Eden) sets `LifePublic`; the user's own builds don't.
nonisolated enum AppIdentity {
    static var isPublic: Bool {
        #if LIFE_PUBLIC
        true
        #else
        (Bundle.main.object(forInfoDictionaryKey: "LifePublic") as? String)?.uppercased() == "YES"
        #endif
    }
    static var name: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Life"
    }
}
