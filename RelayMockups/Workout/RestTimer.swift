import SwiftUI
import UserNotifications

/// Local notification fallback for when the rest bell cannot play.
enum RestNotifier {
    static let id = "life-proto-rest"

    /// Asks once, on the first workout start.
    static func requestPermission() {
        let key = "restNotificationAsked"
        // `--no-permission-prompts` keeps screenshot runs free of the system alert.
        guard !UserDefaults.standard.bool(forKey: key), !LaunchArgs.has("--no-permission-prompts") else { return }
        UserDefaults.standard.set(true, forKey: key)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func schedule(after seconds: TimeInterval, exercise: String?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard seconds >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest done"
        content.body = exercise.map { "Next set of \($0) when you're ready." } ?? "Next set when you're ready."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }
}

/// In-workout rest capsule: ring and time left, −15 / +15 s and Skip. Hidden when not resting.
struct LiveRestCapsule: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if let end = store.training.restEndsAt {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let now = ctx.date
                let left = max(0, end.timeIntervalSince(now))
                HStack(spacing: 14) {
                    HStack(spacing: 10) {
                        CountdownRing(remaining: left / max(1, store.training.restDuration), label: "", size: 24)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(left > 0 ? "Rest" : "Rest done").font(typeScale.caption).foregroundStyle(left > 0 ? look.mute : look.accentInk)
                            Text(LiveWorkoutCapsule.clock(Int(left.rounded(.up))))
                                .font(.system(size: 20 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                        }
                    }
                    Spacer(minLength: 4)
                    adjustmentButton(.shorten, remaining: left)
                        .accessibilityLabel("\(WorkoutRestAdjustment.step) seconds less rest")
                    adjustmentButton(.extend, remaining: left)
                        .accessibilityLabel("\(WorkoutRestAdjustment.step) seconds more rest")
                    Rectangle().fill(look.rule).frame(width: 1, height: 26)
                    Button(left > 0 ? "Skip" : "Done") { withAnimation(reduceMotion ? nil : .default) { store.training.skipRest() } }
                        .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                        .frame(height: 44).padding(.horizontal, 6)
                }
                .buttonStyle(.plain)
                .padding(.leading, 18).padding(.trailing, 14).frame(height: 60)
                .glassEffect(.regular, in: .capsule)
                .sensoryFeedback(.success, trigger: left <= 0)
                .onChange(of: left <= 0) { _, ended in
                    // Clear the finished rest a few seconds after it ends.
                    guard ended else { return }
                    Task {
                        try? await Task.sleep(for: .seconds(4))
                        if store.training.restEndsAt == end, end <= Date() {
                            withAnimation(reduceMotion ? nil : .default) { store.training.skipRest() }
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Rest timer")
        }
    }

    private func adjustmentButton(_ adjustment: WorkoutRestAdjustment, remaining: TimeInterval) -> some View {
        Button {
            store.training.adjustRest(adjustment)
        } label: {
            Text(adjustment.label)
                .font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit())
                .foregroundStyle(look.ink)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(look.ink.opacity(0.06), in: .capsule)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(remaining <= 0)
    }
}
