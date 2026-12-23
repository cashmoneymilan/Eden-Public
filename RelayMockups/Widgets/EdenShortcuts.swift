import AppIntents

/// Siri and Shortcuts phrases for the widget actions ("Hey Siri, log my usual meal in Eden").
struct EdenShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkToEdenIntent(), phrases: ["Talk to \(.applicationName)", "Start a conversation in \(.applicationName)"],
                    shortTitle: "Talk to Eden", systemImageName: "waveform")
        AppShortcut(intent: LogUsualMealIntent(), phrases: ["Log my usual meal in \(.applicationName)", "Log my usual breakfast in \(.applicationName)"],
                    shortTitle: "Log usual meal", systemImageName: "fork.knife")
        AppShortcut(intent: TickSupplementsIntent(), phrases: ["Tick my supplements in \(.applicationName)", "I took my supplements in \(.applicationName)"],
                    shortTitle: "Tick supplements", systemImageName: "pills")
        AppShortcut(intent: WeighInIntent(), phrases: ["Log a weigh-in in \(.applicationName)"],
                    shortTitle: "Weigh in", systemImageName: "scalemass")
    }
}
