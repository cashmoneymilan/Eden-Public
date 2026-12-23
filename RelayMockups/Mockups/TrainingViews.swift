import SwiftUI
import Charts

// MARK: Training home

struct RoutineTile: View {
    var routine: Sample.Routine
    var next = false
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(routine.name).font(TypeScale.serifMid).foregroundStyle(look.ink)
                Spacer()
                if next { Text("Next").font(.system(size: 11, weight: .medium)).foregroundStyle(look.accentInk)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(look.accentSoft)) }
            }
            Text("\(routine.exercises) exercises · \(routine.sets) sets").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 6)
            Spacer(minLength: 14)
            Text("Last \(routine.last) · \(routine.minutes) min").font(TypeScale.caption).foregroundStyle(look.faint)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .relaySurface(radius: 16)
    }
}

struct TrainingView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            PageHeader(title: "Training", subtitle: "3 sessions this week · Lower A is next").appear()

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Routines", detail: "4 of 6", action: "See all")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Array(Sample.routines.enumerated()), id: \.offset) { i, r in
                        RoutineTile(routine: r, next: i == 1)
                    }
                }
                HStack(spacing: 10) {
                    Button { } label: { Label("Start Lower A", systemImage: "play.fill") }
                        .buttonStyle(RelayButton(kind: .primary, full: true))
                    Button("Empty workout") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                }
                .padding(.top, 4)
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Last 4 weeks", detail: "Sept 9 – Oct 6", action: "Calendar")
                Panel {
                    HStack(alignment: .top, spacing: 0) {
                        Stat(label: "Workouts", value: "13", note: "▲ 2 vs prior 4 wks", noteColor: look.good).frame(maxWidth: .infinity, alignment: .leading)
                        Stat(label: "Working sets", value: "211", note: "52 a week").frame(maxWidth: .infinity, alignment: .leading)
                        Stat(label: "Avg session", value: "58", unit: "min").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Training days").font(TypeScale.caption).foregroundStyle(look.mute)
                        RoutineBars(marks: Sample.training, height: 22)
                        HStack {
                            Text("Sept 7").font(.system(size: 10)).foregroundStyle(look.faint)
                            Spacer()
                            Text("Today").font(.system(size: 10)).foregroundStyle(look.faint)
                        }
                    }
                    .padding(.top, 20)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Working sets per week").font(TypeScale.caption).foregroundStyle(look.mute)
                        WeekSetsChart()
                    }
                    .padding(.top, 18)
                }
            }
            .id("weeks")

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Gym")
                GymCard()
            }
            .id("gym")

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Recent", action: "Calendar")
                VStack(spacing: 0) {
                    recent("Lower B", "Mon, Oct 5 · 55 min", "15 sets · 18,240 lb")
                    Rule()
                    recent("Upper B", "Sat, Oct 3 · 61 min", "17 sets · 12,960 lb")
                    Rule()
                    recent("Lower A", "Fri, Oct 2 · 58 min", "16 sets · 21,105 lb")
                }
                .padding(.horizontal, 4)
            }
        }
    }
    func recent(_ n: String, _ d: String, _ v: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
            Text(v).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
        }
        .padding(.vertical, 11)
    }
}

struct WeekSetsChart: View {
    @Environment(\.look) var look
    let weeks: [(String, Double)] = [("Sept 9", 48), ("Sept 16", 55), ("Sept 23", 51), ("Sept 30", 57)]
    var body: some View {
        Chart {
            ForEach(Array(weeks.enumerated()), id: \.offset) { i, w in
                BarMark(x: .value("Week", w.0), y: .value("Sets", w.1), width: .ratio(0.42))
                    .foregroundStyle(i == weeks.count - 1 ? look.accent : look.accent.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .annotation(position: .top, spacing: 4) {
                        Text("\(Int(w.1))").font(.system(size: 11).monospacedDigit()).foregroundStyle(look.mute)
                    }
            }
        }
        .chartYAxis(.hidden)
        .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
        .frame(height: 100)
    }
}

struct GymCard: View {
    @Environment(\.look) var look
    let busy: [Double] = [0.2, 0.35, 0.6, 0.75, 0.5, 0.3, 0.25, 0.3, 0.4, 0.55, 0.8, 0.95, 0.85, 0.6, 0.35]
    var body: some View {
        Panel {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Northside Strength Club").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    HStack(spacing: 6) {
                        Circle().fill(look.good).frame(width: 7, height: 7)
                        Text("Open until 11 PM · 6 min away").font(TypeScale.label).foregroundStyle(look.mute)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(busy.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(i == 3 ? look.ink : look.track)
                        .frame(height: 6 + 40 * busy[i])
                }
            }
            .frame(height: 46, alignment: .bottom)
            .padding(.top, 16)
            HStack {
                Text("6 AM").font(.system(size: 10)).foregroundStyle(look.faint)
                Spacer()
                Text("Usually not busy right now").font(TypeScale.caption).foregroundStyle(look.mute)
                Spacer()
                Text("8 PM").font(.system(size: 10)).foregroundStyle(look.faint)
            }
            .padding(.top, 6)
        }
    }
}

// MARK: Active workout

struct ActiveWorkoutSheet: View {
    @Environment(\.look) var look
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Upper A").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                        HStack(spacing: 6) {
                            Text("32:14").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(look.accentInk)
                            Text("· started 9:09 AM · Northside").font(TypeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                    ForEach(Sample.upperA) { ex in ExerciseBlock(exercise: ex, active: ex.name == "Chest-Supported Row") }
                    Button { } label: { Label("Add exercise", systemImage: "plus") }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu { Button("Discard workout", systemImage: "trash", role: .destructive) {} } label: { Image(systemName: "ellipsis") }.tint(look.ink)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish") {}.fontWeight(.medium).buttonStyle(.glassProminent).tint(look.accent)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) { RestCapsule().padding(.bottom, 6) }
        }
        .presentationDetents([.large])
    }
}

struct ExerciseBlock: View {
    var exercise: Sample.Exercise
    var active = false
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(exercise.name).font(TypeScale.section).foregroundStyle(look.accentInk)
                if let n = exercise.note { Text(n).font(TypeScale.label).foregroundStyle(look.faint) }
                Spacer()
                Image(systemName: "ellipsis").foregroundStyle(look.mute)
            }
            HStack(spacing: 0) {
                Text("Set").frame(width: 36, alignment: .leading)
                Text("Previous").frame(maxWidth: .infinity, alignment: .leading)
                Text("lb").frame(width: 64)
                Text("Reps").frame(width: 56)
                Image(systemName: "checkmark").frame(width: 44)
            }
            .font(TypeScale.caption).foregroundStyle(look.faint)
            VStack(spacing: 4) {
                ForEach(exercise.sets) { s in SetRow(set: s, current: active && !s.done && s.id == exercise.sets.first(where: { !$0.done })?.id) }
            }
        }
    }
}

struct SetRow: View {
    var set: Sample.Set
    var current: Bool
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 0) {
            Text(set.warm ? "W" : "\(set.n)").font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(set.warm ? look.amber : look.ink).frame(width: 36, alignment: .leading)
            Text(set.prev).font(.system(size: 14).monospacedDigit()).foregroundStyle(look.faint).frame(maxWidth: .infinity, alignment: .leading)
            field(set.weight, placeholder: false).frame(width: 64)
            field(set.reps.isEmpty ? (current ? "" : "–") : set.reps, placeholder: set.reps.isEmpty).frame(width: 56)
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(set.done ? look.accent : look.track)
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(set.done ? look.onAccent : look.faint)
            }
            .frame(width: 34, height: 30).frame(width: 44)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(set.done ? look.accentSoft.opacity(0.55) : (current ? look.raise : .clear)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(current ? look.accent.opacity(0.5) : .clear))
    }
    func field(_ t: String, placeholder: Bool) -> some View {
        Text(t.isEmpty ? " " : t).font(.system(size: 16, weight: .medium).monospacedDigit())
            .foregroundStyle(placeholder ? look.faint : look.ink)
            .frame(width: 52, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(set.done ? .clear : look.track.opacity(0.8)))
    }
}

struct RestCapsule: View {
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 14) {
            Text("−15").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.mute)
            HStack(spacing: 9) {
                CountdownRing(remaining: 0.56, label: "", size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Rest").font(TypeScale.caption).foregroundStyle(look.mute)
                    Text("1:24").font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                }
            }
            Text("+15").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.mute)
            Rectangle().fill(look.rule).frame(width: 1, height: 26)
            Text("Skip").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
        }
        .padding(.horizontal, 20).frame(height: 60)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: Summary

struct WorkoutSummarySheet: View {
    @Environment(\.look) var look
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 14) {
                        OrbView(state: .idle, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Upper A, done").font(TypeScale.serifBig).foregroundStyle(look.ink)
                            Text("Tuesday · 9:09 – 10:11 AM · Northside").font(TypeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                    .appear()
                    Panel {
                        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 18) {
                            GridRow {
                                Stat(label: "Duration", value: "62", unit: "min")
                                Stat(label: "Working sets", value: "17", note: "1 skipped")
                            }
                            GridRow {
                                Stat(label: "Volume", value: "14,820", unit: "lb", note: "▲ 6% vs last Upper A", noteColor: look.good)
                                Stat(label: "Personal bests", value: "2")
                            }
                        }
                    }
                    .appear(0.04)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Personal bests")
                        VStack(spacing: 0) {
                            pr("Bench Press", "190 lb × 6", "est. 1RM 221 lb · was 216")
                            Rule()
                            pr("Chest-Supported Row", "145 lb × 10", "est. 1RM 193 lb · was 187")
                        }
                        .padding(.horizontal, 4)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Exercises")
                        VStack(spacing: 0) {
                            ex("Bench Press", "3 sets · best 190 × 6", "3,230 lb")
                            Rule(); ex("Chest-Supported Row", "3 sets · best 145 × 10", "4,205 lb")
                            Rule(); ex("Incline Dumbbell Press", "3 sets · best 65 × 10", "1,820 lb")
                            Rule(); ex("Lat Pulldown", "3 sets · best 150 × 10", "4,350 lb")
                            Rule(); ex("Lateral Raise", "3 sets · best 25 × 15", "1,035 lb")
                            Rule(); ex("Triceps Pushdown", "2 sets · best 60 × 12", "1,380 lb")
                        }
                        .padding(.horizontal, 4)
                        Text("Volume is load × reps for completed sets. Dumbbell loads are not doubled.")
                            .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4).padding(.top, 8)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.icloud").foregroundStyle(look.good)
                        Text("Saved to Life · in your calendar").font(TypeScale.label).foregroundStyle(look.mute)
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") {}.fontWeight(.medium) } }
        }
    }
    func pr(_ n: String, _ v: String, _ d: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(look.accentInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
            Text(v).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
        }
        .padding(.vertical, 11)
    }
    func ex(_ n: String, _ d: String, _ v: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            Spacer()
            Text(v).font(.system(size: 14).monospacedDigit()).foregroundStyle(look.mute)
        }
        .padding(.vertical, 10)
    }
}

// MARK: Calendar history

struct CalendarHistoryView: View {
    @Environment(\.look) var look
    // October 2026 starts on a Thursday.
    let workouts: [Int: String] = [1: "Upper A", 2: "Lower A", 3: "Upper B", 5: "Lower B", 6: "Upper A"]
    let sept: Set<Int> = [1, 3, 4, 8, 10, 12, 15, 17, 18, 22, 24, 26, 29]
    var body: some View {
        Page {
            DetailHeader(title: "History", subtitle: "86 workouts since February").appear()
            Panel {
                HStack {
                    Text("October 2026").font(TypeScale.serifMid).foregroundStyle(look.ink)
                    Spacer()
                    Image(systemName: "chevron.left").foregroundStyle(look.accentInk).frame(width: 36)
                    Image(systemName: "chevron.right").foregroundStyle(look.faint).frame(width: 36)
                }
                month(startWeekday: 4, days: 31, marks: Swift.Set(workouts.keys), selected: 6, today: 6)
                    .padding(.top, 14)
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Tuesday, October 6")
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Upper A").font(TypeScale.serifBody).foregroundStyle(look.ink)
                            Text("9:09 – 10:11 AM · 17 sets · 14,820 lb").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        }
                        Spacer()
                        Badge(kind: .accent, text: "2 bests")
                    }
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, 4)
            }

            Panel {
                Text("September 2026").font(TypeScale.serifMid).foregroundStyle(look.ink)
                month(startWeekday: 2, days: 30, marks: sept, selected: nil, today: nil).padding(.top, 14)
                Text("13 workouts · 214 working sets").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 12)
            }
        }
    }

    func month(startWeekday: Int, days: Int, marks: Swift.Set<Int>, selected: Int?, today: Int?) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        let cells: [Int?] = Array(repeating: nil, count: startWeekday) + (1...days).map { Optional($0) }
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(["S", "M", "T", "W", "T", "F", "S"].indices, id: \.self) { i in
                    Text(["S", "M", "T", "W", "T", "F", "S"][i]).font(TypeScale.caption).foregroundStyle(look.faint).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: cols, spacing: 6) {
                ForEach(cells.indices, id: \.self) { i in
                    if let d = cells[i] {
                        let has = marks.contains(d)
                        let sel = selected == d
                        let future = today != nil && d > today!
                        VStack(spacing: 3) {
                            Text("\(d)").font(.system(size: 16, weight: sel ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(sel ? look.onPrimary : (future ? look.faint : look.ink))
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(sel ? look.primaryFill : .clear))
                            Circle().fill(has ? look.accent : .clear).frame(width: 5, height: 5)
                        }
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
        }
    }
}

// MARK: Exercise detail

struct ExerciseDetailView: View {
    @State private var metric = 0
    @Environment(\.look) var look
    let e1rm: [Sample.Point] = (0..<12).map { i in
        Sample.Point(date: Sample.day(-77 + i * 7), value: 198 + Double(i) * 2.1 + 2.5 * sin(Double(i) * 1.3))
    }
    var body: some View {
        Page {
            DetailHeader(title: "Bench Press", subtitle: "Barbell · chest, triceps · 24 sessions").appear()
            Picker("Metric", selection: $metric) {
                Text("Est. 1RM").tag(0); Text("Best set").tag(1); Text("Volume").tag(2)
            }
            .pickerStyle(.segmented)

            Panel {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("221").font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text("lb est. 1RM").font(TypeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    Delta(text: "▲ 19 lb in 12 weeks", good: true)
                }
                Chart {
                    ForEach(e1rm) { p in
                        AreaMark(x: .value("Week", p.date), yStart: .value("lo", 190), yEnd: .value("e1RM", p.value))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [look.accent.opacity(0.25), look.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Week", p.date), y: .value("e1RM", p.value))
                            .interpolationMethod(.monotone).foregroundStyle(look.accent)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        PointMark(x: .value("Week", p.date), y: .value("e1RM", p.value))
                            .symbolSize(18).foregroundStyle(look.accent)
                    }
                }
                .chartYScale(domain: 190...230)
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 21)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                    AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint) } }
                .frame(height: 190).padding(.top, 12)
                Text("Sets of 12 reps or fewer · Epley formula").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
            }

            HStack(spacing: 12) {
                Panel(padding: 16, radius: 18) { Stat(label: "Heaviest", value: "195", unit: "lb", note: "× 4 · Sept 17") }
                Panel(padding: 16, radius: 18) { Stat(label: "Best volume", value: "3,420", unit: "lb", note: "Sept 24") }
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Sessions")
                VStack(spacing: 0) {
                    row("Today", "135×10 · 190×6 · 190×6 · 190×5", "221")
                    Rule(); row("Thu, Oct 1", "135×10 · 185×6 · 185×6 · 185×5", "216")
                    Rule(); row("Thu, Sept 24", "135×10 · 185×6 · 185×6 · 180×7", "216")
                    Rule(); row("Thu, Sept 17", "135×10 · 195×4 · 185×5 · 185×5", "215")
                }
                .padding(.horizontal, 4)
            }
        }
    }
    func row(_ d: String, _ sets: String, _ e: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(d).font(TypeScale.body).foregroundStyle(look.ink)
                Text(sets).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            Spacer()
            Text(e).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
        }
        .padding(.vertical, 11)
    }
}
