import SwiftUI

/// Life A · Training: the next routine (from the Upper/Lower rotation in history), routine tiles, the last 30 days,
/// records and history. Start opens the full-screen workout.
struct TrainingTab: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let tr = store.training
        let week = tr.sessions(inWeekEnding: store.clock.today)
        Page {
            PageHeader(title: "Training", subtitle: "\(week) of 4 sessions this week\(tr.nextRoutine.map { " · \($0.name) is next" } ?? "")",
                       source: .workout).askContext(store.trainingAskContext).appear()

            if let w = tr.active {
                Button { store.ui.showWorkout = true } label: {
                    Panel(padding: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(w.name) in progress").font(typeScale.bodyMedium).foregroundStyle(look.ink)
                                Text("\(w.doneSets) of \(w.totalSets) sets · started \(Clock.time(w.start))").font(typeScale.label).foregroundStyle(look.mute)
                            }
                            Spacer()
                            Text("Resume").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                        }
                    }
                }
                .buttonStyle(.plain)
                .appear(0.02)
            } else if let next = tr.nextRoutine {
                NextRoutinePanel(routine: next).appear(0.02)
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Routines", detail: "Upper / Lower rotation")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(tr.routines) { r in LiveRoutineTile(routine: r, next: r.id == tr.nextRoutine?.id) }
                }
            }
            .appear(0.04)

            TrainingMonthPanel().id("month")

            RecordsSection().id("records")

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SectionHeader(title: "History")
                    NavigationLink { TrainingHistoryPage() } label: {
                        Text("See all").font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
                    }
                    .padding(.trailing, 4)
                }
                WorkoutList(workouts: Array(tr.finished.prefix(6)))
            }
            .id("history")
        }
        .navigationDestination(isPresented: $demoPush) { demoPage }
        .task {
            if let v = LaunchArgs.value("--push"), ["workout", "history", "exercises"].contains(v) || v.hasPrefix("exercise:"), !demoPushed { demoPushed = true; try? await Task.sleep(for: .milliseconds(600)); demoPush = true }
        }
    }

    @State private var demoPush = false
    @State private var demoPushed = false

    /// `--push workout|history|exercises|exercise:<name>` opens a page (screenshots).
    @ViewBuilder var demoPage: some View {
        let v = LaunchArgs.value("--push") ?? ""
        if v == "workout", let w = store.training.finished.first { WorkoutDetailPage(workoutID: w.id) }
        else if v == "history" { TrainingHistoryPage() }
        else if v == "exercises" { ExerciseListPage() }
        else if v.hasPrefix("exercise:") { ExerciseDetailPage(name: String(v.dropFirst(9))) }
        else { EmptyView() }
    }
}

/// "Next" with the routine in serif and a Start button.
struct NextRoutinePanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var routine: Routine
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let tr = store.training
        let lastAny = tr.finished.first { $0.name != TrainingModel.looseName }
        let lastThis = tr.lastDone(routine.name)
        Panel {
            Text("Next").font(typeScale.label).foregroundStyle(look.mute)
            Text(routine.name).font(typeScale.serifBig).foregroundStyle(look.ink).padding(.top, 2)
            Text("\(routine.exercises.count) exercise\(routine.exercises.count == 1 ? "" : "s") · \(routine.totalSets) set\(routine.totalSets == 1 ? "" : "s") · about \(routine.minutes) min")
                .font(typeScale.label).foregroundStyle(look.mute).padding(.top, 2)
            if let lastAny {
                Text("After \(lastAny.name) \(store.clock.relativeDay(lastAny.start).lowercasedRelative)\(lastThis.map { " · last \(routine.name) \(store.clock.relativeDay($0.start).lowercasedRelative)" } ?? "")")
                    .font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 10)
            }
            Button { startRoutine(routine, store: store) } label: { Label("Start \(routine.name)", systemImage: "play.fill") }
                .buttonStyle(RelayButton(kind: .accent, full: true)).padding(.top, 16)
        }
    }
}

struct LiveRoutineTile: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var routine: Routine
    var next: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let last = store.training.lastDone(routine.name)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(routine.name).font(typeScale.serifMid).foregroundStyle(look.ink)
                Spacer()
                if next {
                    Text("Next").font(.system(size: 11 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(look.accentSoft))
                }
            }
            Text("\(routine.exercises.count) exercise\(routine.exercises.count == 1 ? "" : "s") · \(routine.totalSets) set\(routine.totalSets == 1 ? "" : "s")").font(typeScale.label).foregroundStyle(look.mute).padding(.top, 6)
            Text(last.map { "Last \(store.clock.relativeDay($0.start))\($0.durationMinutes.map { " · \($0) min" } ?? "")" } ?? "Not done yet")
                .font(typeScale.caption).foregroundStyle(look.faint).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 3)
            Spacer(minLength: 12)
            HStack(alignment: .bottom) {
                Spacer(minLength: 4)
                if store.training.active == nil {
                    Button("Start") { startRoutine(routine, store: store) }
                        .font(.system(size: 14 * fontScale, weight: .medium))
                        .foregroundStyle(next ? look.onPrimary : look.ink)
                        .padding(.horizontal, 12).frame(height: 30)
                        .background {
                            if next { Capsule().fill(look.primaryFill) }
                            else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
                        }
                        .contentShape(Capsule())
                        .buttonStyle(.plain)
                        .accessibilityLabel("Start \(routine.name)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
        .relaySurface(radius: 16)
    }
}

@MainActor
func startRoutine(_ r: Routine, store: AppStore) {
    guard store.chat.perform(.workout(.init(action: .start, routine: r.name, percent: 0))) != nil else { return }
    store.ui.showWorkout = true
}

extension String {
    /// "Today" → "today", "Monday" → "on Monday", "Sep 29" → "on Sep 29".
    var lowercasedRelative: String {
        switch self {
        case "Today", "Yesterday": return lowercased()
        default: return "on \(self)"
        }
    }
}

/// Training days over 30 days, with counts.
struct TrainingMonthPanel: View {
    @EdenTypography private var fontScale
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let tr = store.training
        let from = store.clock.day(-29)
        let month = tr.finished.filter { $0.start >= from && $0.name != TrainingModel.looseName }
        let sets = month.reduce(0) { $0 + $1.doneSets }
        let avg = month.compactMap(\.durationMinutes)
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Last 30 days")
            Panel {
                HStack(alignment: .top, spacing: 0) {
                    Stat(label: "Workouts", value: "\(month.count)").frame(maxWidth: .infinity, alignment: .leading)
                    Stat(label: "Working sets", value: "\(sets)").frame(maxWidth: .infinity, alignment: .leading)
                    Stat(label: "Avg session", value: avg.isEmpty ? "–" : "\(avg.reduce(0, +) / avg.count)", unit: "min").frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 8) {
                    RoutineBars(marks: tr.trainingMarks(clock: store.clock), height: 22)
                    HStack {
                        Text(Clock.format(from, "MMM d")).font(.system(size: 10 * fontScale)).foregroundStyle(look.faint)
                        Spacer()
                        Text("Today").font(.system(size: 10 * fontScale)).foregroundStyle(look.faint)
                    }
                }
                .padding(.top, 18)
            }
        }
    }
}

/// Main lifts with their best estimated 1RM; each opens the exercise.
struct RecordsSection: View {
    @EdenTypography private var fontScale
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let tr = store.training
        // The main lift of each routine first, then the most frequent others.
        let main = tr.routines.compactMap { $0.exercises.first?.name }
        let names = main + tr.loggedExercises.map(\.name).filter { !main.contains($0) }
        let lifts = names.filter { tr.records(of: $0).bestE1RM != nil }.prefix(5).map { (name: $0, x: 0) }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionHeader(title: "Exercises", detail: "best est. 1RM")
                NavigationLink { ExerciseListPage() } label: {
                    Text("See all").font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
                }
                .padding(.trailing, 4)
            }
            VStack(spacing: 0) {
                ForEach(Array(lifts.enumerated()), id: \.element.name) { i, e in
                    NavigationLink { ExerciseDetailPage(name: e.name) } label: {
                        ExerciseLine(name: e.name)
                    }
                    .buttonStyle(.plain)
                    if i < lifts.count - 1 { Rule() }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

struct ExerciseLine: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var name: String
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let r = store.training.records(of: name)
        let n = store.training.sessions(of: name).count
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(typeScale.body).foregroundStyle(look.ink)
                Text("\(n) session\(n == 1 ? "" : "s")\(r.heaviest.map { " · heaviest \(store.weightUnit.load($0.set.weight)) × \($0.set.reps)" } ?? "")")
                    .font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            Spacer()
            if let e = r.bestE1RM {
                Text("\(store.weightUnit.show(e.value))").font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// Workouts as lines; each opens its detail.
struct WorkoutList: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var workouts: [Workout]
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(workouts.enumerated()), id: \.element.id) { i, w in
                NavigationLink { WorkoutDetailPage(workoutID: w.id) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(w.name).font(typeScale.body).foregroundStyle(look.ink)
                            Text("\(store.clock.relativeDay(w.start)) · \(w.durationMinutes.map { "\($0) min" } ?? "")")
                                .font(typeScale.label).foregroundStyle(look.mute)
                        }
                        Spacer()
                        Text("\(w.doneSets) set\(w.doneSets == 1 ? "" : "s") · \(store.weightUnit.show(w.volume))").font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < workouts.count - 1 { Rule() }
            }
            if workouts.isEmpty {
                Text("No workouts yet.").font(typeScale.secondary).foregroundStyle(look.mute).padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 4)
    }
}
