import SwiftUI
import Charts

// Pushed Training pages. They work inside any NavigationStack (Life A Training tab, Life B Understand).

/// All finished workouts, by month.
struct TrainingHistoryPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let all = store.training.finished
        let months = Dictionary(grouping: all) { Clock.format($0.start, "MMMM yyyy") }
        let order = all.map { Clock.format($0.start, "MMMM yyyy") }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        Page {
            DetailHeader(title: "History", subtitle: "\(all.count) workouts\(store.usesLiveData ? "" : " · sample history")").appear()
            NavigationLink { ExerciseLibraryPage() } label: {
                Line(title: "Exercises", detail: "Browse the library", chevron: true)
            }.buttonStyle(.plain)
            let streak = Streaks.training(store)
            Text("Rhythm · \(streak.weeks) week\(streak.weeks == 1 ? "" : "s") · \(Streaks.sessionsThisWeek(store)) of \(PlanTargets.sessionsPerWeek) sessions this week")
                .font(typeScale.label).foregroundStyle(look.mute)
            if let week = streak.canRestoreWeek {
                Button("Count last week anyway (sick or away)") { store.chat.perform(.restoreStreakWeek(week)) }
                    .font(typeScale.label).foregroundStyle(look.accentInk)
            }
            LBWhoopOnlyActivities()
            ForEach(order, id: \.self) { m in
                VStack(alignment: .leading, spacing: 4) {
                    SectionHeader(title: m, detail: (months[m]?.count ?? 0) == 1 ? "1 workout" : "\(months[m]?.count ?? 0) workouts")
                    WorkoutList(workouts: months[m] ?? [])
                }
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One workout: when, how long, volume, every set.
struct WorkoutDetailPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var workoutID: UUID
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        Page {
            if let w = store.training.workout(workoutID) {
                DetailHeader(title: w.name, subtitle: "\(Clock.format(w.start, "EEEE, MMMM d")) · \(Clock.time(w.start)) – \(Clock.time(w.end ?? w.start))").appear()
                Panel(padding: 16) {
                    HStack(alignment: .top, spacing: 0) {
                        Stat(label: "Duration", value: "\(w.durationMinutes ?? 0)", unit: "min").frame(maxWidth: .infinity, alignment: .leading)
                        Stat(label: "Sets", value: "\(w.doneSets)").frame(maxWidth: .infinity, alignment: .leading)
                        Stat(label: "Volume", value: store.weightUnit.number(w.volume), unit: store.weightUnit.symbol).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .appear(0.03)
                if let activity = store.trackedMatch(for: w) { LBWhoopWorkoutPanel(activity: activity).appear(0.05) }
                ForEach(w.exercises.filter { $0.doneCount > 0 }) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        NavigationLink { ExerciseDetailPage(name: e.name) } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(e.name).font(typeScale.section).foregroundStyle(look.ink)
                                if let n = e.note { Text(n).font(typeScale.label).foregroundStyle(look.faint).lineLimit(1) }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                            }
                            .padding(.horizontal, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        VStack(spacing: 0) {
                            ForEach(Array(e.sets.filter(\.done).enumerated()), id: \.element.id) { i, s in
                                HStack {
                                    Text(s.warmup ? "W" : "\(e.sets.filter(\.done)[..<i].filter { !$0.warmup }.count + 1)")
                                        .font(.system(size: 14 * fontScale, weight: .medium).monospacedDigit())
                                        .foregroundStyle(s.warmup ? look.amber : look.mute).frame(width: 26, alignment: .leading)
                                    Text("\(store.weightUnit.load(s.weight)) × \(s.reps)").font(.system(size: 16 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                                    Spacer()
                                    if let e1 = s.e1RM { Text("est. 1RM \(Fmt.int(e1))").font(typeScale.caption.monospacedDigit()).foregroundStyle(look.faint) }
                                }
                                .padding(.vertical, 8)
                                if i < e.sets.filter(\.done).count - 1 { Rule(inset: 26) }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                }
            } else {
                DetailHeader(title: "Workout", subtitle: "This workout is no longer in the history.")
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every logged exercise.
struct ExerciseListPage: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let list = store.training.loggedExercises
        Page {
            DetailHeader(title: "Exercises", subtitle: "\(list.count) logged in \(store.usesLiveData ? "your" : "the sample") history").appear()
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.name) { i, e in
                    NavigationLink { ExerciseDetailPage(name: e.name) } label: { ExerciseLine(name: e.name) }.buttonStyle(.plain)
                    if i < list.count - 1 { Rule() }
                }
            }
            .padding(.horizontal, 4)
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// An exercise: est. 1RM or best set over time (Swift Charts), records, and sessions.
struct ExerciseHistoryPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var name: String
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var metric = 0

    struct Pt: Identifiable { var id: Date { date }; var date: Date; var value: Double }

    var body: some View {
        let sessions = store.training.sessions(of: name)
        let r = store.training.records(of: name)
        let note = sessions.first?.exercise.note
        let hasLoad = r.bestE1RM != nil
        let points: [Pt] = sessions.reversed().compactMap { s in
            switch metric {
            case 0: return s.exercise.bestE1RM.map { Pt(date: s.date, value: store.weightUnit.value($0)) }
            case 1: return s.exercise.topSet.flatMap { $0.weight }.map { Pt(date: s.date, value: store.weightUnit.value($0)) }
            default: return Pt(date: s.date, value: hasLoad ? store.weightUnit.value(s.exercise.volume) : Double(s.exercise.doneWorking.reduce(0) { $0 + $1.reps }))
            }
        }
        Page {
            DetailHeader(title: name, subtitle: [note, "\(sessions.count) session\(sessions.count == 1 ? "" : "s")"].compactMap { $0 }.joined(separator: " · ")).appear()
            if hasLoad {
                Picker("Metric", selection: $metric) {
                    Text("Est. 1RM").tag(0); Text("Best set").tag(1); Text("Volume").tag(2)
                }
                .pickerStyle(.segmented)
            }

            if points.count >= 2 {
                Panel {
                    let latest = points.last!
                    let first = points.first!
                    let change = latest.value - first.value
                    EdenAdaptiveRow(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Fmt.int(latest.value)).font(typeScale.serifBig).foregroundStyle(look.ink)
                        Text(unitLabel(hasLoad)).font(typeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Delta(text: "\(change >= 0 ? "▲" : "▼") \(Fmt.int(abs(change))) since \(Clock.format(first.date, "MMM d"))", good: change > 0 ? true : (change < 0 ? false : nil))
                    }
                    chart(points, metricLabel: unitLabel(hasLoad), unit: hasLoad ? store.weightUnit.symbol : "reps")
                    Text(metric == 0 ? "Best set each session, 12 reps or fewer · Epley formula, an estimate" : (metric == 1 ? "Heaviest working set each session" : "Load × reps, working sets"))
                        .font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
                }
                .appear(0.03)
            }

            if hasLoad {
                EdenAdaptiveRow(spacing: 12) {
                    Panel(padding: 16, radius: 18) {
                        Stat(label: "Heaviest", value: r.heaviest.map { store.weightUnit.load($0.set.weight) } ?? "–", unit: store.weightUnit.symbol,
                             note: r.heaviest.map { "× \($0.set.reps) · \(Clock.format($0.date, "MMM d"))" })
                    }
                    Panel(padding: 16, radius: 18) {
                        Stat(label: "Best est. 1RM", value: r.bestE1RM.map { store.weightUnit.number($0.value) } ?? "–", unit: store.weightUnit.symbol,
                             note: r.bestE1RM.map { "\(store.weightUnit.load($0.set.weight)) × \($0.set.reps) · \(Clock.format($0.date, "MMM d"))" })
                    }
                }
                EdenAdaptiveRow(spacing: 12) {
                    Panel(padding: 16, radius: 18) {
                        Stat(label: "Best volume", value: r.bestVolume.map { store.weightUnit.number($0.value) } ?? "–", unit: store.weightUnit.symbol,
                             note: r.bestVolume.map { Clock.format($0.date, "MMM d") })
                    }
                    Panel(padding: 16, radius: 18) {
                        Stat(label: "Most reps", value: r.mostReps.map { "\($0.set.reps)" } ?? "–",
                             note: r.mostReps.map { "at \(store.weightUnit.load($0.set.weight)) \(store.weightUnit.symbol) · \(Clock.format($0.date, "MMM d"))" })
                    }
                }
            } else if let m = r.mostReps {
                Panel(padding: 16, radius: 18) { Stat(label: "Most reps", value: "\(m.set.reps)", note: Clock.format(m.date, "MMM d")) }
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Sessions")
                VStack(spacing: 0) {
                    ForEach(Array(sessions.prefix(12).enumerated()), id: \.element.id) { i, s in
                        NavigationLink { WorkoutDetailPage(workoutID: s.workout.id) } label: {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(store.clock.relativeDay(s.date)) · \(s.workout.name)").font(typeScale.body).foregroundStyle(look.ink)
                                    Text(s.exercise.sets.filter(\.done).map { "\(store.weightUnit.load($0.weight))×\($0.reps)" }.joined(separator: " · "))
                                        .font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                Spacer()
                                if let e = s.exercise.bestE1RM {
                                    Text(store.weightUnit.number(e)).font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                                }
                            }
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if i < min(12, sessions.count) - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .safeAreaPadding(.bottom, Variant.current.layoutA ? ShellA.barInset(store.training.active != nil) : 0)
        .navigationBarTitleDisplayMode(.inline)
    }

    func unitLabel(_ hasLoad: Bool) -> String {
        switch metric {
        case 0: return "\(store.weightUnit.symbol) est. 1RM"
        case 1: return "\(store.weightUnit.symbol) best set"
        default: return hasLoad ? "\(store.weightUnit.symbol) volume" : "reps"
        }
    }

    func chart(_ pts: [Pt], metricLabel: String, unit: String) -> some View {
        let lo = pts.map(\.value).min() ?? 0, hi = pts.map(\.value).max() ?? 1
        let pad = max(2, (hi - lo) * 0.25)
        let title = "\(name), \(metricLabel)"
        let summary = EdenAccessibilityLabels.chart(title, latest: pts.last?.value, unit: unit)
        let dates = pts.map(\.date)
        let descriptor = AccessibleChart(
            title: title, summary: summary,
            xAxis: AccessibleChart.dateAxis(dates.min()!...dates.max()!),
            yAxis: AccessibleChart.valueAxis(metricLabel, range: (lo - pad)...(hi + pad), unit: unit),
            series: [.init(name: metricLabel, continuous: true, points: pts.map { AccessibleChart.point($0.date, $0.value) })]
        )
        return Chart {
            ForEach(pts) { p in
                AreaMark(x: .value("Day", p.date), yStart: .value("lo", lo - pad), yEnd: .value("v", p.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [look.accent.opacity(0.22), look.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Day", p.date), y: .value("v", p.value))
                    .interpolationMethod(.monotone).foregroundStyle(look.accent).lineStyle(StrokeStyle(lineWidth: 2))
                PointMark(x: .value("Day", p.date), y: .value("v", p.value))
                    .symbolSize(p.id == pts.last?.id ? 46 : 16).foregroundStyle(look.accent)
            }
        }
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint) } }
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
            AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
        .frame(height: 190).padding(.top, 12)
        .accessibilityElement()
        .accessibilityLabel(summary)
        .accessibilityChartDescriptor(descriptor)
    }
}
