import SwiftUI

// MARK: R1 Strong-style logger (current)

struct TrainingLoggerConcept: View {
    var body: some View {
        AppShell(selected: 2) { TrainingView() }
            .autoSheet([.large]) { ActiveWorkoutSheet() }
    }
}

// MARK: R2 Voice sets in the gym

struct TrainingVoiceConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        if step == 2 {
            LockScreen(time: "9:43") {
                VStack(spacing: 10) {
                    Spacer().frame(height: 300)
                    WorkoutLiveActivity()
                }
            }
        } else {
            AppShell(selected: 2) { TrainingView() }
                .autoSheet([.large]) { VoiceSetSheet() }
        }
    }
}

struct VoiceSetSheet: View {
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Upper A").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    Text("33:40 · 12 of 18 sets").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute)
                }
                Spacer()
                Text("Grid").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    .padding(.horizontal, 14).frame(height: 36).glassEffect(.regular.interactive(), in: .capsule)
                Text("Finish").font(.system(size: 15, weight: .medium)).foregroundStyle(look.onAccent)
                    .padding(.horizontal, 16).frame(height: 36).background(Capsule().fill(look.accent))
            }
            .padding(.top, 20)

            Text("Bench Press").font(TypeScale.sheetTitle).foregroundStyle(look.ink).padding(.top, 28)
            Text("Set 3 of 4 · last time 185 × 6").font(TypeScale.subtitle).foregroundStyle(look.mute).padding(.top, 2)

            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("185").font(.system(size: 96, weight: .regular, design: .serif)).foregroundStyle(look.ink)
                Text("×").font(.system(size: 44, weight: .light, design: .serif)).foregroundStyle(look.faint)
                Text("8").font(.system(size: 96, weight: .regular, design: .serif)).foregroundStyle(look.ink)
            }
            .monospacedDigit()
            .padding(.top, 10)
            HStack(spacing: 44) {
                Text("lb").frame(width: 150, alignment: .leading)
                Text("reps")
            }
            .font(TypeScale.label).foregroundStyle(look.faint).padding(.top, -6).padding(.leading, 4)

            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
                (Text("Logged · heard ").foregroundStyle(look.mute) + Text("“one eighty-five for eight”").foregroundStyle(look.ink))
                    .font(.system(size: 15))
                Spacer()
                Text("Undo").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
            }
            .padding(.top, 16)

            Rule().padding(.vertical, 18)

            VStack(spacing: 0) {
                set("W", "135 × 10", done: true)
                set("1", "185 × 8", done: true, note: "▲ 2 reps vs last")
                set("2", "185 × 8", done: true)
                set("3", "185 × 8", done: true, fresh: true)
                set("4", "185 × 8", done: false, note: "target")
            }

            Spacer(minLength: 12)

            RestCapsule().frame(maxWidth: .infinity)

            HStack(spacing: 14) {
                OrbView(state: .listening, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Listening through AirPods").font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                    Text("Say a set, “rest 2 minutes” or “next exercise”").font(TypeScale.caption).foregroundStyle(look.mute)
                }
                Spacer()
                VoiceWave(color: Look.listeningInk, bars: 12, height: 26, barWidth: 2.5)
            }
            .padding(14)
            .relaySurface(radius: 20)
            .padding(.top, 14).padding(.bottom, 8)
        }
        .padding(.horizontal, 20)
    }

    func set(_ n: String, _ v: String, done: Bool, fresh: Bool = false, note: String? = nil) -> some View {
        HStack(spacing: 14) {
            Text(n).font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(n == "W" ? look.amber : look.mute).frame(width: 22, alignment: .leading)
            Text(v).font(.system(size: 17).monospacedDigit()).foregroundStyle(done ? look.ink : look.faint)
            if let note { Text(note).font(TypeScale.caption).foregroundStyle(note.hasPrefix("▲") ? look.good : look.faint) }
            Spacer()
            ZStack {
                Circle().fill(done ? look.accent : .clear)
                Circle().strokeBorder(done ? .clear : look.faint, lineWidth: 1.3)
                if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent) }
            }
            .frame(width: 22, height: 22)
        }
        .padding(.vertical, 8).padding(.horizontal, fresh ? 10 : 0)
        .background { if fresh { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.accentSoft) } }
    }
}

struct WorkoutLiveActivity: View {
    @Environment(\.look) var look
    var body: some View {
        Platter {
            HStack(spacing: 8) {
                LifeIcon(size: 22)
                Text("Upper A · 34:02").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("13 of 18 sets").font(.system(size: 13).monospacedDigit()).foregroundStyle(.white.opacity(0.55))
            }
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bench Press · set 4 of 4").font(.system(size: 14)).foregroundStyle(.white.opacity(0.65))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("185 × 8").font(.system(size: 34, design: .serif)).foregroundStyle(.white)
                        Text("target").font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                    }
                    Text("Last set 185 × 8 · logged by voice").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                VStack(spacing: 4) {
                    CountdownRing(remaining: 0.6, label: "", size: 46)
                        .overlay(Text("1:12").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.white))
                    Text("Rest").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(.top, 12)
            HStack(spacing: 10) {
                Image(systemName: "mic.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                Text("Hold to log a set").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                Spacer()
                Text("Skip rest").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .padding(.top, 14)
        }
    }
}

// MARK: R3 Adaptive session

struct TrainingAdaptiveConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        if step == 1 {
            AppShell(selected: 2) {
                Page(spacing: 20) {
                    PageHeader(title: "Training", subtitle: "Thursday, October 8 · 5:12 PM").appear()
                    Panel(padding: 16) {
                        HStack(spacing: 0) {
                            MiniStat(label: "Recovery", value: "31", unit: "%", color: Domain.recovery(31, look), progress: 0.31)
                            MiniStat(label: "HRV", value: "29", unit: "ms", note: "normal 33–44", noteGood: false)
                            MiniStat(label: "Sleep", value: "6h 05m", note: "under 7.5 h", noteGood: false)
                        }
                    }
                    .appear(0.02)
                    ChangeCard(reason: "Needs your OK · changes today's session",
                               title: "Upper B, lighter today",
                               rows: [("Overhead press", "3 × 6 · 135", "3 × 6 · 125"),
                                      ("Pull-up", "3 × 8", "2 × 8"),
                                      ("Incline DB press", "3 × 10", "2 × 10"),
                                      ("Cable row", "3 × 12", "2 × 12"),
                                      ("Lateral raise", "3 × 15", "2 × 15"),
                                      ("Curl", "2 × 12", "1 × 12")],
                               note: "17 → 12 sets, every movement kept. Recovery is 31% and HRV has been under your normal for 3 days. Only today changes; Upper B stays as written.",
                               approve: "Approve", decline: "Train as planned")
                        .appear(0.05)
                    CoachNote(text: "If you'd rather rest, moving Upper B to Friday still gets you 4 sessions this week.", actions: ["Move to Friday"])
                }
            }
        } else {
            AppShell(selected: 2) { TrainingView() }
                .autoSheet([.large]) { AdjustedWorkoutSheet() }
        }
    }
}

struct AdjustedWorkoutSheet: View {
    @Environment(\.look) var look
    let press = Sample.Exercise(name: "Overhead Press", note: "Barbell", sets: [
        Sample.Set(n: 0, prev: "95 × 8", weight: "95", reps: "8", done: true, warm: true),
        Sample.Set(n: 1, prev: "135 × 6", weight: "125", reps: "6", done: true, warm: false),
        Sample.Set(n: 2, prev: "135 × 6", weight: "125", reps: "6", done: true, warm: false),
        Sample.Set(n: 3, prev: "135 × 5", weight: "125", reps: "", done: false, warm: false),
    ])
    let pull = Sample.Exercise(name: "Pull-up", note: "Bodyweight", sets: [
        Sample.Set(n: 1, prev: "BW × 8", weight: "BW", reps: "", done: false, warm: false),
        Sample.Set(n: 2, prev: "BW × 8", weight: "BW", reps: "", done: false, warm: false),
    ])
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Upper B").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                        HStack(spacing: 6) {
                            Text("9:48").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(look.accentInk)
                            Text("· started 5:31 PM · Northside").font(TypeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.mute)
                        Text("Lighter today · 12 of 17 sets · approved 5:14").font(TypeScale.label).foregroundStyle(look.mute)
                        Spacer()
                        Text("Undo").font(.system(size: 13, weight: .medium)).foregroundStyle(look.accentInk)
                    }
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(look.raise))
                    ExerciseBlock(exercise: press, active: true)
                    Text("Load is 125 lb, not 135. “Previous” still shows what you lifted last time.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, -12)
                    ExerciseBlock(exercise: pull)
                    VStack(alignment: .leading, spacing: 0) {
                        dropped("Incline DB press", "2 sets · was 3")
                        Rule()
                        dropped("Cable row", "2 sets · was 3")
                        Rule()
                        dropped("Lateral raise", "2 sets · was 3")
                        Rule()
                        dropped("Curl", "1 set · was 2")
                    }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Image(systemName: "ellipsis").foregroundStyle(look.ink) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish") {}.fontWeight(.medium).buttonStyle(.glassProminent).tint(look.accent)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
    func dropped(_ n: String, _ d: String) -> some View {
        HStack {
            Text(n).font(TypeScale.body).foregroundStyle(look.ink)
            Spacer()
            Text(d).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
        }
        .padding(.vertical, 11)
    }
}
