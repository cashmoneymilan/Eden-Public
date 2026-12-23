import Foundation
import UserNotifications
import BackgroundTasks
import Observation

@MainActor @Observable
final class NDScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NDScheduler()
    static let refreshID = "com.milan.life.nudges.refresh"
    private let learningKey = "nd.notifyLearning.v1"
    private(set) var learning: NotifyLearning

    private weak var store: AppStore?
    private var dumped = false
    private var observing = false
    private var scheduling: Task<Void, Never>?
    private var needsReschedule = false

    override init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: learningKey),
           let saved = try? JSONDecoder.proto.decode(NotifyLearning.self, from: data) {
            learning = saved
        } else {
            var migrated = NotifyLearning()
            if let data = defaults.data(forKey: "nd.delivered"),
               let days = try? JSONDecoder.proto.decode([DayKey: [String: Date]].self, from: data) {
                for day in days.values {
                    for (id, date) in day { migrated.delivered(id, at: date) }
                }
            }
            learning = migrated
        }
        super.init()
    }

    private func saveLearning() {
        if let data = try? JSONEncoder.proto.encode(learning) {
            UserDefaults.standard.set(data, forKey: learningKey)
        }
    }

    func openedApp(_ store: AppStore) {
        guard Self.enabled else { return }
        learning.openedApp(at: store.now, calendar: store.clock.calendar)
        saveLearning()
    }

    func answeredCheckIn(_ slot: CheckInSlot, store: AppStore) {
        guard Self.enabled else { return }
        recordAnswer(slot, at: store.now, store: store)
        saveLearning()
        Task { await reschedule(store) }
    }

    private func recordAnswer(_ slot: CheckInSlot, at date: Date, store: AppStore) {
        let calendar = store.clock.calendar
        let delivered = learning.sent.filter {
            $0.value.kind == .checkIn(slot) && $0.value.date <= date && calendar.isDate($0.value.date, inSameDayAs: date)
        }.max { $0.value.date < $1.value.date }
        if let delivered {
            learning.acted(on: delivered.key, at: date, answer: true, calendar: calendar)
        } else if store.settings.coachCheckIns, store.settings.checkInTiming.enabled(slot) {
            let expected = store.settings.checkInTiming.time(slot, on: date, calendar: calendar, delay: learning.delay(for: slot))
            learning.answered(slot, at: date, expected: expected, calendar: calendar)
        }
    }

    func decide(_ kind: NotificationKind, resume: Bool, store: AppStore) {
        learning.pauses.decide(kind, resume: resume, now: store.now)
        saveLearning()
        Task { await reschedule(store) }
    }

    static var enabled: Bool {
        #if DEBUG
        return Variant.current.usesLiveData || LaunchArgs.has("--nd-sample")
        #else
        return Variant.current.usesLiveData
        #endif
    }

    static func registerBackgroundTask() {
        guard Variant.current.usesLiveData else { return }
        // `.main`: this closure is main-actor code; on a background queue the isolation check aborts the app.
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshID, using: .main) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in
                let scheduler = NDScheduler.shared
                scheduler.scheduleBackgroundRefresh()
                guard let store = scheduler.store else { refresh.setTaskCompleted(success: false); return }
                await store.refreshLive()
                await scheduler.reschedule(store)
                refresh.setTaskCompleted(success: true)
            }
        }
    }

    func bootstrap(_ store: AppStore) {
        guard Self.enabled else { return }
        self.store = store
        if !observing { observing = true; observeChanges(store) }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "nd.recovery", actions: [
                UNNotificationAction(identifier: "nd.lighter", title: "Make it lighter"),
                UNNotificationAction(identifier: "nd.keep", title: "Keep it")], intentIdentifiers: []),
            UNNotificationCategory(identifier: "nd.missed", actions: [
                UNNotificationAction(identifier: "nd.yesterday", title: "Same as yesterday"),
                UNNotificationAction(identifier: "nd.skipped", title: "Skipped")], intentIdentifiers: []),
            UNNotificationCategory(identifier: "nd.missed.skipOnly", actions: [
                UNNotificationAction(identifier: "nd.skipped", title: "Skipped")], intentIdentifiers: [])
        ])
    }

    func start(_ store: AppStore) async {
        guard Self.enabled else { return }
        bootstrap(store)
        let center = UNUserNotificationCenter.current()
        let asked = "nd.permissionAsked"
        if !UserDefaults.standard.bool(forKey: asked), !LaunchArgs.has("--no-permission-prompts"),
           store.live == nil || ConsentCenter.allows(store) {
            UserDefaults.standard.set(true, forKey: asked)
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        scheduleBackgroundRefresh()
        await reschedule(store)
    }

    private func observeChanges(_ store: AppStore) {
        withObservationTracking {
            _ = store.care.doses
            _ = store.care.supplements
            _ = store.care.peptideDoses
            _ = store.care.peptides
            _ = store.care.vials
            _ = store.settings.careReminders
            _ = store.settings.edenEnabled
            _ = store.settings.nudges
            _ = store.food.savedMeals
            _ = store.body.plan
            _ = store.settings.coachCheckIns
            _ = store.settings.checkInTiming
            _ = store.openItemPrefs.left
            _ = store.activity.entries
            _ = store.groceries.pantry
            _ = store.care.checkIns
            _ = store.body.weighIns
            _ = store.body.importedWeights
            _ = store.live?.cache.workspace
            _ = store.live?.receipts
            _ = store.training.active
            _ = store.training.history
            _ = store.food.entries
            _ = store.body.days
            _ = store.live?.queueItems
        } onChange: { [weak self, weak store] in
            Task { @MainActor in
                guard let self, let store else { return }
                self.observeChanges(store)
                await self.reschedule(store)
            }
        }
    }

    func reschedule(_ store: AppStore) async {
        guard Self.enabled else { return }
        self.store = store
        if let scheduling {
            needsReschedule = true
            await scheduling.value
            return
        }
        let task = Task {
            repeat {
                needsReschedule = false
                await schedule(store, center: .current())
            } while needsReschedule
            scheduling = nil
        }
        scheduling = task
        await task.value
    }

    private func schedule(_ store: AppStore, center: UNUserNotificationCenter) async {
        let authorization = await center.notificationSettings().authorizationStatus
        let requests = await center.pendingNotificationRequests()
        let pending = requests.filter { NotificationKind(id: $0.identifier) != nil }
        guard [.authorized, .provisional, .ephemeral].contains(authorization) else {
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier))
            learning.scheduled.removeAll()
            saveLearning()
            return
        }
        let visible = await center.deliveredNotifications()
        let now = store.now, calendar = store.clock.calendar
        for notification in visible {
            learning.delivered(notification.request.identifier, at: notification.date)
        }
        // Adopt pending requests from the previous scheduler, then account for fired, cleared banners.
        for request in pending {
            if let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() {
                learning.scheduled[request.identifier] = date
            }
        }
        learning.reconcile(pending: Set(pending.map(\.identifier)), now: now)
        recordCareActions(store)
        learning.finishWindows(now: now, calendar: calendar)

        let snapshot = NDSnapshot(store: store)
        let eligible = NDPlanner.plan(snapshot, now: now)
        var validKinds = Set(NDPlanner.candidates(snapshot, now: now).map(\.kind))
        if snapshot.enabled, snapshot.nudges.contains(.bedtime), snapshot.bedtimePattern != nil { validKinds.insert(.bedtime) }
        center.removeDeliveredNotifications(withIdentifiers: visible.compactMap { notification in
            let id = notification.request.identifier
            guard id.hasPrefix("nd.\(store.todayKey).") else { return nil }
            guard case .nudge(let kind) = NotificationKind(id: id), validKinds.contains(kind),
                  !snapshot.workoutActive, !learning.pauses.paused.contains(.nudge(kind)) else { return id }
            return nil
        })
        var candidates = eligible.map(\.reminder)
        #if DEBUG
        let preview = LaunchArgs.value("--nd-now").flatMap(NDKind.init(rawValue:))
        if let preview, let index = eligible.firstIndex(where: { $0.kind == preview }) {
            candidates[index].fireDate = now.addingTimeInterval(5)
        }
        #endif
        candidates += CareReminders.plan(CareReminderSnapshot(store: store), now: now)
        var checkIns = CheckInReminderSnapshot(store: store)
        for slot in CheckInSlot.allCases { checkIns.delay[slot] = learning.delay(for: slot) }
        candidates += CheckInReminders.plan(checkIns, now: now)
        let planned = NotificationBudget.select(candidates, learning: learning, calendar: calendar)
        let unchanged = Set(planned.compactMap { reminder -> String? in
            guard let old = pending.first(where: { $0.identifier == reminder.id }),
                  old.content.title == reminder.title, old.content.body == reminder.body,
                  old.content.categoryIdentifier == reminder.category,
                  let date = learning.scheduled[reminder.id],
                  abs(date.timeIntervalSince(reminder.fireDate)) < 1 else { return nil }
            return reminder.id
        })
        let replacing = pending.map(\.identifier).filter { !unchanged.contains($0) }
        if !replacing.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: replacing)
            // A request may have fired between reading the queue and cancelling it. Account for that
            // reservation before spending its slot on a replacement, even if the banner was cleared.
            let before = learning.sent.count
            let remaining = await center.pendingNotificationRequests()
            learning.reconcile(pending: Set(remaining.map(\.identifier)), now: store.now)
            if learning.sent.count != before {
                saveLearning()
                needsReschedule = true
                return
            }
        }
        saveLearning()
        for reminder in planned where !unchanged.contains(reminder.id) {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.categoryIdentifier = reminder.category
            content.sound = .default
            #if DEBUG
            if let preview, NotificationKind(id: reminder.id) == .nudge(preview) { content.userInfo["nd.preview"] = true }
            #endif
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
            parts.timeZone = calendar.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
                if learning.sent[reminder.id] == nil { learning.scheduled[reminder.id] = reminder.fireDate }
                saveLearning()
            } catch { continue } // A failed add doesn't consume a slot.
        }
        #if DEBUG
        if LaunchArgs.has("--nd-dump"), !dumped {
            dumped = true
            for n in planned { print("ND \(Clock.time(n.fireDate)) \(n.id) \(n.title)") }
        }
        #endif
    }

    private func recordCareActions(_ store: AppStore) {
        for (id, record) in learning.sent {
            let time: Date?
            switch record.kind {
            case .supplements:
                time = store.care.doses.lazy.map(\.time).filter { $0 >= record.date }.min()
            case .peptide:
                time = store.care.peptideDoses.lazy.filter {
                    id == "care.peptide.\($0.day).\($0.product)" && $0.time >= record.date
                }.map(\.time).min()
            default: continue
            }
            if let time, time <= store.now {
                learning.acted(on: id, at: time, calendar: store.clock.calendar)
            }
        }
        if let checkIn = store.care.checkIn(on: store.todayKey), checkIn.time <= store.now {
            recordAnswer(.evening, at: checkIn.time, store: store)
        }
    }

    private func scheduleBackgroundRefresh() {
        guard Variant.current.usesLiveData, let store else { return }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = store.clock.now.addingTimeInterval(2 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    // Completion-handler forms, not `async`: the async ones finish on a background thread, and UIKit aborts the app
    // when a notification tap completes off the main thread (crash reports 2026-10-17/18). iOS calls these on main.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let id = notification.request.identifier
        var options: UNNotificationPresentationOptions = []
        #if DEBUG
        if notification.request.content.userInfo["nd.preview"] as? Bool == true { options = [.banner, .list, .sound] }
        #endif
        if id.hasPrefix("care.") { options = [.banner, .list, .sound] }
        let date = notification.date, presented = !options.isEmpty
        Task { @MainActor in
            self.learning.foregroundDelivery(id, at: date, presented: presented)
            self.saveLearning()
        }
        completionHandler(options)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier, action = response.actionIdentifier
        let date = response.notification.date
        nonisolated(unsafe) let done = completionHandler
        MainActor.assumeIsolated {
            Task { @MainActor in
                await self.handle(id: id, action: action, date: date)
                done()
            }
        }
    }

    private func handle(id: String, action: String, date: Date) async {
        guard let store = self.store else { return }
        learning.delivered(id, at: date)
        guard action != UNNotificationDismissActionIdentifier else { saveLearning(); return }
        learning.acted(on: id, at: store.now, calendar: store.clock.calendar)
        saveLearning()
        defer { Task { await reschedule(store) } }
        if id.hasPrefix("ci.") {
            guard store.clock.calendar.isDate(date, inSameDayAs: store.now), let slot = CheckInSlot(rawValue: String(id.split(separator: ".").last ?? "")) else { return }
            store.openItemPrefs.markShown(slot, day: store.todayKey)
            store.ui.pendingJump = "ci-" + slot.rawValue
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
            return
        }
        guard id.hasPrefix("nd.") else { return }
        guard id.hasPrefix("nd.\(store.todayKey).") || id.hasPrefix("nd.debug.") else {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id]); return
        }
        let meal = NDKind(rawValue: id.split(separator: ".").last.map(String.init) ?? "")?.meal
        switch action {
        case "nd.yesterday":
            guard let meal, store.food.entries(on: store.todayKey, meal: meal).isEmpty else { break }
            let yesterday = store.food.entries(on: store.clock.key(-1), meal: meal)
            guard !yesterday.isEmpty else { break }
            store.chat.perform(.log(LogPayload(heard: "Same as yesterday", meal: meal,
                                              foods: yesterday.flatMap(\.items), recordApproval: false)), source: .coach)
        case "nd.skipped":
            if let meal { store.chat.perform(.skipMeal(meal, store.todayKey), source: .coach) }
        case "nd.lighter":
            if store.trainingDue, let routine = store.training.nextRoutine?.name {
                store.chat.perform(.workout(.init(action: .lighter, routine: routine, percent: 15, deferStart: true)), source: .coach)
            }
        default: break // Keep it and the notification body open the app without changing the store.
        }
        store.save() // A background action may finish before the debounced observation save runs.
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }
}
