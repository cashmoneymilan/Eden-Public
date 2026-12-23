import SwiftUI

// E2 · Evening voice check-in. Offered from 8 PM (prototype time) while tonight's check-in isn't saved.
//
// Drop-in for other tabs:   if store.care.eveningCheckInDue { EveningCheckInCard() }
// The card presents the whole flow itself (listen up to 30 s → result → Approve saves).

/// The card that offers tonight's check-in.
struct EveningCheckInCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var flow: EveningCheckInFlow.Start?

    var body: some View {
        let earlier = (store.care.draft?.day == store.clock.todayKey ? store.care.draft?.scores : nil) ?? []
        Panel(padding: 16) {
            HStack(spacing: 10) {
                OrbView(state: .idle, size: 26)
                Text("Wind-down").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Spacer()
                Text(store.clock.timeText).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
            }
            Text("How was today? Say it in your own words, up to 30 seconds. I'll fill in the scores, the journal and the checklist for you to approve.")
                .font(TypeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if !earlier.isEmpty {
                Text("Already heard today: " + earlier.compactMap { $0.quote.map { "“\($0)”" } }.joined(separator: ", "))
                    .font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("Type instead") { flow = .typing }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button { flow = .listening } label: { Label("Check in", systemImage: "mic.fill") }
                    .buttonStyle(RelayButton(kind: .accent, full: true))
            }
            .padding(.top, 14)
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.accent.opacity(0.35)))
        .fullScreenCover(item: $flow) { start in
            EveningCheckInFlow(start: start)
                .environment(store)
                .environment(\.look, look)
                .tint(look.accentInk)
                .preferredColorScheme(store.settings.preferredScheme)
        }
        .task {
            if (LaunchArgs.has("--demo-checkin") || LaunchArgs.has("--demo-checkin-type") || LaunchArgs.has("--demo-listening")), flow == nil {
                try? await Task.sleep(for: .milliseconds(900))
                flow = LaunchArgs.has("--demo-listening") ? .listening : .typing
            }
        }
    }
}

/// Listen (30-second ring) → read → result with scores quoting his words, journal, ticks → Approve.
struct EveningCheckInFlow: View {
    enum Start: String, Identifiable { case listening, typing; var id: String { rawValue } }
    enum Stage { case listening, typing, result }

    var start: Start
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var stage: Stage = .listening
    @State private var speech = SpeechService()
    @State private var startedAt = Date()
    @State private var notice: String?
    @State private var typed = ""
    @State private var reading: CheckInReading?
    @State private var heardSeconds = 0
    @State private var ticksOn: Set<Int> = []
    @State private var dosesOn: Set<String> = []
    @State private var finishing = false
    @FocusState private var focused: Bool

    static let limit: Double = 30
    static let sample = "Pretty good day. Energy dipped after lunch, legs are sore from Lower A. Mood's good. Walked 9k steps and took the magnesium with dinner."

    var body: some View {
        ZStack {
            PageBackground()
            switch stage {
            case .listening: listening
            case .typing: typing
            case .result: result
            }
        }
        .overlay(alignment: .topLeading) {
            ProtoMark().padding(.leading, 38).padding(.top, 46).ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) {
            Button(role: .close) { speech.cancel(); dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.trailing, 18).padding(.top, 6)
            .accessibilityLabel("Close")
        }
        .task {
            if start == .typing {
                stage = .typing
                if LaunchArgs.has("--demo-checkin") {
                    typed = Self.sample
                    try? await Task.sleep(for: .milliseconds(500))
                    read(typed)
                    if LaunchArgs.has("--approve") {
                        try? await Task.sleep(for: .milliseconds(1200))
                        approve()
                    }
                }
            } else if LaunchArgs.has("--demo-listening") {
                // Screenshot of the listening stage without starting the microphone.
                stage = .listening
                startedAt = Date().addingTimeInterval(-12)
            } else {
                await listen()
            }
        }
    }

    // MARK: Listening

    func listen() async {
        stage = .listening
        startedAt = Date()
        finishing = false
        let ok = await speech.start()
        guard stage == .listening else { speech.cancel(); return }
        if !ok { toTyping(speech.problem?.message ?? "Listening isn't available. Type it instead."); return }
        startedAt = Date()
        try? await Task.sleep(for: .seconds(Self.limit))
        if stage == .listening, !finishing { await stopListening() }
    }

    func stopListening() async {
        guard !finishing else { return }
        finishing = true
        heardSeconds = Int(Date().timeIntervalSince(startedAt).rounded())
        let text = await speech.finish()
        guard stage == .listening else { return }
        if text.isEmpty { toTyping("I didn't hear anything. Type it instead, or close and try again.") } else { read(text) }
    }

    func toTyping(_ why: String?) {
        speech.cancel()
        notice = why
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { stage = .typing }
    }

    var listening: some View {
        VStack(spacing: 0) {
            Text("Wind-down · \(store.clock.timeText)").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 60)
            Text("How was today?").font(.system(size: 34, design: .serif)).foregroundStyle(look.ink).padding(.top, 8)
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let elapsed = min(Self.limit, max(0, ctx.date.timeIntervalSince(startedAt)))
                VStack(spacing: 0) {
                    Button { Task { await stopListening() } } label: {
                        ZStack {
                            HoldRings(size: 120)
                            Circle().stroke(look.track, lineWidth: 3).frame(width: 150, height: 150)
                            Circle().trim(from: 0, to: elapsed / Self.limit)
                                .stroke(Look.listeningInk, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90)).frame(width: 150, height: 150)
                            OrbView(state: .listening, size: 120)
                        }
                        .frame(height: 220)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Done talking")
                    .padding(.top, 16)
                    Text("\(LiveWorkoutCapsule.clock(Int(elapsed))) of 0:30").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                }
            }
            Group {
                if speech.transcript.isEmpty {
                    Text(speech.isListening ? "Say how you feel, what you did, anything you'd like to remember." : "Starting the microphone…")
                        .font(.system(size: 22, design: .serif)).foregroundStyle(look.faint).multilineTextAlignment(.center)
                } else {
                    let t = speech.transcript
                    let split = t.range(of: " ", options: .backwards)
                    LiveWords(settled: split.map { String(t[..<$0.lowerBound]) } ?? "", live: split.map { String(t[$0.upperBound...]) } ?? t, size: 22, align: .center)
                }
            }
            .padding(.horizontal, 26).padding(.top, 24)
            VoiceWave(color: Look.listeningInk, bars: 40, height: 40, barWidth: 3)
                .opacity(0.55 + 0.45 * min(1, speech.level * 3 + 0.3))
                .padding(.top, 22)
            Spacer()
            Text("Tap the orb when you're done").font(TypeScale.caption).foregroundStyle(look.faint)
            Button("Type instead") { typed = speech.transcript; toTyping(nil) }
                .buttonStyle(RelayButton(kind: .ghost)).padding(.bottom, 20)
            if speech.onDevice { Text("On-device speech").font(TypeScale.caption).foregroundStyle(look.faint).padding(.bottom, 10) }
        }
        .padding(.horizontal, 18)
        .appear()
    }

    // MARK: Typing

    var typing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wind-down · \(store.clock.timeText)").font(TypeScale.label).foregroundStyle(look.mute)
                    Text("How was today?").font(.system(size: 34, design: .serif)).foregroundStyle(look.ink)
                }
                .padding(.top, 60)
                if let n = notice {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "mic.slash").font(.system(size: 12, weight: .medium)).foregroundStyle(look.amber).padding(.top, 2)
                        Text(n).font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                    }
                }
                TextField("", text: $typed, prompt: Text("Pretty good day. Legs are sore…").foregroundStyle(look.faint), axis: .vertical)
                    .font(.system(size: 20, design: .serif)).foregroundStyle(look.ink)
                    .lineLimit(4...10)
                    .focused($focused)
                    .padding(16).relaySurface(radius: 18)
                Button { typed = Self.sample } label: { Chip(text: "Use a sample answer") }.buttonStyle(.plain)
                HStack(spacing: 10) {
                    Button("Speak instead") { Task { await listen() } }.buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button("Read it") { read(typed) }.buttonStyle(RelayButton(kind: .primary, full: true))
                        .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
        .appear()
        .onAppear { if LaunchArgs.has("--demo-checkin") == false { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { focused = true } } }
    }

    // MARK: Reading

    func read(_ text: String) {
        focused = false
        let r = CheckInReader.read(text, supplements: store.care.supplements)
        reading = r
        ticksOn = Set(r.ticks.map(\.index)).union(dataTicks.map(\.index)).subtracting(doneToday)
        dosesOn = Set(r.doses.map(\.supplementID).filter { store.care.taken($0, on: store.clock.todayKey) == nil })
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { stage = .result }
    }

    var doneToday: Set<Int> { store.care.done[store.clock.todayKey] ?? [] }

    /// Ticks backed by data already logged today (not his words).
    var dataTicks: [CheckInReading.Tick] {
        var out: [CheckInReading.Tick] = []
        let day = store.clock.todayKey
        let protein = store.food.totals(on: day).protein
        if protein >= store.todayTargets.proteinFloor { out.append(.init(index: 0, quote: "\(Int(protein)) g protein logged today")) }
        if let w = store.training.workouts(on: day).first(where: { $0.end != nil && $0.name != TrainingModel.looseName }) {
            out.append(.init(index: 3, quote: "\(w.name) logged at \(Clock.time(w.start))"))
        }
        if let wi = store.body.weighIns.first(where: { $0.day == day }) {
            out.append(.init(index: 4, quote: "weighed in at \(Clock.time(wi.time))"))
        }
        return out
    }

    /// Tonight's words win over earlier ones for the same kind.
    var combined: [(score: CheckScore, earlier: Bool)] {
        let tonight = reading?.scores ?? []
        let earlier = (store.care.draft?.day == store.clock.todayKey ? store.care.draft?.scores : nil) ?? []
        var out = tonight.map { ($0, false) }
        for e in earlier where !tonight.contains(where: { $0.kind == e.kind }) { out.append((e, true)) }
        return out
    }

    var result: some View {
        let r = reading ?? CheckInReading(heard: "")
        let scores = combined
        let kinds: [CheckKind] = [.mood, .energy, .soreness, .stress] + (scores.contains { $0.score.kind == .sleep } ? [.sleep] : [])
        let ticks = r.ticks + dataTicks.filter { d in !r.ticks.contains { $0.index == d.index } }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    OrbView(state: .idle, size: 26)
                    Text("Tonight's check-in").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    Spacer()
                    Text(heardSeconds > 0 ? "from \(heardSeconds) s of voice" : "from what you typed").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                .padding(.top, 64)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(kinds.enumerated()), id: \.element) { i, k in
                        if let s = scores.first(where: { $0.score.kind == k }) {
                            ScoreRow(score: s.score, earlier: s.earlier)
                        } else {
                            HStack {
                                Text(k.title).font(TypeScale.body).foregroundStyle(look.mute)
                                Spacer()
                                Text("Not mentioned · left blank").font(TypeScale.label).foregroundStyle(look.faint)
                            }
                            .padding(.vertical, 12)
                        }
                        if i < kinds.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4).relaySurface(radius: 18)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Journal").font(TypeScale.label).foregroundStyle(look.mute)
                        Spacer()
                        Button("Change the words") { typed = r.heard; notice = nil; withAnimation { stage = .typing } }
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(look.accentInk).buttonStyle(.plain)
                    }
                    .padding(.horizontal, 4)
                    Text(r.journal).font(.system(size: 18, design: .serif)).foregroundStyle(look.ink).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).relaySurface(radius: 18)
                    Text("Your words, punctuation only.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                }

                if !ticks.isEmpty || !r.doses.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Checklist").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(ticks.enumerated()), id: \.element.id) { i, t in
                                let already = doneToday.contains(t.index)
                                toggleLine(on: already || ticksOn.contains(t.index), locked: already,
                                           title: store.care.commandments.indices.contains(t.index) ? store.care.commandments[t.index] : "Item",
                                           detail: already ? "Already ticked today" : (r.ticks.contains(t) ? "“\(t.quote)”" : t.quote)) {
                                    if ticksOn.contains(t.index) { ticksOn.remove(t.index) } else { ticksOn.insert(t.index) }
                                }
                                if i < ticks.count - 1 || !r.doses.isEmpty { Rule(inset: 34) }
                            }
                            ForEach(Array(r.doses.enumerated()), id: \.element.id) { i, d in
                                let taken = store.care.taken(d.supplementID, on: store.clock.todayKey)
                                toggleLine(on: taken != nil || dosesOn.contains(d.supplementID), locked: taken != nil,
                                           title: [d.name, d.dose ?? store.care.supplement(d.supplementID)?.dose].compactMap { $0 }.joined(separator: " "),
                                           detail: taken.map { "Already ticked at \(Clock.time($0.time))" } ?? "“\(d.quote)”") {
                                    if dosesOn.contains(d.supplementID) { dosesOn.remove(d.supplementID) } else { dosesOn.insert(d.supplementID) }
                                }
                                if i < r.doses.count - 1 { Rule(inset: 34) }
                            }
                        }
                        .padding(.horizontal, 16).relaySurface(radius: 18)
                    }
                }

                HStack(spacing: 10) {
                    Button("Discard") { dismiss() }.buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button("Approve") { approve() }.buttonStyle(RelayButton(kind: .accent, full: true))
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
        .appear()
    }

    func toggleLine(on: Bool, locked: Bool, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().strokeBorder(on ? .clear : look.faint, lineWidth: 1.5)
                    if on {
                        Circle().fill(locked ? look.mute.opacity(0.5) : look.accent)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(look.onAccent)
                    }
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(TypeScale.body).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(TypeScale.caption).foregroundStyle(look.mute)
                }
                Spacer()
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
    }

    // MARK: Save

    func approve() {
        guard let r = reading else { return }
        let care = store.care
        let day = store.clock.todayKey
        let ticked = ticksOn.subtracting(doneToday)
        let doses = dosesOn.filter { care.taken($0, on: day) == nil }.map { id in
            LogPayload.Dose(supplementID: id, dose: r.doses.first { $0.supplementID == id }?.dose)
        }
        guard let applied = store.chat.perform(.eveningCheckIn(scores: r.scores, journal: r.journal, ticks: Array(ticked), doses: doses)) else { return }
        let scoreCount = care.checkIn(on: day)?.scores.count ?? 0
        var detail = ["\(scoreCount) score\(scoreCount == 1 ? "" : "s")"]
        if !ticked.isEmpty || !doses.isEmpty { detail.append("\(ticked.count + doses.count) ticked") }
        store.capture.showToast(Toast(title: "Check-in saved", detail: detail.joined(separator: " · "), undo: applied.undo))
        dismiss()
    }
}

/// One score line: name, the words it came from, five capsules and a plain word.
struct ScoreRow: View {
    var score: CheckScore
    var earlier = false
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(score.kind.title).font(TypeScale.body).foregroundStyle(look.ink)
                Text([score.quote.map { "“\($0)”" }, earlier ? "earlier today" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 4) {
                    ForEach(1...5, id: \.self) { i in
                        Capsule().fill(i <= score.value ? look.accent : look.track).frame(width: 14, height: 8)
                    }
                }
                Text(score.kind.word(score.value)).font(TypeScale.caption).foregroundStyle(look.mute)
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
