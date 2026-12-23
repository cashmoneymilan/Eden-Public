import SwiftUI
import Observation

/// A person's preferred Coach provider; Automatic follows current availability.
enum CoachEngine: String, Codable, CaseIterable {
    case auto, chatgpt, appleOnDevice, applePrivateCloud

    var title: String {
        switch self {
        case .auto: "Automatic"
        case .chatgpt: "ChatGPT"
        case .appleOnDevice: "Apple on this iPhone"
        case .applePrivateCloud: "Apple private cloud"
        }
    }

    func resolved(chatGPTConnected: Bool, onDeviceAvailable: Bool, privateCloudAvailable: Bool) -> CoachEngine? {
        switch self {
        case .auto:
            if chatGPTConnected { return .chatgpt }
            if privateCloudAvailable { return .applePrivateCloud }
            return onDeviceAvailable ? .appleOnDevice : nil
        case .chatgpt: return chatGPTConnected ? self : nil
        case .appleOnDevice: return onDeviceAvailable ? self : nil
        case .applePrivateCloud: return privateCloudAvailable ? self : nil
        }
    }
}

enum NudgeKind: String, Codable, CaseIterable {
    case save, recovery, missedMeal, bedtime
    case retiredProtein = "protein" // Still decode old saved actions and preferences.
    static let allCases: [Self] = [.save, .recovery, .missedMeal, .bedtime]
    var title: String {
        switch self {
        case .save: "A save didn't go through"
        case .recovery: "Low recovery on a lifting day"
        case .retiredProtein: "Protein behind at 5 PM"
        case .missedMeal: "A usual meal not logged"
        case .bedtime: "Bedtime, when late nights cost you sleep"
        }
    }
}

enum Appearance: String, CaseIterable {
    case light, dark, system
    var title: String { rawValue.capitalized }
}

enum KeepChats: String, Codable, CaseIterable {
    case days90, year, forever
    var days: Int? { switch self { case .days90: 90; case .year: 365; case .forever: nil } }
    var title: String { switch self { case .days90: "90 days"; case .year: "A year"; case .forever: "Forever" } }
}

/// Look and behaviour settings. Saved in UserDefaults, so "Reset sample data" leaves them alone.
@Observable
final class SettingsModel {
    var weightUnit: WeightUnit { didSet { defaults.set(weightUnit.rawValue, forKey: "weightUnit") } }
    var keepChats: KeepChats { didSet { defaults.set(keepChats.rawValue, forKey: "keepChats") } }
    var coachEngine: CoachEngine { didSet { defaults.set(coachEngine.rawValue, forKey: "coachEngine") } }
    var appearance: Appearance { didSet { save() } }
    var accent: Accent { didSet { save() } }
    var coachCheckIns: Bool { didSet { save() } }
    var careReminders: Bool { didSet { save() } }
    private var selectedNudges: Set<NudgeKind>
    var nudges: Set<NudgeKind> {
        get { selectedNudges }
        set {
            selectedNudges = newValue.intersection(NudgeKind.allCases)
            defaults.set(selectedNudges.map(\.rawValue).sorted(), forKey: "nudges")
        }
    }
    var autoSave: Bool { didSet { defaults.set(autoSave, forKey: "autoSave") } }
    /// Countdown in seconds when auto-save is on. 0 saves immediately.
    var countdown: Int { didSet { save() } }
    var doseCalculator: Bool { didSet { defaults.set(doseCalculator, forKey: "doseCalculator") } }
    /// nil follows the server default. The short-lived Cartesia pass is never persisted here.
    var coachVoiceID: String? { didSet { defaults.set(coachVoiceID, forKey: "coachVoiceID") } }
    /// Off: no conversations, no Eden line on Today, no check-in notifications, no voice. Logging stays (Log button).
    var edenEnabled = true { didSet { defaults.set(edenEnabled, forKey: "edenEnabled") } }

    var checkInMidday: Bool { didSet { defaults.set(checkInMidday, forKey: "checkInMidday") } }
    var checkInEvening: Bool { didSet { defaults.set(checkInEvening, forKey: "checkInEvening") } }
    var middayTime: Int { didSet { defaults.set(middayTime, forKey: "middayTime") } }
    var eveningTime: Int { didSet { defaults.set(eveningTime, forKey: "eveningTime") } }
    var quietStart: Int { didSet { defaults.set(quietStart, forKey: "quietStart") } }
    var quietEnd: Int { didSet { defaults.set(quietEnd, forKey: "quietEnd") } }
    var excusedWeeks: Set<DayKey> { didSet { defaults.set(excusedWeeks.sorted(), forKey: "streak.excusedWeeks") } }
    var restoredAtWeeks: Set<DayKey> { didSet { defaults.set(restoredAtWeeks.sorted(), forKey: "streak.restoredAtWeeks") } }
    var checkInTiming: CheckInTiming {
        get { CheckInTiming(middayEnabled: checkInMidday, eveningEnabled: checkInEvening, midday: middayTime, evening: eveningTime, quietStart: quietStart, quietEnd: quietEnd) }
        set {
            checkInMidday = newValue.middayEnabled; checkInEvening = newValue.eveningEnabled
            middayTime = newValue.midday; eveningTime = newValue.evening
            quietStart = newValue.quietStart; quietEnd = newValue.quietEnd
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, locale: Locale = .current) {
        self.defaults = defaults
        weightUnit = WeightUnit(rawValue: defaults.string(forKey: "weightUnit") ?? "") ?? .defaultUnit(for: locale)
        keepChats = KeepChats(rawValue: defaults.string(forKey: "keepChats") ?? "") ?? .forever
        checkInMidday = defaults.object(forKey: "checkInMidday") as? Bool ?? true
        checkInEvening = defaults.object(forKey: "checkInEvening") as? Bool ?? true
        middayTime = defaults.object(forKey: "middayTime") as? Int ?? 750
        eveningTime = defaults.object(forKey: "eveningTime") as? Int ?? 1230
        quietStart = defaults.object(forKey: "quietStart") as? Int ?? 1320
        quietEnd = defaults.object(forKey: "quietEnd") as? Int ?? 420
        excusedWeeks = Set(defaults.stringArray(forKey: "streak.excusedWeeks") ?? [])
        restoredAtWeeks = Set(defaults.stringArray(forKey: "streak.restoredAtWeeks") ?? [])

        coachEngine = CoachEngine(rawValue: defaults.string(forKey: "coachEngine") ?? "") ?? .auto
        doseCalculator = defaults.bool(forKey: "doseCalculator")
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .dark
        accent = Accent(rawValue: defaults.string(forKey: "accent") ?? "") ?? .green
        coachCheckIns = defaults.object(forKey: "coachCheckIns") as? Bool ?? true
        careReminders = defaults.object(forKey: "careReminders") as? Bool ?? true
        selectedNudges = Set(defaults.stringArray(forKey: "nudges")?.compactMap(NudgeKind.init(rawValue:)) ?? NudgeKind.allCases).intersection(NudgeKind.allCases)
        autoSave = defaults.object(forKey: "autoSave") as? Bool ?? true
        countdown = defaults.object(forKey: "countdown") as? Int ?? 5
        coachVoiceID = defaults.string(forKey: "coachVoiceID")
        edenEnabled = defaults.object(forKey: "edenEnabled") as? Bool ?? true
        // Once, when the on-iPhone voices first arrive: start on Heart. Choosing another voice afterwards sticks.
        if LocalVoice.isInstalled, !defaults.bool(forKey: "voice.localDefault.v1") {
            defaults.set(true, forKey: "voice.localDefault.v1")
            coachVoiceID = LocalVoice.heart.id
        }
    }

    /// Run after loading the existing store, before any new dose can be logged.
    /// the user's personal build sets `LifeDoseCalculator` in its Info.plist; the public build never does.
    static var personalBuild: Bool { (Bundle.main.object(forInfoDictionaryKey: "LifeDoseCalculator") as? String)?.uppercased() == "YES" }

    func migrateDoseCalculator(care: CareModel, personalBuild: Bool = SettingsModel.personalBuild) {
        if personalBuild { doseCalculator = true }
        guard !defaults.bool(forKey: "doseCalculator.migrated") else { return }
        doseCalculator = personalBuild || !care.vials.isEmpty || care.peptideDoses.contains { $0.drawML != nil }
        defaults.set(true, forKey: "doseCalculator.migrated")
    }

    private func save() {
        defaults.set(appearance.rawValue, forKey: "appearance")
        defaults.set(accent.rawValue, forKey: "accent")
        defaults.set(coachCheckIns, forKey: "coachCheckIns")
        defaults.set(careReminders, forKey: "careReminders")
        defaults.set(countdown, forKey: "countdown")
    }

    /// Light = white glass, Dark = black. System follows the phone.
    func look(system: ColorScheme) -> Look {
        let material: Material
        switch appearance {
        case .light: material = .glass
        case .dark: material = .black
        case .system: material = system == .light ? .glass : .black
        }
        return Look(material: material, accentKind: accent)
    }
    var preferredScheme: ColorScheme? {
        switch appearance {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}
