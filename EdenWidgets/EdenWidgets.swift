import AppIntents
import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets (docs/design/widgets/widgets.html). They only read EdenSnapshot,
// which the app writes to the App Group whenever its data changes.

@main
struct EdenWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NowWidget()
        RecoveryWidget()
        TodayWidget()
        QuickLogWidget()
        DayWidget()
        LockWidgets()
        SupplementsWidget()
        RhythmWidget()
        MetricWidget()
        WeightWidget()
        DaybreakWidget()
        NextDoseWidget()
        StepsLockWidget()
        DoseLockWidget()
        WorkoutLiveActivity()
        TalkToEdenControl()
        TickSupplementsControl()
        LogUsualMealControl()
    }
}

// MARK: Timeline

struct EdenEntry: TimelineEntry {
    var date: Date
    var snapshot: EdenSnapshot?
    var relevance: TimelineEntryRelevance?
}

/// One entry for every moment the day changes (EdenMoments.changeTimes), each scored for Smart Stack rotation
/// by `topic`. The app also reloads timelines whenever its data changes.
struct EdenProvider: TimelineProvider {
    var topic: EdenMoment? = nil

    func placeholder(in context: Context) -> EdenEntry { EdenEntry(date: .now, snapshot: .placeholder) }
    func getSnapshot(in context: Context, completion: @escaping (EdenEntry) -> Void) {
        completion(EdenEntry(date: .now, snapshot: context.isPreview ? (EdenShared.read() ?? .placeholder) : EdenShared.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<EdenEntry>) -> Void) {
        completion(Self.timeline(topic: topic))
    }

    static func timeline(topic: EdenMoment?, now: Date = .now) -> Timeline<EdenEntry> {
        guard let snapshot = EdenShared.read() else {
            return Timeline(entries: [EdenEntry(date: now, snapshot: nil)], policy: .after(now.addingTimeInterval(30 * 60)))
        }
        // Re-check staleness at least every 30 minutes even when nothing else changes.
        var times = EdenMoments.changeTimes(snapshot, from: now)
        if let end = snapshot.daybreakAccessUntil, end > now, end < now.addingTimeInterval(6 * 3600) {
            times.append(end)
        }
        var t = now.addingTimeInterval(30 * 60)
        while t < now.addingTimeInterval(6 * 3600) { times.append(t); t.addTimeInterval(30 * 60) }
        let entries = Array(Set(times)).sorted().map { date in
            EdenEntry(date: date, snapshot: snapshot,
                      relevance: topic.map { TimelineEntryRelevance(score: EdenMoments.relevance(of: $0, in: snapshot, at: date), duration: 30 * 60) })
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3600)))
    }
}

// MARK: Now (one widget that changes itself through the day)

struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.now", provider: EdenProvider()) { entry in
            NowSized(entry: entry).edenBackground().widgetURL(EW.url(Self.path(entry)))
        }
        .configurationDisplayName("Now")
        .description("Changes through the day: Daybreak in the morning, your workout before you train, supplements when they're due, fuel in the afternoon, wind-down at night.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }

    static func path(_ entry: EdenEntry) -> String {
        guard let s = entry.snapshot else { return "today" }
        switch EdenMoments.moment(s, at: entry.date) {
        case .workout, .train: return "training"
        case .dose: return "peptides"
        case .supplements, .windDown: return "supplements"
        case .fuel: return "food"
        case .daybreak: return s.daybreakLocked(at: entry.date) ? "daybreak" : "today"
        }
    }
}

struct NowSized: View {
    var entry: EdenEntry
    @Environment(\.widgetFamily) private var family
    var body: some View { NowWidgetView(snapshot: entry.snapshot, at: entry.date, medium: family == .systemMedium) }
}

// MARK: Recovery (small)

struct RecoveryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.recovery", provider: EdenProvider(topic: .daybreak)) { entry in
            RecoverySizedView(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("today"))
        }
        .configurationDisplayName("Recovery")
        .description("WHOOP recovery, last night's sleep and HRV. Sleep from Apple Health when you don't use WHOOP.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: Today rings (small)

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.today", provider: EdenProvider(topic: .fuel)) { entry in
            TodayRingsView(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("food"))
        }
        .configurationDisplayName("Today")
        .description("Calories and protein, and what's left for today.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Quick log (medium)

struct QuickLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.quicklog", provider: EdenProvider()) { entry in
            QuickLogView(snapshot: entry.snapshot).edenBackground()
        }
        .configurationDisplayName("Quick log")
        .description("Log your usual meal, tick supplements, weigh in or talk to Eden.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: Day (large)

struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.day", provider: EdenProvider()) { entry in
            DayView(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("today"))
        }
        .configurationDisplayName("Day")
        .description("Eden's line for today, your macros and what's next.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: Lock Screen

struct LockWidgets: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.lock", provider: EdenProvider()) { entry in
            LockView(snapshot: entry.snapshot).containerBackground(.clear, for: .widget).widgetURL(EW.url("today"))
        }
        .configurationDisplayName("Eden")
        .description("Recovery, protein and what's next, on the Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: Controls (Control Center, Lock Screen, Action button)

struct TalkToEdenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "eden.control.talk") {
            ControlWidgetButton(action: TalkToEdenIntent()) { Label("Talk to Eden", systemImage: "waveform") }
        }
        .displayName("Talk to Eden")
        .description("Opens a voice conversation with Eden.")
    }
}

struct TickSupplementsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "eden.control.supplements") {
            ControlWidgetButton(action: TickSupplementsIntent()) { Label("Tick supplements", systemImage: "pills") }
        }
        .displayName("Tick supplements")
        .description("Ticks the supplements due now.")
    }
}

struct LogUsualMealControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "eden.control.usualmeal") {
            ControlWidgetButton(action: LogUsualMealIntent()) { Label("Log usual meal", systemImage: "fork.knife") }
        }
        .displayName("Log usual meal")
        .description("Logs the meal you usually have at this time of day.")
    }
}


struct RecoverySizedView: View {
    var snapshot: EdenSnapshot?
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemMedium { RecoveryMediumView(snapshot: snapshot) } else { RecoveryView(snapshot: snapshot) }
    }
}

struct SupplementsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.supplements", provider: EdenProvider(topic: .supplements)) { entry in
            SupplementsSized(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("supplements"))
        }
        .configurationDisplayName("Supplements")
        .description("Today's supplements. Tick each one right on the widget.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SupplementsSized: View {
    var snapshot: EdenSnapshot?
    @Environment(\.widgetFamily) private var family
    var body: some View { SupplementsWidgetView(snapshot: snapshot, medium: family == .systemMedium) }
}

struct RhythmWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.rhythm", provider: EdenProvider(topic: .train)) { entry in
            RhythmSized(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("training"))
        }
        .configurationDisplayName("Rhythm")
        .description("Sessions this week, your weekly streak and your next workout.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RhythmSized: View {
    var snapshot: EdenSnapshot?
    @Environment(\.widgetFamily) private var family
    var body: some View { RhythmWidgetView(snapshot: snapshot, medium: family == .systemMedium) }
}

enum MetricChoice: String, AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Number"
    static let caseDisplayRepresentations: [MetricChoice: DisplayRepresentation] = [
        .protein: "Protein", .calories: "Calories", .steps: "Steps", .sleep: "Sleep", .weight: "Weight", .recovery: "Recovery"]
    case protein, calories, steps, sleep, weight, recovery
    var metric: EdenMetric { EdenMetric(rawValue: rawValue) ?? .protein }
}

struct MetricConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a number"
    @Parameter(title: "Number", default: .protein) var choice: MetricChoice
    init() {}
}

struct MetricProvider: AppIntentTimelineProvider {
    struct Entry: TimelineEntry { var date: Date; var snapshot: EdenSnapshot?; var metric: EdenMetric }
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .placeholder, metric: .protein) }
    func snapshot(for configuration: MetricConfig, in context: Context) async -> Entry {
        Entry(date: .now, snapshot: EdenShared.read() ?? (context.isPreview ? .placeholder : nil), metric: configuration.choice.metric)
    }
    func timeline(for configuration: MetricConfig, in context: Context) async -> Timeline<Entry> {
        Timeline(entries: [Entry(date: .now, snapshot: EdenShared.read(), metric: configuration.choice.metric)],
                 policy: .after(.now.addingTimeInterval(30 * 60)))
    }
}

struct MetricWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "eden.metric", intent: MetricConfig.self, provider: MetricProvider()) { entry in
            MetricWidgetView(snapshot: entry.snapshot, metric: entry.metric).edenBackground().widgetURL(EW.url("today"))
        }
        .configurationDisplayName("One number")
        .description("Protein, calories, steps, sleep, weight or recovery. Touch and hold to choose.")
        .supportedFamilies([.systemSmall])
    }
}

struct WeightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.weight", provider: EdenProvider()) { entry in
            WeightWidgetView(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("body"))
        }
        .configurationDisplayName("Weight trend")
        .description("Your last 30 days of weigh-ins and the weekly trend.")
        .supportedFamilies([.systemMedium])
    }
}

struct DaybreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.daybreak", provider: EdenProvider(topic: .daybreak)) { entry in
            DaybreakWidgetView(snapshot: entry.snapshot, at: entry.date).edenBackground().widgetURL(EW.url("daybreak"))
        }
        .configurationDisplayName("Daybreak")
        .description("Today's call from your recovery and sleep, and what matters today.")
        .supportedFamilies([.systemMedium])
    }
}

struct NextDoseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.dose", provider: EdenProvider(topic: .dose)) { entry in
            NextDoseWidgetView(snapshot: entry.snapshot).edenBackground().widgetURL(EW.url("peptides"))
        }
        .configurationDisplayName("Next dose")
        .description("When your next medication or peptide dose is due, and where the last one went.")
        .supportedFamilies([.systemSmall])
    }
}

struct StepsLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.lock.steps", provider: EdenProvider()) { entry in
            Group {
                if let s = entry.snapshot, s.signedIn {
                    Gauge(value: min(s.steps ?? 0, s.stepsTarget ?? 8000), in: 0...max(1, s.stepsTarget ?? 8000)) {
                        Image(systemName: "figure.walk")
                    } currentValueLabel: { Text(((s.steps ?? 0) / 1000).formatted(.number.precision(.fractionLength(1))) + "k") }
                    .gaugeStyle(.accessoryCircular)
                } else { Image(systemName: "figure.walk") }
            }
            .containerBackground(.clear, for: .widget).widgetURL(EW.url("today"))
        }
        .configurationDisplayName("Steps")
        .description("Steps today against your target.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct DoseLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "eden.lock.dose", provider: EdenProvider(topic: .dose)) { entry in
            Group {
                if let s = entry.snapshot, s.signedIn, let name = s.nextDoseName {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Next · \(name)").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(s.nextDoseWhen ?? "").font(.system(size: 13)).lineLimit(1)
                        if let site = s.lastSite { Text("Last: \(site)").font(.system(size: 12)).opacity(0.75).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else { Text("No dose plan").font(.system(size: 13)) }
            }
            .containerBackground(.clear, for: .widget).widgetURL(EW.url("peptides"))
        }
        .configurationDisplayName("Next dose")
        .description("Your next medication or peptide dose.")
        .supportedFamilies([.accessoryRectangular])
    }
}
