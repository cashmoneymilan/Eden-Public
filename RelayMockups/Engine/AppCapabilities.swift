import Foundation

/// The same catalog supplies Coach's enum and instructions. Navigation never creates a proposal.
enum AppCapabilities {
    enum Screen: String, CaseIterable {
        case scan_barcode, photo_label, photo_plate, search_food, start_workout, weigh_in, today, food_day
        case exercise_library, training_history, sleep_recovery, body, supplements, peptides, plan, check_in, settings, history, groceries, goals

        var purpose: String {
            switch self {
            case .scan_barcode: "Open the barcode scanner (also for requests to scan a food QR code)"
            case .photo_label: "Open Photo to capture a nutrition label"
            case .photo_plate: "Open Photo to capture a meal or plate"
            case .search_food: "Open food search"
            case .start_workout: "Start the named routine locally, or the next routine if omitted"
            case .weigh_in: "Open typed capture to enter a weigh-in"
            case .today: "Open Today"
            case .food_day: "Open the food diary for day (defaults to today)"
            case .exercise_library: "Open the exercise library with muscle and equipment filters"
            case .training_history: "Open training history"
            case .sleep_recovery: "Open sleep and recovery"
            case .body: "Open Body"
            case .peptides: "Open Care at peptides"
            case .supplements: "Open supplements"
            case .groceries: "Open groceries: shopping list, pantry and orders"
            case .goals: "Open Goals: daily targets, habits, number goals and long-term progress"
            case .plan: "Open the plan checklist"
            case .check_in: "Open today's evening check-in"
            case .settings: "Open Settings"
            case .history: "Open conversation history"
            }
        }
    }
    static var all: [Screen] { Screen.allCases }
    static var prompt: String {
        "Use open_screen immediately whenever the person asks to do something with an app screen or button (scan, take a photo of the label, open my plan, start upper b). No approval is needed for navigation or an explicitly requested workout start.\n"
        + all.map { "- \($0.rawValue): \($0.purpose)" }.joined(separator: "\n")
    }
}

struct AppScreenRequest {
    let screen: AppCapabilities.Screen
    var routine: String? = nil
    var day: DayKey? = nil
}

typealias AppUIRouter = @MainActor (AppScreenRequest) throws -> String
