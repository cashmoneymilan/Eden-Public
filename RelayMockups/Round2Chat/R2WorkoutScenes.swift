import SwiftUI

// Storyboards 3 (workout-in-chat) and 4 (today-workout-mode). The workout is the real TrainingModel workout,
// started from the Upper B routine and prefilled from last time.

// MARK: 3 · workout-in-chat

struct R2WorkoutChatScene: View {
    var step: Int
    @Environment(AppStore.self) private var store

    var body: some View {
        let t = store.training
        let last = t.finished.first { $0.name == "Upper B" && $0.start < (t.active?.start ?? store.clock.now.addingTimeInterval(-3600)) }
        R2AskScaffold {
            if step == 1 {
                R2UserBubble(text: "Start Upper B")
                R2CoachTurn(provenance: "Worked for 1s · looked at your routines, last Upper B",
                          verdict: "Upper B, six exercises. Overhead press first.",
                          bodyText: "Weights are from your last Upper B\(last.map { " on " + Clock.format($0.start, "EEEE d MMM") } ?? ""). Log each set here, or hold the orb and say it.") {
                    R2WorkoutChatCard(phase: .set)
                }
            } else if step == 2 {
                R2EarlierRule(text: "Upper B started · \(t.active.map { Clock.time($0.start) } ?? "")")
                if let ex = t.active?.exercises.first, let s = ex.sets.last(where: { $0.done && !$0.warmup }) {
                    R2UserBubble(text: "\(Fmt.load(s.weight)) for \(s.reps)", voice: true)
                    let prev = t.previous(ex.name, setIndex: 0, warmup: false)
                    R2CoachTurn(provenance: "Logged from your voice",
                              verdict: "Set 1 done: \(Fmt.load(s.weight)) × \(s.reps).",
                              bodyText: prev.map { $0.weight == s.weight && $0.reps == s.reps ? "Same as last time. Rest starts now." : "Last time: \(Fmt.load($0.weight)) × \($0.reps). Rest starts now." }) {
                        R2WorkoutChatCard(phase: .rest)
                    }
                }
            } else if let w = t.finished.first {
                R2EarlierRule(text: "Upper B · 6 exercises logged")
                R2UserBubble(text: "Done, finish it")
                let s = WorkoutSummary.make(w, training: t)
                R2CoachTurn(provenance: "Worked for 2s · looked at this workout, last Upper B",
                          verdict: "Saved. \(w.doneSets) sets in \(w.minutes) minutes.",
                          bodyText: finishLine(s),
                          followUps: ["How's my week?", "Log dinner"]) {
                    R2FinishCard(summary: s)
                }
            }
        }
    }

    func finishLine(_ s: WorkoutSummary) -> String {
        guard let lv = s.lastVolume, lv > 0 else { return "No earlier Upper B to compare with." }
        let pct = (s.volume - lv) / lv * 100
        if abs(pct) < 1 { return "Volume matched your last Upper B. No new bests this time." }
        return String(format: "Volume %@ %.0f%% on your last Upper B.", pct > 0 ? "up" : "down", abs(pct))
            + (s.bests.isEmpty ? " No new bests this time." : "")
    }
}

/// One exercise at a time, inside the conversation.
struct R2WorkoutChatCard: View {
    enum Phase { case set, rest }
    var phase: Phase
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        if let w = store.training.active, let ei = w.currentExerciseIndex {
            let ex = w.exercises[ei]
            let next = w.exercises.indices.contains(ei + 1) ? w.exercises[ei + 1] : nil
            let cur = ex.currentSetIndex
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Upper B · exercise \(ei + 1) of \(w.exercises.count)").font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(LiveWorkoutCapsule.clock(Int(store.clock.map(ctx.date).timeIntervalSince(w.start))))
                            .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                    }
                }
                Text(ex.name).font(.system(size: 26, design: .serif)).foregroundStyle(look.ink).padding(.top, 8)
                Text("\(ex.note ?? "") · rest \(LiveWorkoutCapsule.clock(Int(TrainingModel.defaultRest(for: ex.name))))")
                    .font(TypeScale.label).foregroundStyle(look.faint).padding(.top, 2)
                VStack(spacing: 0) {
                    HStack {
                        Text("Set").frame(width: 34, alignment: .leading)
                        Text("Last time").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Target").frame(width: 84, alignment: .trailing)
                        Color.clear.frame(width: 34)
                    }
                    .font(TypeScale.caption).foregroundStyle(look.faint).padding(.bottom, 4)
                    ForEach(Array(ex.sets.enumerated()), id: \.element.id) { i, s in
                        let n = ex.sets[..<i].filter { !$0.warmup }.count
                        let prev = store.training.previous(ex.name, setIndex: n, warmup: s.warmup)
                        HStack {
                            Text(s.warmup ? "W" : "\(n + 1)").font(.system(size: 15, weight: .medium).monospacedDigit())
                                .foregroundStyle(s.warmup ? look.amber : look.ink).frame(width: 34, alignment: .leading)
                            Text(prev.map { "\(Fmt.load($0.weight)) × \($0.reps)" } ?? "–").font(.system(size: 14).monospacedDigit())
                                .foregroundStyle(look.faint).frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(Fmt.load(s.weight)) × \(s.reps)").font(.system(size: 15, weight: cur == i ? .medium : .regular).monospacedDigit())
                                .foregroundStyle(s.done ? look.mute : look.ink).frame(width: 84, alignment: .trailing)
                            R2SetMark(done: s.done, current: cur == i).frame(width: 34, alignment: .trailing)
                        }
                        .padding(.vertical, 8).padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(cur == i && phase == .set ? look.raise : .clear))
                        .padding(.horizontal, -8)
                    }
                }
                .padding(.top, 12)
                if phase == .set, let ci = cur {
                    let s = ex.sets[ci]
                    Button("Log set \(ex.sets[..<ci].filter { !$0.warmup }.count + 1) · \(Fmt.load(s.weight)) × \(s.reps)") {}
                        .buttonStyle(RelayButton(kind: .primary, full: true)).padding(.top, 14)
                    HStack(spacing: 6) {
                        Image(systemName: "mic").font(.system(size: 12))
                        Text("Or hold the orb and say “\(Fmt.load(s.weight)) for \(s.reps)”").font(TypeScale.label)
                    }
                    .foregroundStyle(look.mute).frame(maxWidth: .infinity).padding(.top, 10)
                } else if phase == .rest {
                    R2ChatRestRow().padding(.top, 14)
                }
                if let next {
                    Rule().padding(.top, 14)
                    HStack(spacing: 6) {
                        Text("Next:").foregroundStyle(look.faint)
                        Text(next.name).foregroundStyle(look.ink)
                        Text("· \(next.workingSets.count) × \(next.workingSets.first?.reps ?? 0)").foregroundStyle(look.faint)
                        Spacer()
                        Text("Skip ahead").foregroundStyle(look.mute)
                    }
                    .font(TypeScale.label).padding(.top, 12)
                }
            }
            .padding(16)
            .relaySurface(radius: 20)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.accent.opacity(0.4), lineWidth: 1))
        }
    }
}

struct R2SetMark: View {
    var done: Bool
    var current: Bool
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            if done {
                Circle().fill(look.accent)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent)
            } else {
                Circle().strokeBorder(current ? look.accent : look.faint.opacity(0.7), lineWidth: current ? 1.6 : 1.2)
            }
        }
        .frame(width: 22, height: 22)
    }
}

/// Rest inside the chat card: the ring with the time, −15 / +15 / Skip.
struct R2ChatRestRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        if let end = store.training.restEndsAt {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let left = max(0, end.timeIntervalSince(ctx.date))
                HStack(spacing: 14) {
                    ZStack {
                        CountdownRing(remaining: left / max(1, store.training.restDuration), label: "", size: 58)
                        Text(LiveWorkoutCapsule.clock(Int(left.rounded(.up)))).font(.system(size: 15, weight: .medium).monospacedDigit())
                            .foregroundStyle(look.ink)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text("Rest").font(TypeScale.body).foregroundStyle(look.ink)
                            if let w = store.training.active, let ei = w.currentExerciseIndex, let ci = w.exercises[ei].currentSetIndex {
                                let s = w.exercises[ei].sets[ci]
                                Text("· then set \(w.exercises[ei].sets[..<ci].filter { !$0.warmup }.count + 1), \(Fmt.load(s.weight)) × \(s.reps)")
                                    .font(TypeScale.label).foregroundStyle(look.mute).lineLimit(1).minimumScaleFactor(0.85)
                            }
                        }
                        HStack(spacing: 8) { pill("−15"); pill("+15"); pill("Skip", accent: true) }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
    func pill(_ t: String, accent: Bool = false) -> some View {
        Text(t).font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(accent ? look.accentInk : look.ink)
            .padding(.horizontal, 10).frame(height: 34)
            .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.12) : Color.white.opacity(0.15)))
    }
}

/// The finished workout, as a card in the conversation.
struct R2FinishCard: View {
    var summary: WorkoutSummary
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let w = summary.workout
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
                Text("Saved to Training").font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                Text(Clock.time(w.start) + " – " + Clock.time(w.end ?? w.start)).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
            }
            Text(w.name).font(.system(size: 26, design: .serif)).foregroundStyle(look.ink).padding(.top, 8)
            HStack(spacing: 0) {
                stat("Time", "\(w.minutes)", "min")
                stat("Sets", "\(w.doneSets)", "of \(w.totalSets)")
                stat("Volume", Fmt.int(summary.volume), "lb")
            }
            .padding(.top, 12)
            if let lv = summary.lastVolume {
                Text("Last Upper B: \(Fmt.int(lv)) lb").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 6)
            }
            VStack(spacing: 0) {
                ForEach(Array(w.exercises.enumerated()), id: \.element.id) { i, e in
                    Rule()
                    HStack {
                        Text(e.name).font(TypeScale.secondary).foregroundStyle(look.ink).lineLimit(1)
                        Spacer()
                        Text("\(e.doneCount) × ").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                        + Text(e.topSet.map { "\(Fmt.load($0.weight)) × \($0.reps)" } ?? "–").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.top, 12)
            Rule()
            HStack(spacing: 18) {
                Label("Open workout", systemImage: "arrow.up.right.square").foregroundStyle(look.accentInk)
                Label("Undo", systemImage: "arrow.uturn.backward").foregroundStyle(look.mute)
                Spacer()
            }
            .font(.system(size: 14, weight: .medium)).padding(.top, 12)
        }
        .padding(16)
        .relaySurface(radius: 20)
    }
    func stat(_ k: String, _ v: String, _ u: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(TypeScale.caption).foregroundStyle(look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v).font(.system(size: 24, design: .serif)).foregroundStyle(look.ink).monospacedDigit()
                Text(u).font(TypeScale.caption).foregroundStyle(look.mute)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 4 · today-workout-mode

/// Option C's bar (Today · Food · Training · Care + the Coach orb), drawn for context.
struct R2TabBar: View {
    var selected = 0
    @Environment(\.look) var look
    var body: some View {
        let items = [("Today", "sun.max"), ("Food", "fork.knife"), ("Training", "dumbbell"), ("Care", "heart.text.square")]
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    VStack(spacing: 3) {
                        Image(systemName: items[i].1).font(.system(size: 19)).frame(height: 24)
                        Text(items[i].0).font(.system(size: 10, weight: .medium)).fixedSize()
                    }
                    .foregroundStyle(i == selected ? look.accentInk : look.ink)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background { if i == selected { Capsule().fill(look.isGlass ? Color.black.opacity(0.06) : Color.white.opacity(0.1)).padding(.horizontal, 1) } }
                }
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .capsule)
            OrbView(state: .idle, size: 40).frame(width: 62, height: 62).glassEffect(.regular.interactive(), in: .circle)
        }
        .padding(.horizontal, 16)
    }
}

struct R2TodayWorkoutScene: View {
    var step: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        NavigationStack {
            Group {
                if step == 2 { R2TodayWorkoutMode() } else { TodayA() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaPadding(.bottom, step == 2 ? 70 : 76)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if step == 3 {
                    LiveWorkoutCapsule().frame(height: 48).glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, 22)
                }
                R2TabBar(selected: 0)
            }
        }
    }
}

/// Today while a workout runs: the current exercise big, the sets compact, the rest timer, a way back.
struct R2TodayWorkoutMode: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        if let w = store.training.active, let ei = w.currentExerciseIndex {
            let ex = w.exercises[ei]
            let ci = ex.currentSetIndex
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                            Text("Back to Today").font(.system(size: 15, weight: .medium))
                        }
                        .foregroundStyle(look.ink).padding(.horizontal, 14).frame(height: 40)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text("\(Int(store.clock.map(ctx.date).timeIntervalSince(w.start)) / 60) min · \(w.doneSets) of \(w.totalSets) sets")
                                .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(w.name) · exercise \(ei + 1) of \(w.exercises.count)").font(TypeScale.label).foregroundStyle(look.mute)
                        Text(ex.name).font(.system(size: 40, design: .serif)).foregroundStyle(look.ink)
                        Text(ex.note ?? "").font(TypeScale.label).foregroundStyle(look.faint)
                    }
                    if let ci {
                        let s = ex.sets[ci]
                        let n = ex.sets[..<ci].filter { !$0.warmup }.count
                        let prev = store.training.previous(ex.name, setIndex: n, warmup: s.warmup)
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Set \(n + 1) of \(ex.workingSets.count)").font(TypeScale.label).foregroundStyle(look.mute)
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(s.weight == nil ? "Bodyweight" : "\(Fmt.load(s.weight)) lb").font(.system(size: 30, design: .serif))
                                    Text("× \(s.reps)").font(.system(size: 30, design: .serif))
                                }
                                .foregroundStyle(look.ink)
                                Text(prev.map { "Last time \(Fmt.load($0.weight)) × \($0.reps)" } ?? "First time").font(TypeScale.caption).foregroundStyle(look.faint)
                            }
                            Spacer()
                        }
                        LiveRestCapsule()
                        HStack(spacing: 10) {
                            OrbView(state: .idle, size: 30).frame(width: 48, height: 48).glassEffect(.regular.interactive(), in: .circle)
                            Button("Log set \(n + 1)") {}.buttonStyle(RelayButton(kind: .primary, full: true))
                        }
                    }
                    SetGrid(exercise: ex, isCurrent: true)
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Up next")
                        VStack(spacing: 0) {
                            ForEach(Array(w.exercises.enumerated().filter { $0.offset > ei }), id: \.element.id) { i, e in
                                HStack {
                                    Text(e.name).font(TypeScale.secondary).foregroundStyle(look.ink)
                                    Spacer()
                                    Text("\(e.workingSets.count) × \(e.workingSets.first?.reps ?? 0) · \(Fmt.load(e.workingSets.first?.weight))")
                                        .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                                }
                                .padding(.vertical, 9)
                                if i < w.exercises.count - 1 { Rule() }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(PageBackground())
        }
    }
}
