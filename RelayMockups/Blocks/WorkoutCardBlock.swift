import SwiftUI

private struct OpenWorkoutKey: EnvironmentKey { static let defaultValue: () -> Void = {} }
extension EnvironmentValues {
    /// Leaves the chat for the full-screen workout (set by the Coach sheet).
    var openWorkout: () -> Void {
        get { self[OpenWorkoutKey.self] }
        set { self[OpenWorkoutKey.self] = newValue }
    }
}

/// A routine Coach suggested. Start runs it right here, exercise by exercise: tick sets in the chat, or open the
/// full workout screen. Live: it always shows the store's running workout.
struct WorkoutCardBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var spec: WorkoutCardSpec
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.openWorkout) var openWorkout

    var routine: Routine? {
        store.training.routines.first { $0.name == spec.routine } ?? (spec.routine.isEmpty ? store.training.nextRoutine : nil)
    }

    var body: some View {
        if let w = store.training.active {
            active(w)
        } else if let done = store.workoutsSoFar(store.todayKey).last(where: { $0.name == spec.routine }) {
            finished(done)
        } else if let r = routine {
            ready(r)
        } else {
            Panel(padding: 16) {
                Text("\(spec.routine) isn't one of your routines any more.").font(typeScale.secondary).foregroundStyle(look.mute)
            }
        }
    }

    // MARK: Ready to start

    func ready(_ r: Routine) -> some View {
        Panel(padding: 18) {
            HStack(spacing: 8) {
                Image(systemName: "dumbbell").font(.system(size: 12, weight: .medium)).foregroundStyle(look.mute)
                Text("Workout").font(typeScale.label).foregroundStyle(look.mute)
                Spacer()
                if r.id == store.training.nextRoutine?.id { Badge(kind: .accent, text: "Next in rotation") }
            }
            Text(r.name).font(typeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            Text("\(r.exercises.count) exercise\(r.exercises.count == 1 ? "" : "s") · \(r.totalSets) set\(r.totalSets == 1 ? "" : "s") · about \(r.minutes) min")
                .font(typeScale.label).foregroundStyle(look.mute).padding(.top, 2)
            VStack(spacing: 0) {
                ForEach(Array(r.exercises.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).font(typeScale.body).foregroundStyle(look.ink)
                            if let last = store.training.lastPerformance(of: t.name)?.1.topSet {
                                Text("Last time \(last.text(unit: store.weightUnit))").font(typeScale.caption).foregroundStyle(look.faint)
                            }
                        }
                        Spacer()
                        Text("\(t.sets) × \(t.reps)").font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    .padding(.vertical, 9)
                    if i < r.exercises.count - 1 { Rule() }
                }
            }
            .padding(.top, 8)
            if (spec.actions ?? []).isEmpty {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.86)) { _ = store.chat.perform(.workout(WorkoutChange(action: .start, routine: r.name, percent: 0))) }
                } label: { Label("Start \(r.name)", systemImage: "play.fill") }
                .buttonStyle(RelayButton(kind: .primary, full: true))
                .padding(.top, 14)
            }
            BlockActionRow(actions: spec.actions ?? [])
            Text("Weights are prefilled from last time.").font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
        }
    }

    // MARK: Running

    func active(_ w: Workout) -> some View {
        Panel(padding: 18) {
            HStack(spacing: 8) {
                Circle().fill(look.accent).frame(width: 7, height: 7)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let s = max(0, Int(store.clock.map(ctx.date).timeIntervalSince(w.start)))
                    Text("In progress · \(LiveWorkoutCapsule.clock(s))").font(typeScale.label.monospacedDigit()).foregroundStyle(look.accentInk)
                }
                Spacer()
                Text("\(w.doneSets) of \(w.totalSets) sets").font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            Text(w.name).font(typeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            if w.name != spec.routine && !spec.routine.isEmpty {
                Text("\(spec.routine) wasn't started because \(w.name) is running.").font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            }
            if let i = w.currentExerciseIndex {
                let e = w.exercises[i]
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(e.name).font(typeScale.bodyMedium).foregroundStyle(look.ink)
                        if let n = e.note { Text(n).font(typeScale.caption).foregroundStyle(look.faint) }
                        Spacer()
                        Text("Exercise \(i + 1) of \(w.exercises.count)").font(typeScale.caption).foregroundStyle(look.faint)
                    }
                    .padding(.bottom, 6)
                    ForEach(Array(e.sets.enumerated()), id: \.element.id) { si, s in
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) { _ = store.chat.perform(.toggleSet(exercise: e.id, set: s.id)) }
                        } label: {
                            HStack {
                                Text(s.warmup ? "W" : "\(e.sets.prefix(si + 1).filter { !$0.warmup }.count)")
                                    .font(.system(size: 13 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.faint).frame(width: 22, alignment: .leading)
                                Text(s.text(unit: store.weightUnit)).font(.system(size: 16 * fontScale).monospacedDigit()).foregroundStyle(s.done ? look.mute : look.ink)
                                Spacer()
                                TickCircle(on: s.done)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: s.done)
                        .accessibilityLabel("Set \(si + 1), \(s.text(unit: store.weightUnit))")
                        .accessibilityValue(s.done ? "Done" : "Not done")
                        if si < e.sets.count - 1 { Rule(inset: 22) }
                    }
                }
                .padding(.top, 12)
                if i + 1 < w.exercises.count {
                    Text("Next: \(w.exercises[i + 1].name)").font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
                }
            } else {
                Text("Every set is done. Finish it in the full workout to save it.").font(typeScale.secondary).foregroundStyle(look.mute).padding(.top, 8)
            }
            if let end = store.training.restEndsAt {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = Int(end.timeIntervalSince(ctx.date).rounded(.up))
                    if left > 0 {
                        HStack(spacing: 10) {
                            CountdownRing(remaining: Double(left) / max(1, store.training.restDuration), label: "", size: 22)
                            Text("Rest \(LiveWorkoutCapsule.clock(left))").font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                            Spacer()
                            Button("Skip") { store.training.skipRest() }.font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
                        }
                        .padding(.top, 12)
                    }
                }
            }
            Button("Open full workout", action: openWorkout)
                .buttonStyle(RelayButton(kind: .secondary, full: true))
                .padding(.top, 14)
            BlockActionRow(actions: spec.actions ?? [])
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.accent.opacity(0.45), lineWidth: 1))
    }

    // MARK: Done today

    func finished(_ w: Workout) -> some View {
        Panel(padding: 16) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
                Text("\(w.name) done today").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text("\(w.doneSets) set\(w.doneSets == 1 ? "" : "s") · \(store.weightUnit.show(w.volume))").font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            BlockActionRow(actions: spec.actions ?? [])
        }
    }
}
