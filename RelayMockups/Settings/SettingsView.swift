import SwiftUI

/// Settings (docs/design/settings/settings.html): every row shows its current answer. You → Eden → Today & reminders →
/// Look → Privacy → Help, with your profile and connections on top and a broken connection above everything.
struct SettingsView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmReset = false
    @State private var confirmDeleteChats = false
    @State private var demoAbout = false
    @State private var demoMemory = false
    @State private var demoPage: String?

    var body: some View {
        @Bindable var settings = store.settings
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings").font(typeScale.pageTitle).foregroundStyle(look.ink)
                        if !store.personal && Variant.current.showsPrototypeUI {
                            Text("\(Variant.current.appName) · \(Variant.current.pitch)").font(typeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                    .appear()

                    if let live = store.live, store.usesLiveData {
                        if live.whoopConnection?.needsReconnect == true { whoopAlert(live) }
                        profileCard(live)
                        connections(live)
                    }

                    SettingGroup(title: "You") {
                        if store.personal {
                            NavigationLink { PersonalHealthPage() } label: {
                                SettingRow(symbol: "heart", title: "Apple Health", value: "Permissions")
                            }.buttonStyle(.plain)
                            NavigationLink { ChatGPTSettingsView() } label: {
                                SettingRow(symbol: "person", title: "ChatGPT", value: store.chat.connection.isConnected ? "Connected" : "Connect")
                            }.buttonStyle(.plain)
                            NavigationLink { ProviderPage() } label: {
                                SettingRow(symbol: "sparkles", title: "AI provider", value: store.chat.transport?.label ?? "Offline")
                            }.buttonStyle(.plain)
                        }
                        NavigationLink { GoalsPage() } label: {
                            SettingRow(symbol: "target", title: "Goals & targets", value: targetsValue)
                        }.buttonStyle(.plain)
                        NavigationLink { TrainingSettingsPage() } label: {
                            SettingRow(symbol: "dumbbell", title: "Training", value: trainingValue)
                        }.buttonStyle(.plain)
                        NavigationLink { CareSupplementsPage() } label: {
                            SettingRow(symbol: "pills", title: "Supplements", value: supplementsValue)
                        }.buttonStyle(.plain)
                    }

                    SettingGroup(title: "Eden") {
                        if AppIdentity.isPublic && store.live != nil { PlusSettingsRow(plus: store.plus) }
                        HStack(spacing: 12) {
                            OrbView(state: .idle, size: 18, animated: false).frame(width: 22)
                            Text("Use Eden").font(typeScale.body).foregroundStyle(look.ink)
                            Spacer()
                            Toggle("Use Eden", isOn: $settings.edenEnabled).labelsHidden().tint(look.accent)
                                .onChange(of: settings.edenEnabled) { _, on in if !on { store.chat.endTemporary() } }
                        }
                        .padding(.vertical, 8)
                        if settings.edenEnabled {
                            NavigationLink { CoachEnginePicker() } label: {
                                SettingRow(symbol: "sparkles", title: "Answers from", value: store.personal ? (store.chat.transport?.label ?? "Offline") : settings.coachEngine.title)
                            }.buttonStyle(.plain)
                            NavigationLink { CoachVoicePicker() } label: {
                                SettingRow(symbol: "waveform", title: "Voice", value: voiceValue)
                            }.buttonStyle(.plain)
                            NavigationLink { MemoryPage() } label: {
                                SettingRow(symbol: "brain", title: "What Eden remembers",
                                           value: store.memory.items.isEmpty ? "Nothing yet" : "\(store.memory.items.count)")
                            }.buttonStyle(.plain)
                            NavigationLink { GRSettingsView() } label: {
                                SettingRow(symbol: "hand.raised", title: "Asks before", value: askValue)
                            }.buttonStyle(.plain)
                            NavigationLink { AutoSaveSettingsPage() } label: {
                                SettingRow(symbol: "timer", title: "Saves after", value: !settings.autoSave ? "Always ask" : settings.countdown == 0 ? "Right away" : "\(settings.countdown) seconds")
                            }.buttonStyle(.plain)
                            Menu {
                                Picker("Keep conversations", selection: Binding(get: { settings.keepChats },
                                                                                set: { store.chat.perform(.keepChats($0)) })) {
                                    ForEach(KeepChats.allCases, id: \.self) { Text($0.title).tag($0) }
                                }
                            } label: { SettingRow(symbol: "bubble.left.and.text.bubble.right", title: "Keep conversations", value: settings.keepChats.title) }
                            .buttonStyle(.plain)
                            NavigationLink { GRActivityLog() } label: {
                                SettingRow(symbol: "clock.arrow.circlepath", title: "What Eden did", value: activityValue)
                            }.buttonStyle(.plain)
                        }
                    }

                    SettingGroup(title: "Today & reminders") {
                        if Variant.current == .c {
                            Button {
                                dismiss()
                                Task { try? await Task.sleep(for: .milliseconds(450)); store.ui.requestTodayEdit = true }
                            } label: { SettingRow(symbol: "rectangle.3.group", title: "What's on Today", value: "Edit") }
                            .buttonStyle(.plain)
                        }
                        NavigationLink { RemindersSettingsPage() } label: {
                            SettingRow(symbol: "bell", title: "Reminders", value: remindersValue)
                        }.buttonStyle(.plain)
                        NavigationLink { WidgetsHelpPage() } label: {
                            SettingRow(symbol: "square.grid.2x2", title: "Widgets", value: "How to add")
                        }.buttonStyle(.plain)
                    }

                    SettingGroup(title: "Look") {
                        NavigationLink { LookSettingsPage() } label: {
                            SettingRow(symbol: "paintbrush", title: "Theme & colour", value: "\(settings.appearance.title) · \(settings.accent.title)")
                        }.buttonStyle(.plain)
                    }

                    if store.usesLiveData {
                        SettingGroup(title: "Privacy") {
                            Button { openURL(LiveStore.base.appendingPathComponent("privacy")) } label: {
                                SettingRow(symbol: "hand.raised.square", title: "Privacy policy")
                            }.buttonStyle(.plain)
                            Button { openURL(LiveStore.base.appendingPathComponent("terms")) } label: {
                                SettingRow(symbol: "doc.text", title: "Terms")
                            }.buttonStyle(.plain)
                            Button { confirmDeleteChats = true } label: {
                                SettingRow(symbol: "trash", title: "Delete all chats")
                            }.buttonStyle(.plain)
                                .disabled(store.chat.sync?.canDeleteAll != true)
                                .confirmationDialog("Delete all chats?", isPresented: $confirmDeleteChats, titleVisibility: .visible) {
                                    Button("Delete all chats", role: .destructive) { store.chat.deleteAll() }
                                    Button("Cancel", role: .cancel) {}
                                } message: {
                                    Text("This deletes your chat history on this iPhone and from your Eden account.")
                                }
                        }
                    }

                    SettingGroup(title: "Help") {
                        Button {
                            store.ui.showSettings = false
                            Task { try? await Task.sleep(for: .milliseconds(450)); FreshStartCenter.shared.open = .choose }
                        } label: { SettingRow(symbol: "arrow.clockwise", title: "Fresh start", value: "About 5 min") }
                        .buttonStyle(.plain)
                        if Variant.current == .c || LTShell.sampleReview {
                            Button {
                                dismiss()
                                Task { try? await Task.sleep(for: .milliseconds(450)); OBCenter.shared.open = .tour }
                            } label: { SettingRow(symbol: "map", title: "Tour") }
                            .buttonStyle(.plain)
                        }
                        if store.usesLiveData {
                            Button { openURL(URL(string: "mailto:milan@muriithistudios.com?subject=\(AppIdentity.name)%20support")!) } label: {
                                SettingRow(symbol: "questionmark.circle", title: "Contact support")
                            }.buttonStyle(.plain)
                        }
                    }

                    if !store.personal && Variant.current.showsPrototypeUI { prototypeSections }

                    Text(versionLine).font(typeScale.caption).foregroundStyle(look.faint)
                        .frame(maxWidth: .infinity).padding(.top, 4)
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .protoQAScroll()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(role: .close) { dismiss() }.tint(look.ink) }
            }
            .navigationDestination(isPresented: $demoAbout) { AboutPrototypeView() }
            .navigationDestination(isPresented: $demoMemory) { MemoryPage() }
            .navigationDestination(item: $demoPage) { page in
                switch page {
                case "reminders": RemindersSettingsPage()
                case "look": LookSettingsPage()
                case "training": TrainingSettingsPage()
                case "widgets": WidgetsHelpPage()
                case "saving": AutoSaveSettingsPage()
                case "profile": if let live = store.live { ProfileSettingsPage(live: live) }
                case "whoop": if let live = store.live { WhoopSettingsPage(live: live) }
                default: EmptyView()
                }
            }
            .task {
                if Variant.current == .b, LaunchArgs.has("--demo-about") {
                    try? await Task.sleep(for: .milliseconds(900))
                    demoAbout = true
                }
                if Variant.current == .b, LaunchArgs.has("--demo-reset-dialog") { confirmReset = true }
                #if DEBUG
                if LaunchArgs.value("--push") == "about" { demoAbout = true }
                if let p = LaunchArgs.value("--push"), ["reminders", "look", "training", "widgets", "saving", "profile", "whoop"].contains(p) {
                    try? await Task.sleep(for: .milliseconds(600)); demoPage = p
                }
                if LaunchArgs.value("--push") == "memory" {
                    if store.memory.items.isEmpty {
                        for (t, k, e) in [("Cut to 175 lb by March", MemoryItem.Kind.goal, false), ("Left knee: no deep squats", .health, true),
                                          ("Trains Mon, Wed, Fri around 5 PM", .schedule, false), ("No pork; mostly eats out on Fridays", .preference, true)] {
                            store.memory.apply(.add(MemoryItem(text: t, kind: k, added: store.now, byEden: e)))
                        }
                    }
                    demoMemory = true
                }
                #endif
            }
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Reset sample data?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    store.chat.perform(.resetSampleData)
                    store.capture.showToast(Toast(title: "Sample data reset", detail: nil, undo: nil))
                }
            } message: {
                Text("Your logs in this prototype go back to the sample week. Settings stay.")
            }
        }
    }


    // MARK: Top: problem, profile, connections

    private func whoopAlert(_ live: LiveStore) -> some View {
        NavigationLink { WhoopSettingsPage(live: live) } label: {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg").font(.system(size: 17)).foregroundStyle(look.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("WHOOP needs you to sign in again").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                    Text(live.whoopConnection?.lastSync.map { "No new data since \(store.clock.relativeDay($0)) \(Clock.time($0))" } ?? "No new data")
                        .font(typeScale.label).foregroundStyle(look.mute)
                }
                Spacer(minLength: 8)
                Text("Sign in").font(.system(size: 15 * fontScale, weight: .semibold)).foregroundStyle(look.onAccent)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(look.amber, in: .rect(cornerRadius: 14))
            }
            .padding(14)
            .background(look.amberSoft.opacity(0.5), in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(look.amber.opacity(0.55), lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    private func profileCard(_ live: LiveStore) -> some View {
        NavigationLink { ProfileSettingsPage(live: live) } label: {
            Panel(padding: 14) {
                HStack(spacing: 14) {
                    let name = live.me?.name ?? ""
                    Group {
                        if let initial = name.first { Text(String(initial).uppercased()).font(.system(size: 26 * fontScale, design: .serif)) }
                        else { Image(systemName: "person.fill").font(.system(size: 22)) }
                    }
                    .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(RadialGradient(colors: [look.accent.opacity(0.95), look.accent.opacity(0.55)],
                                                                 center: .init(x: 0.35, y: 0.3), startRadius: 2, endRadius: 40)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name.isEmpty ? "Add your name" : name).font(.system(size: 22 * fontScale, design: .serif)).foregroundStyle(look.ink)
                        if let email = live.me?.email { Text(email).font(typeScale.label).foregroundStyle(look.mute).lineLimit(1) }
                        HStack(spacing: 6) { chip(store.weightUnit.symbol); chip(PersonZone.cityName.components(separatedBy: " · ").first ?? "") }.padding(.top, 4)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(typeScale.caption).foregroundStyle(look.mute)
            .padding(.horizontal, 8).padding(.vertical, 3).background(look.track, in: .capsule)
    }

    private func connections(_ live: LiveStore) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Connections")
            HStack(spacing: 8) {
                NavigationLink { WhoopSettingsPage(live: live) } label: { sourceCard("WHOOP", whoopState(live)) }
                NavigationLink { HealthSettingsPage() } label: {
                    sourceCard("Health", store.healthSteps.lastRead.map { (.ok, Clock.time($0)) } ?? (.off, "Not read"))
                }
                NavigationLink { ChatGPTSettingsView() } label: {
                    sourceCard("ChatGPT", store.chat.connection.isConnected ? (.ok, store.chat.connection.modelName ?? "Connected") : (.off, "Not connected"))
                }
            }
            .buttonStyle(.plain)
        }
        .task { await live.refreshWhoop() }
    }

    private enum SourceState { case ok, warn, off }

    private func whoopState(_ live: LiveStore) -> (SourceState, String) {
        guard let w = live.whoopConnection else { return (.off, "—") }
        if w.needsReconnect { return (.warn, "Sign in again") }
        if w.connected { return (.ok, w.lastSync.map(Self.ago) ?? "Syncing") }
        if w.bridge { return (.ok, "Bridge") }
        return (.off, w.configured ? "Connect" : "Not set up")
    }

    private func sourceCard(_ name: String, _ state: (SourceState, String)) -> some View {
        let color: Color = state.0 == .ok ? look.accentInk : state.0 == .warn ? look.amber : look.faint
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(state.0 == .off ? Color.clear : color).overlay(Circle().strokeBorder(color, lineWidth: state.0 == .off ? 1.5 : 0))
                    .frame(width: 7, height: 7)
                Text(name).font(typeScale.caption).foregroundStyle(look.mute)
            }
            Text(state.1).font(typeScale.secondary.monospacedDigit()).foregroundStyle(state.0 == .warn ? look.amber : state.0 == .off ? look.mute : look.ink)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11).padding(.vertical, 10)
        .background((state.0 == .warn ? look.amberSoft.opacity(0.4) : look.track), in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(state.0 == .warn ? look.amber.opacity(0.5) : look.hairline, lineWidth: 0.75))
    }

    private static func ago(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .abbreviated
        return Date().timeIntervalSince(date) < 60 ? "Just now" : f.localizedString(for: date, relativeTo: Date())
    }

    // MARK: Current answers

    private var targetsValue: String {
        let t = store.food.targets
        return t.kcal == 0 ? "Not set" : "\(Fmt.n(t.kcal)) kcal · \(Fmt.n(t.protein)) g"
    }
    private var trainingValue: String {
        let n = store.training.routines.count
        return "\(PlanTargets.sessionsPerWeek) a week" + (n > 0 ? " · \(n) routines" : "")
    }
    private var supplementsValue: String {
        let n = store.care.supplements.count
        let dose = store.care.peptides.first.map { " · " + $0.product } ?? ""
        return (n == 0 ? "None" : "\(n)") + dose
    }
    private var voiceValue: String {
        LocalVoice(id: store.settings.coachVoiceID)?.name ?? (store.settings.coachVoiceID == nil ? "Default" : "Cloud voice")
    }
    private var askValue: String {
        let g = store.chat.guardrails
        let ask = GRArea.allCases.filter { g.mode($0) == .ask }.map(\.title)
        return ask.isEmpty ? "Never" : ask.count == GRArea.allCases.count ? "Everything" : ask.count == 1 ? ask[0] : "\(ask.count) areas"
    }
    private var activityValue: String {
        let n = store.activity.entries.filter { Calendar.current.isDate($0.time, inSameDayAs: store.now) }.count
        return n == 0 ? "Nothing today" : "Today · \(n)"
    }
    private var remindersValue: String {
        let s = store.settings, t = s.checkInTiming
        guard s.coachCheckIns || s.careReminders || !s.nudges.isEmpty else { return "Off" }
        let times = CheckInSlot.allCases.filter { s.coachCheckIns && t.enabled($0) }.map { Clock.format(t.time($0, on: store.now), "h:mm") }
        return times.isEmpty ? "Supplements only" : times.joined(separator: " · ")
    }
    private var versionLine: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(AppIdentity.name) \(v)" + (b.isEmpty ? "" : " (\(b))")
    }

    // MARK: Prototype (sample builds only)

    @ViewBuilder private var prototypeSections: some View {
        @Bindable var settings = store.settings
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Pretend it's", detail: "for demos")
            Panel(padding: 16) {
                ForEach(Array(Pretend.allCases.enumerated()), id: \.element) { i, p in
                    Button { store.clock.pretend = p } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(typeScale.body).foregroundStyle(look.ink)
                                Text(pretendDetail(p)).font(typeScale.label).foregroundStyle(look.mute)
                            }
                            Spacer()
                            if store.clock.pretend == p {
                                Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accentInk)
                            }
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < Pretend.allCases.count - 1 { Rule() }
                }
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Prototype")
            #if DEBUG
            Toggle("Dose calculator", isOn: $settings.doseCalculator)
            #endif
            Panel(padding: 16) {
                NavigationLink { AboutPrototypeView() } label: {
                    Line(symbol: "info.circle", title: "About this prototype", chevron: true)
                }
                .buttonStyle(.plain)
                Rule(inset: 34)
                Button { confirmReset = true } label: {
                    Line(symbol: "arrow.counterclockwise", symbolColor: look.red, title: "Reset sample data")
                }
                .buttonStyle(.plain)
            }
        }
    }

    func pretendDetail(_ p: Pretend) -> String {
        switch p {
        case .now: return "The real time, \(Clock.time(store.clock.real))"
        case .morning: return "7:40 AM, for Daybreak"
        case .evening: return "8:35 PM, for Wind-down"
        case .monday: return "7:40 AM on a Monday, for the week story and food check-in"
        }
    }
}

struct AboutPrototypeView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.look) var look
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: "About this prototype", subtitle: "\(Variant.current.appName) · \(Variant.current.pitch)")
                para("This is a tappable prototype so you can live with one way of using Life for a few days. Life A and Life B share the same parts and the same sample data, arranged differently.")
                para("Everything is sample data. It doesn't read or change your real Life app, your health records or any account. There is no server: your logs stay on this iPhone.")
                para("Speech runs on the iPhone when it supports that; otherwise Apple's speech service does the listening. The food parser is a small local library of about 55 foods, so it will miss things. When it does, it says so and lets you type.")
                para("Eden is scripted until you connect ChatGPT in Settings. Connected, it answers from the sample data with your ChatGPT plan, shows charts, and proposes changes you approve.")
                para("Estimates say they're estimates. Photo results are a fixed sample, not read from your photo.")
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .background(SheetBackground())
    }
    func para(_ t: String) -> some View {
        Text(t).font(typeScale.body).foregroundStyle(look.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
}
