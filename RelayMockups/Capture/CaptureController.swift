import SwiftUI
import Observation

/// Where a capture started. Only changes the prompt and defaults.
enum CaptureSource: Equatable {
    case orb, sheet, food(Meal?), workout, checkIn
    var prompt: String {
        switch self {
        case .orb, .sheet: return "Listening"
        case .food(let m): return m.map { "Listening · \($0.title)" } ?? "Listening · Food"
        case .workout: return "Listening · Workout"
        case .checkIn: return "Listening · Check-in"
        }
    }
}

/// What the result card will save. Built by the matcher, or directly by Photo / Scan / Search (`capture.present(_:)`).
struct CaptureDraft {
    var heard: String
    var meal: Meal
    var mealTime: Date
    var foods: [FoodItem] = []
    /// "The usual eggs and toast" when a saved meal was used.
    var usualName: String?
    var sets: [ParseResult.SetMatch] = []
    var supplements: [ParseResult.SupplementMatch] = []
    var feelings: [CheckScore] = []
    var weight: Double?
    /// Photo estimates never auto-save.
    var allowsAutoSave = true
    /// Extra line under the title, e.g. "Prototype: sample estimate, not read from your photo".
    var note: String?
    var leftovers: [String] = []

    var key: String { foods.trustKey }
    var isEmpty: Bool { foods.isEmpty && sets.isEmpty && supplements.isEmpty && feelings.isEmpty && weight == nil }
    var onlyFood: Bool { !foods.isEmpty && sets.isEmpty && supplements.isEmpty && feelings.isEmpty && weight == nil }
}

/// A short confirmation at the bottom of the screen, with Undo.
struct Toast: Identifiable {
    let id = UUID()
    var title: String
    var detail: String?
    var undo: (() -> Void)?
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
}

/// The capture pipeline used everywhere: hold the orb (or Speak / Type in the capture sheet) → words → matcher →
/// result card → approve / edit / discard, or the trusted countdown → save → toast with Undo.
///
///     store.capture.holdBegan(source:)      orb pressed and held
///     store.capture.holdEnded(cancelled:)   finger lifted (or dragged away)
///     store.capture.beginListening(source:) tap-to-talk (Speak tile); Done ends it
///     store.capture.beginTyping(prefill:)   the "Type instead" panel
///     store.capture.submit(_ text:)         run text through the matcher and show the card
///     store.capture.present(_ draft:)       show a card built elsewhere (photo, scan, search)
@Observable
final class CaptureController {
    enum Phase: Equatable { case idle, listening, typing, result }

    private(set) var phase: Phase = .idle
    private(set) var source: CaptureSource = .orb
    /// True while a finger holds the orb (release sends). False for tap-to-talk.
    private(set) var holdMode = true
    private(set) var listeningStarted = Date()
    /// The holding finger has slid far enough away that releasing cancels.
    var cancelArmed = false
    @ObservationIgnored private var releasedEarly = false
    /// Set by a hold that hands its words on (Life Next's orb sends them to the conversation) instead of matching
    /// them here. Cleared once delivered, cancelled or replaced.
    @ObservationIgnored private var handoff: ((String) -> Void)? { didSet { toConversation = handoff != nil } }
    /// This listen goes to the conversation (the overlay asks for anything, not a log).
    private(set) var toConversation = false
    var typed = ""
    /// Shown above the type field when speech can't be used, or nothing was heard.
    private(set) var notice: String?
    var draft: CaptureDraft?
    var editing = false
    /// Seconds left on the auto-save countdown, nil when not counting.
    private(set) var countdownLeft: Double?
    private(set) var countdownTotal: Double = 5
    /// A set was said with no workout running: the card offers to start one or log it on its own.
    var needsWorkoutChoice: Bool { draft.map { !$0.sets.isEmpty } == true && store.training.active == nil }

    private(set) var toast: Toast?
    let speech = SpeechService()

    @ObservationIgnored private unowned let store: AppStore
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    /// Views that can show the overlay (root, workout cover). Only the newest one draws it.
    private(set) var hosts: [UUID] = []

    init(store: AppStore) { self.store = store }

    static let examples = ["2 eggs and toast", "The usual eggs and toast", "185 for 8", "Creatine 5 grams", "Slept badly, legs sore"]

    var isActive: Bool { phase != .idle }

    // MARK: Hosts

    func register(_ id: UUID) { hosts.removeAll { $0 == id }; hosts.append(id) }
    func unregister(_ id: UUID) { hosts.removeAll { $0 == id } }
    func isTopHost(_ id: UUID) -> Bool { hosts.last == id }

    // MARK: Listening

    /// `handoff`: give the transcript to it instead of the matcher (no result card; nothing is logged here).
    func holdBegan(source: CaptureSource = .orb, handoff: ((String) -> Void)? = nil) {
        guard phase == .idle || phase == .result else { return }
        reset()
        self.handoff = handoff
        self.source = source
        holdMode = true
        startListening()
    }

    /// Finger lifted. `cancelled` when it was dragged away.
    func holdEnded(cancelled: Bool) {
        guard phase == .listening else { return }
        cancelArmed = false
        if cancelled { handoff = nil; speech.cancel(); withAnimation(.easeOut(duration: 0.2)) { phase = .idle }; return }
        // Released while the permission prompt was up, or before the mic started: finish once it has.
        guard speech.isListening else { releasedEarly = true; return }
        Task { await finishListening() }
    }

    /// Tap-to-talk (Speak tile, Coach mic). Ends with `holdEnded(cancelled: false)` from the Done button.
    func beginListening(source: CaptureSource = .sheet, handoff: ((String) -> Void)? = nil) {
        reset()
        self.handoff = handoff
        self.source = source
        holdMode = false
        startListening()
    }

    func beginTyping(prefill: String = "", notice: String? = nil, source: CaptureSource? = nil) {
        if let source { self.source = source }
        speech.cancel()
        stopCountdown()
        typed = prefill
        self.notice = notice
        draft = nil
        editing = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { phase = .typing }
    }

    /// Switches from listening to typing without losing what was heard.
    func typeInstead() {
        let heard = speech.transcript
        beginTyping(prefill: heard)
    }

    private func startListening() {
        listeningStarted = Date()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { phase = .listening }
        releasedEarly = false
        Task {
            let ok = await speech.start()
            guard phase == .listening else { speech.cancel(); return }
            if !ok {
                if handoff != nil {
                    handoff = nil
                    withAnimation(.easeOut(duration: 0.2)) { phase = .idle }
                    showToast(Toast(title: "Voice isn't available", detail: speech.problem?.message ?? "Type it instead."))
                    return
                }
                beginTyping(notice: speech.problem?.message); return
            }
            if releasedEarly {
                releasedEarly = false
                await finishListening()
            }
        }
    }

    private func finishListening() async {
        let text = await speech.finish()
        guard phase == .listening else { return }
        if handoff != nil { deliverHandoff(text); return }
        if text.isEmpty {
            beginTyping(notice: "I didn't hear anything. Type it instead, or hold the orb and try again.")
        } else {
            submit(text)
        }
    }

    // MARK: Matching

    func submit(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let parse = Matcher.parse(text, supplements: store.care.supplements, weightUnit: store.weightUnit)
        let now = store.clock.now
        var d = CaptureDraft(heard: text, meal: parse.meal ?? Meal.at(now), mealTime: now)
        if case .food(let m?) = source, parse.meal == nil { d.meal = m }
        d.foods = parse.foods.map { FoodItem($0.food, qty: $0.qty) }
        if parse.mentionsUsual, let usual = store.food.usual(covering: Set(parse.foods.map(\.food.id))) {
            d.foods = usual.items.map { var i = $0; i.id = UUID(); return i }
            d.usualName = usual.name
        }
        d.sets = parse.sets
        d.supplements = parse.supplements
        d.feelings = parse.feelings.map(\.score)
        d.weight = parse.weight
        d.leftovers = parse.leftovers
        present(d)
    }

    /// Shows the result card for a draft. Trusted food-only drafts start the countdown.
    func present(_ d: CaptureDraft) {
        speech.cancel()
        stopCountdown()
        draft = d
        editing = false
        notice = nil
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { phase = .result }
        if store.settings.autoSave, d.onlyFood, d.allowsAutoSave, store.food.isTrusted(d.key) {
            startCountdown()
        }
    }

    var isTrusted: Bool { draft.map { store.settings.autoSave && $0.onlyFood && $0.allowsAutoSave && store.food.isTrusted($0.key) } ?? false }

    // MARK: Countdown

    private func startCountdown() {
        let total = Double(store.settings.countdown)
        countdownTotal = max(total, 0.001)
        if total <= 0 { approve(); return }
        countdownLeft = total
        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                guard self.store.settings.autoSave else { self.stopCountdown(); return }
                let left = total - Date().timeIntervalSince(start)
                if left <= 0 { self.countdownLeft = 0; self.approve(); return }
                self.countdownLeft = left
            }
        }
    }

    /// "Stop": keep the card, switch to Approve / Edit / Discard.
    func stopCountdown() {
        countdownTask?.cancel(); countdownTask = nil
        countdownLeft = nil
    }

    // MARK: Card actions

    func edit() { stopCountdown(); editing = true }
    func doneEditing() { editing = false }

    func discard() {
        stopCountdown()
        withAnimation(.easeOut(duration: 0.2)) { phase = .idle }
        draft = nil
        editing = false
    }

    func cancel() {
        speech.cancel()
        discard()
    }

    /// Saves everything in the draft, then shows a toast with Undo.
    func approve() {
        stopCountdown()
        guard let d = draft else { return }
        if !d.sets.isEmpty, store.training.active == nil {
            // No workout: "Log it" here means on its own.
            logLooseSets()
            return
        }
        commit(d)
    }

    /// Starts the next routine, then logs the said sets into it.
    func startWorkoutAndLog() {
        guard let r = store.training.nextRoutine, let d = draft else { return }
        guard store.chat.perform(.workout(.init(action: .start, routine: r.name, percent: 0))) != nil else { return }
        commit(d)
    }

    func logLooseSets() {
        guard let d = draft else { return }
        commit(d)
    }

    private func commit(_ d: CaptureDraft) {
        let loose = !d.sets.isEmpty && store.training.active == nil
        let applied: ActionRegistry.Applied
        do { applied = try store.chat.registry.perform(.log(d.logPayload)) }
        catch { showToast(Toast(title: error.localizedDescription)); return }
        var titles: [String] = []
        var details: [String] = []
        if loose { titles.append(d.sets.count == 1 ? "Set logged on its own" : "\(d.sets.count) sets logged on their own") }
        if !d.foods.isEmpty {
            titles.append("Saved to \(d.meal.title)")
            let m = d.foods.macros
            details.append("\(Int(m.kcal.rounded())) kcal · \(Int(m.protein.rounded())) g P")
        }
        if !loose, let last = applied.loggedSets.last {
            titles.append(applied.loggedSets.count == 1 ? "\(last.exercise) · set \(last.setNumber)" : "\(applied.loggedSets.count) sets logged")
            details.append(d.sets.map { ($0.weight.map { store.weightUnit.show($0) } ?? "BW") + " × \($0.reps)" }.joined(separator: ", "))
        }
        if !d.supplements.isEmpty {
            titles.append(d.supplements.count == 1 ? "\(d.supplements[0].supplement.name) taken" : "\(d.supplements.count) supplements taken")
        }
        if !d.feelings.isEmpty { titles.append("Added to tonight's check-in") }
        if let w = d.weight { titles.append("Weighed \(store.weightUnit.show(w))") }
        withAnimation(.easeOut(duration: 0.22)) { phase = .idle }
        draft = nil
        editing = false
        showToast(Toast(title: titles.first ?? "Saved", detail: details.first, undo: applied.undo))
    }

    // MARK: Toast

    func showToast(_ t: Toast) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { toast = t }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
        }
    }

    func undoToast() {
        toast?.undo?()
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { toast = Toast(title: "Undone", detail: nil, undo: nil) }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
        }
    }

    func dismissToast() { withAnimation { toast = nil } }

    /// Hands the words on and closes the listening overlay; nothing heard says so in a toast.
    private func deliverHandoff(_ text: String) {
        let h = handoff
        handoff = nil
        withAnimation(.easeOut(duration: 0.2)) { phase = .idle }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty {
            showToast(Toast(title: "I didn't hear anything", detail: "Hold the orb and try again, or type it."))
        } else {
            h?(t)
        }
    }

    #if DEBUG
    /// Screenshots: a hold that "heard" `text`, delivered through the same handoff path as a real one.
    func debugHear(_ text: String, handoff: @escaping (String) -> Void) {
        reset()
        self.handoff = handoff
        source = .orb
        holdMode = true
        listeningStarted = Date()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { phase = .listening }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard phase == .listening else { return }
            deliverHandoff(text)
        }
    }
    #endif

    private func reset() {
        handoff = nil
        stopCountdown()
        draft = nil
        editing = false
        notice = nil
        typed = ""
    }
}

extension CaptureDraft {
    var logPayload: LogPayload {
        LogPayload(heard: heard, meal: meal, foods: foods, usualName: usualName,
                   sets: sets.map { .init(exercise: $0.exercise, weight: $0.weight, reps: $0.reps) },
                   supplements: supplements.map { .init(supplementID: $0.supplement.id, dose: $0.dose) },
                   weight: weight, feelings: feelings, leftovers: leftovers)
    }
}
