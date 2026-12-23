import SwiftUI
import UIKit

/// The full-screen workout (same in A and B). Opened with `store.ui.showWorkout = true` once `store.training.active` is set.
///
/// R1: a Strong-style grid per exercise (set, previous, lb, reps, check), the current set framed, editable load and
/// reps on the number pad, add set, add exercise. R2: hold the orb and say "185 for 8": the current row fills and
/// completes, and a big serif "185 × 8" shows what was heard, with Undo. Completing a set starts the rest timer.
struct WorkoutScreen: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscard = false
    @State private var showAddExercise = false
    @State private var voice: VoiceLog?
    @State private var summary: WorkoutSummary?
    @State private var didRunDemo = false
    @FocusState private var setFocus: WorkoutSetField?

    struct VoiceLog: Equatable {
        let id = UUID()
        var text: String
        var heard: String
        var exercise: String
        var setNumber: Int
        var applied: ActionRegistry.Applied
        static func == (a: VoiceLog, b: VoiceLog) -> Bool { a.id == b.id }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackground()
                if let w = store.training.active {
                    let currentIndex = w.currentExerciseIndex
                    let currentID = currentIndex.map { w.exercises[$0].id }
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 26) {
                                header(w).appear()
                                nowPanel(w).appear(0.02)
                                ForEach(w.exercises) { ex in
                                    SetGrid(exercise: ex, isCurrent: currentID == ex.id, setFocus: $setFocus)
                                        .id(ex.id)
                                }
                                Button { showAddExercise = true } label: { Label("Add exercise", systemImage: "plus") }
                                    .buttonStyle(RelayButton(kind: .secondary, full: true))
                            }
                            .padding(.horizontal, 18).padding(.bottom, 40)
                        }
                        .scrollIndicators(.hidden)
                        .clipped()
                        .protoQAScroll()
                        .overlay(alignment: .top) { TopFade() }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: currentIndex) { _, i in
                            guard let i, w.exercises.indices.contains(i) else { return }
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(w.exercises[i].id, anchor: .top) }
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        if setFocus == nil { bottomBar(w) }
                    }
                } else if summary == nil {
                    VStack(spacing: 14) {
                        Text("No workout running").font(typeScale.sheetTitle).foregroundStyle(look.ink)
                        Button("Close") { dismiss() }.buttonStyle(RelayButton(kind: .secondary))
                    }
                }
            }
            .tapToDismissKeyboard(enabled: setFocus != nil) { setFocus = nil }
            .overlay(alignment: .bottomTrailing) {
                if setFocus != nil {
                    Button("Done") { setFocus = nil }
                        .buttonStyle(.plain)
                        .font(typeScale.secondary.weight(.medium))
                        .foregroundStyle(look.ink)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .padding(.trailing, 18).padding(.bottom, 8)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive) { store.chat.perform(.workout(.init(action: .discard, routine: "", percent: 0))); dismiss() }
        } message: { Text("Sets you've logged in it won't be saved.") }
        .sheet(isPresented: $showAddExercise) {
            AddExerciseSheet().protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(item: $summary, onDismiss: { dismiss() }) { s in
            WorkoutSummaryView(summary: s).protoSheet(look, store: store).presentationDetents([.large])
        }
        .onChange(of: store.capture.phase) { _, phase in interceptVoice(phase) }
        .task {
            RestNotifier.requestPermission()
            await demo()
        }
    }

    // MARK: Header

    func header(_ w: Workout) -> some View {
        HStack(alignment: .top) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Minimise")
            VStack(alignment: .leading, spacing: 4) {
                Text(w.name).font(typeScale.pageTitle).foregroundStyle(look.ink)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let s = max(0, Int(store.clock.map(ctx.date).timeIntervalSince(w.start)))
                    Text("\(LiveWorkoutCapsule.clock(s)) · \(w.doneSets) of \(w.totalSets) sets")
                        .font(typeScale.subtitle.monospacedDigit()).foregroundStyle(look.mute)
                }
            }
            .padding(.leading, 6)
            Spacer()
            OrbHoldButton(source: .workout)
        }
        .padding(.top, 6)
    }

    // MARK: Now (R2)

    @ViewBuilder
    func nowPanel(_ w: Workout) -> some View {
        if let v = voice {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(v.exercise) · set \(v.setNumber)").font(typeScale.label).foregroundStyle(look.mute)
                Text(v.text).font(.system(size: 64 * fontScale, weight: .regular, design: .serif)).monospacedDigit()
                    .foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.5)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(look.good)
                    (Text("Logged · heard ").foregroundStyle(look.mute) + Text("“\(v.heard)”").foregroundStyle(look.ink))
                        .font(.system(size: 15 * fontScale)).lineLimit(2)
                    Spacer(minLength: 8)
                    Button("Undo") { undoVoice(v) }
                        .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk).buttonStyle(.plain)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 6)
            .relaySurface(radius: 20)
            .transition(.scale(scale: 0.96).combined(with: .opacity))
            .id(v.id)
        } else if let i = w.currentExerciseIndex, let si = w.exercises[i].currentSetIndex {
            let ex = w.exercises[i]
            let set = ex.sets[si]
            let n = ex.sets[..<si].filter { !$0.warmup }.count
            let prev = store.training.previous(ex.name, setIndex: n, warmup: set.warmup)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(set.warmup ? "Warm-up · \(ex.name)" : "Set \(n + 1) of \(ex.workingSets.count) · \(ex.name)")
                        .font(typeScale.label).foregroundStyle(look.mute).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(store.weightUnit.load(set.weight)) × \(set.reps)").font(typeScale.serifBig).monospacedDigit().foregroundStyle(look.ink)
                        if let prev { Text("last time \(store.weightUnit.load(prev.weight)) × \(prev.reps)").font(typeScale.caption).foregroundStyle(look.faint) }
                    }
                    Text("Hold the orb and say “\(store.weightUnit.load(set.weight)) for \(set.reps)”").font(typeScale.caption).foregroundStyle(look.faint)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .relaySurface(radius: 20)
        } else {
            HStack {
                Text("Every set is done. Finish when you're ready.").font(typeScale.secondary).foregroundStyle(look.mute)
                Spacer()
            }
            .padding(16).relaySurface(radius: 20)
        }
    }

    // MARK: Bottom bar

    func bottomBar(_ w: Workout) -> some View {
        VStack(spacing: 12) {
            LiveRestCapsule().transition(.move(edge: .bottom).combined(with: .opacity))
            HStack(spacing: 10) {
                Button("Discard") { confirmDiscard = true }.buttonStyle(RelayButton(kind: .secondary))
                Button("Finish") { finish() }.buttonStyle(RelayButton(kind: .accent, full: true))
            }
        }
        .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 8)
        .background(LinearGradient(colors: [look.bg.opacity(0), look.bg.opacity(0.92), look.bg], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: store.training.restEndsAt != nil)
    }

    func finish() {
        hideKeyboard()
        guard let w = store.training.active else { return }
        let now = store.clock.now
        var done = w; done.end = now
        let s = WorkoutSummary.make(done, training: store.training, weightUnit: store.weightUnit)
        guard store.chat.perform(.workout(.init(action: w.doneSets == 0 ? .discard : .finish, routine: "", percent: 0))) != nil else { return }
        summary = s
    }

    // MARK: Voice sets

    /// A set said into the orb in the workout skips the result card: it fills the current row right away.
    func interceptVoice(_ phase: CaptureController.Phase) {
        guard phase == .result, store.capture.source == .workout, let d = store.capture.draft, !d.sets.isEmpty,
              d.foods.isEmpty, d.supplements.isEmpty, d.feelings.isEmpty, d.weight == nil, store.training.active != nil else { return }
        store.capture.discard()
        guard let applied = store.chat.perform(.log(d.logPayload)), let last = applied.loggedSets.last else { return }
        let text = d.sets.count == 1 ? "\(store.weightUnit.load(d.sets[0].weight)) × \(d.sets[0].reps)"
                                      : d.sets.map { "\(store.weightUnit.load($0.weight))×\($0.reps)" }.joined(separator: ", ")
        let v = VoiceLog(text: text, heard: d.heard, exercise: last.0, setNumber: last.1, applied: applied)
        withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)) { voice = v }
        Task {
            try? await Task.sleep(for: .seconds(12))
            if voice == v { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { voice = nil } }
        }
    }

    func undoVoice(_ v: VoiceLog) {
        v.applied.undo()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { voice = nil }
    }

    // MARK: Demo launch args

    /// `--demo-voice-set "185 for 8"` types a set into the workout's voice path; `--demo-finish` finishes it.
    func demo() async {
        guard !didRunDemo else { return }
        didRunDemo = true
        if Variant.current == .b, LaunchArgs.has("--demo-add-exercise") { showAddExercise = true }
        if Variant.current == .b, LaunchArgs.has("--demo-discard-dialog") { confirmDiscard = true }
        #if DEBUG
        if LaunchArgs.value("--push") == "add-exercise" { showAddExercise = true }
        #endif
        if let text = LaunchArgs.value("--demo-voice-set") {
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            store.capture.beginTyping(prefill: text, source: .workout)
            // Let the typing presentation settle before simulating its submit action.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            hideKeyboard()
            store.capture.submit(text)
        }
        if LaunchArgs.has("--demo-finish") {
            try? await Task.sleep(for: .milliseconds(1400))
            finish()
        }
    }
}

// MARK: Set grid (R1)

struct SetGrid: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @State private var showExerciseDetail = false
    @State private var showSwap = false
    var exercise: WorkoutExercise
    var isCurrent: Bool
    var setFocus: FocusState<WorkoutSetField?>.Binding? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Menu {
                    Button("How to do it") { showExerciseDetail = true }
                    Button("Swap exercise") { showSwap = true }
                        .disabled(!exercise.sets.contains { !$0.done })
                } label: {
                    Text(exercise.name).font(typeScale.section).foregroundStyle(isCurrent ? look.accentInk : look.ink)
                }
                if let n = exercise.note { Text(n).font(typeScale.label).foregroundStyle(look.faint).lineLimit(1) }
                Spacer()
                RestPicker(exercise: exercise.name)
            }
            .padding(.horizontal, 4)
            HStack(spacing: 0) {
                Text("Set").frame(width: 34, alignment: .leading)
                Text("Previous").frame(maxWidth: .infinity, alignment: .leading)
                Text(store.weightUnit.symbol).frame(width: 66)
                Text("Reps").frame(width: 56)
                Image(systemName: "checkmark").frame(width: 46)
            }
            .font(typeScale.caption).foregroundStyle(look.faint)
            .padding(.horizontal, 8)
            VStack(spacing: 4) {
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { i, s in
                    let n = exercise.sets[..<i].filter { !$0.warmup }.count
                    SetGridRow(exercise: exercise, set: s, number: n,
                               previous: store.training.previous(exercise.name, setIndex: n, warmup: s.warmup),
                               current: isCurrent && exercise.currentSetIndex == i, setFocus: setFocus)
                }
            }
            Button { store.chat.perform(.addSet(exercise: exercise.id)) } label: {
                Label("Add set", systemImage: "plus").font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(look.mute)
                    .frame(maxWidth: .infinity).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.track.opacity(0.6)))
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showExerciseDetail) {
            NavigationStack {
                ExerciseDetailPage(name: exercise.name)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showExerciseDetail = false } } }
            }.protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showSwap) {
            ExerciseSwapSheet(exercise: exercise).protoSheet(look, store: store)
        }
    }
}

struct WorkoutSetField: Hashable {
    enum Kind { case weight, reps }
    let setID: UUID
    let kind: Kind
}

struct SetGridRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var exercise: WorkoutExercise
    var set: WorkoutSet
    var number: Int
    var previous: WorkoutSet?
    var current: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var setFocus: FocusState<WorkoutSetField?>.Binding? = nil
    @FocusState private var localFocus: WorkoutSetField?
    private var focus: FocusState<WorkoutSetField?>.Binding { setFocus ?? $localFocus }
    typealias Field = WorkoutSetField.Kind

    var suggestion: SetSuggestion? {
        guard current, !set.done, !set.warmup, let workout = store.training.active else { return nil }
        let template = store.training.routines.first { $0.name == workout.name }?.exercises.first { $0.name == exercise.name }
        let recovery = store.body.today.flatMap { $0.day == store.todayKey ? $0.recovery : nil }
        return Progression.suggest(exercise: exercise.name, setIndex: number, template: template,
                                   history: store.training.history.filter { $0.start < workout.start },
                                   recovery: recovery, isLower: Progression.isLowerBody(exercise.name), weightUnit: store.weightUnit)
    }

    var input: SetInput {
        store.training.setInputs[set.id].flatMap { $0.unit == store.weightUnit ? $0 : nil } ?? (set.done
            ? SetInput(weight: set.weight.map { store.weightUnit.load($0) } ?? "", reps: "\(set.reps)", unit: store.weightUnit) : SetInput(unit: store.weightUnit))
    }
    var records: [SetRecord] { store.training.setRecords[set.id] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            grid
            if let suggestion {
                (Text("Next Set · ").foregroundStyle(look.accentInk) + Text(suggestion.reason).foregroundStyle(look.mute)).font(typeScale.caption)
                    .lineLimit(1).padding(.horizontal, 8)
            }
            ForEach(records.indices, id: \.self) { index in
                Text("PR · \(records[index].label(unit: store.weightUnit))").font(typeScale.caption).foregroundStyle(look.accentInk)
                    .padding(.horizontal, 8)
            }
        }
        .onChange(of: set.done) { _, done in
            if done, !records.isEmpty { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
    }

    var grid: some View {
        HStack(spacing: 0) {
            Text(set.warmup ? "W" : "\(number + 1)").font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit())
                .foregroundStyle(set.warmup ? look.amber : look.ink).frame(width: 34, alignment: .leading)
            Text(previous.map { "\(store.weightUnit.load($0.weight)) × \($0.reps)" } ?? "–")
                .font(.system(size: 14 * fontScale).monospacedDigit()).foregroundStyle(look.faint)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            field(text(for: .weight), placeholder: store.weightUnit.load(suggestion.map(\.weight) ?? set.weight), kind: .weight, pad: .decimalPad).frame(width: 66)
            field(text(for: .reps), placeholder: "\(suggestion?.reps ?? set.reps)", kind: .reps, pad: .numberPad).frame(width: 56)
            Button {
                // Resolve before dismissing focus or advancing the current row.
                if !set.done {
                    guard let values = input.values(for: set, suggestion: suggestion),
                          store.chat.perform(.editSet(exercise: exercise.id, set: set.id, weight: values.weight,
                                                      changeWeight: true, reps: values.reps)) != nil else { return }
                }
                focus.wrappedValue = nil
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                    store.chat.perform(.toggleSet(exercise: exercise.id, set: set.id))
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(set.done ? look.accent : look.track)
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(set.done ? look.onAccent : look.faint)
                }
                .frame(width: 36, height: 32).frame(width: 46, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.done ? "Set done" : "Mark set done")
            .disabled(!set.done && input.values(for: set, suggestion: suggestion) == nil)
            .sensoryFeedback(.success, trigger: set.done) { _, new in new && records.isEmpty }
        }
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(set.done ? look.accentSoft.opacity(0.55) : (current ? look.raise : .clear)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(current ? look.accent.opacity(0.7) : .clear, lineWidth: 1.2))
        .contextMenu {
            Button("Delete set", systemImage: "trash", role: .destructive) { store.chat.perform(.removeSet(exercise: exercise.id, set: set.id)) }
        }
    }

    func text(for field: Field) -> Binding<String> {
        Binding {
            return field == .weight ? input.weight : input.reps
        } set: { value in
            var draft = input
            if field == .weight { draft.weight = value } else { draft.reps = value }
            store.training.setInputs[set.id] = draft
            // Keep valid user edits in the workout when it is minimised or finished.
            // Empty text stays a placeholder and is resolved only when the check is tapped.
            guard !value.isEmpty, let values = draft.values(for: set, suggestion: nil) else { return }
            store.chat.perform(.editSet(exercise: exercise.id, set: set.id,
                                       weight: values.weight, changeWeight: field == .weight,
                                       reps: field == .reps ? values.reps : nil))
        }
    }

    func field(_ text: Binding<String>, placeholder: String, kind: Field, pad: UIKeyboardType) -> some View {
        let field = WorkoutSetField(setID: set.id, kind: kind)
        return TextField("", text: text, prompt: Text(placeholder).foregroundStyle(look.faint))
            .keyboardType(pad)
            .focused(focus, equals: field)
            .multilineTextAlignment(.center)
            .font(.system(size: 16 * fontScale, weight: .medium).monospacedDigit())
            .foregroundStyle(look.ink)
            .frame(width: kind == .weight ? 58 : 46, height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(focus.wrappedValue == field ? look.accentSoft : (set.done ? Color.clear : look.track.opacity(0.8))))
            .accessibilityLabel(kind == .weight ? "Weight in \(store.weightUnit.name)" : "Reps")
    }
}

// MARK: Add exercise

struct AddExerciseSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let inWorkout = Set(store.training.active?.exercises.map(\.name) ?? [])
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let known = store.training.exerciseLibrary.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }
        let knownNames = Set(known.map { ExerciseLibrary.normalized($0.name) })
        let library = ExerciseLibrary.shared.search(term).filter { !knownNames.contains(ExerciseLibrary.normalized($0.name)) }
        let all = known + library.map { (name: $0.name, note: Optional($0.equipmentLabel)) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Add exercise").font(typeScale.sheetTitle).foregroundStyle(look.ink).padding(.horizontal, 4)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(all.enumerated()), id: \.element.name) { i, e in
                            Button {
                                store.chat.perform(.addExercise(name: e.name, note: e.note))
                                dismiss()
                            } label: {
                                let last = store.training.lastPerformance(of: e.name)
                                Line(title: e.name, detail: [e.note, last.map { "last \(store.clock.relativeDay($0.0.start)) · \($0.1.topSet.map { "\(store.weightUnit.load($0.weight)) × \($0.reps)" } ?? "")" }]
                                        .compactMap { $0 }.joined(separator: " · ")) {
                                    if inWorkout.contains(e.name) { Text("In workout").font(typeScale.caption).foregroundStyle(look.faint) }
                                    Image(systemName: "plus.circle").foregroundStyle(look.accentInk)
                                }
                            }
                            .buttonStyle(.plain)
                            if i < all.count - 1 { Rule() }
                        }
                    }
                    .padding(.horizontal, 16).relaySurface(radius: 18)
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .tapToDismissKeyboard { hideKeyboard() }
            .protoQAScroll()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}


/// Strong-style rest setting under each exercise: tap "Rest 2:00" to choose this exercise's rest.
struct RestPicker: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var exercise: String
    @Environment(\.look) var look
    @State private var chosen: TimeInterval?

    var body: some View {
        let current = chosen ?? TrainingModel.rest(for: exercise)
        Menu {
            Picker("Rest for \(exercise)", selection: Binding(get: { current }, set: { v in
                RestSettings.set(v, for: exercise); chosen = v
            })) {
                ForEach(RestSettings.choices, id: \.self) { Text(LiveWorkoutCapsule.clock(Int($0))).tag($0) }
            }
            if RestSettings.seconds(for: exercise) != nil {
                Button("Use the default (\(LiveWorkoutCapsule.clock(Int(TrainingModel.defaultRest(for: exercise)))))") {
                    RestSettings.set(nil, for: exercise); chosen = TrainingModel.defaultRest(for: exercise)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer").font(.system(size: 11))
                Text("Rest \(LiveWorkoutCapsule.clock(Int(current)))").font(typeScale.caption.monospacedDigit())
            }
            .foregroundStyle(look.mute)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(look.ink.opacity(0.06), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Rest \(LiveWorkoutCapsule.clock(Int(current))). Change rest for \(exercise)")
    }
}
