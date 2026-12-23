import AppIntents
import Foundation

// Buttons in widgets, the Live Activity and Control Center, and the same actions for Siri and Shortcuts.
// Every intent is a LiveActivityIntent, so the system runs perform() in the app's process (launching it in the
// background if needed): saves go through the app's normal write queue, with Undo, never through the extension.

nonisolated enum EdenQuickAction: String, Codable, Sendable {
    case usualMeal, supplements, logSet, extendRest, shortenRest, talk, weighIn, startWorkout, open
}

/// The app registers itself at launch; in the widget extension this stays nil and intents never run there.
@MainActor enum EdenActionHost {
    @MainActor protocol Performer: AnyObject {
        func perform(_ action: EdenQuickAction) async -> String
        func tickSupplement(_ id: String) async -> String
    }
    static weak var performer: Performer?

    static func tick(_ id: String) async -> String {
        guard let performer else { return "Open the app to finish setting up." }
        return await performer.tickSupplement(id)
    }

    static func run(_ action: EdenQuickAction) async -> String {
        guard let performer else { return "Open the app to finish setting up." }
        return await performer.perform(action)
    }
}

struct TickOneSupplementIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick a supplement"
    static let isDiscoverable = false
    @Parameter(title: "Supplement") var supplementID: String
    init() {}
    init(_ id: String) { supplementID = id }
    @MainActor func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.tick(supplementID)
        return .result()
    }
}

nonisolated struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start my next workout"
    static let description = IntentDescription("Opens the app and starts your next routine.")
    static let openAppWhenRun = true
    init() {}
    @MainActor func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.run(.startWorkout)
        return .result()
    }
}

nonisolated struct LogUsualMealIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log usual meal"
    static let description = IntentDescription("Logs the meal you usually have at this time of day. You can undo it in the app.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await EdenActionHost.run(.usualMeal)
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}

nonisolated struct TickSupplementsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick supplements"
    static let description = IntentDescription("Ticks the supplements due now. You can undo it in the app.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await EdenActionHost.run(.supplements)
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}

nonisolated struct LogSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log set"
    static let description = IntentDescription("Logs the current set with its planned weight and reps, and starts rest.")
    static let isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.run(.logSet)
        return .result()
    }
}

nonisolated struct ShortenRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Take 15 seconds off rest"
    static let isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.run(.shortenRest)
        return .result()
    }
}

nonisolated struct ExtendRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add 15 seconds of rest"
    static let isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.run(.extendRest)
        return .result()
    }
}

nonisolated struct TalkToEdenIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to Eden"
    static let description = IntentDescription("Opens a voice conversation with Eden.")
    static let openAppWhenRun = true
    init() {}
    @MainActor func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.run(.talk)
        return .result()
    }
}

nonisolated struct WeighInIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a weigh-in"
    static let openAppWhenRun = true
    init() {}
    @MainActor func perform() async throws -> some IntentResult {
        _ = await EdenActionHost.run(.weighIn)
        return .result()
    }
}
