import SwiftUI

struct EdenEntry: View {
    @Environment(\.colorScheme) private var scheme
    let diagnostics: DiagnosticQueue?
    @Environment(AppStore.self) private var store
    @AppStorage("eden.personal.started") private var started = false
    @State private var demo: AppStore?
    var body: some View {
        if store.unreadableDiary {
            ContentUnavailableView("Diary unavailable", systemImage: "lock", description: Text("Your saved diary is untouched. Unlock your phone and reopen Eden."))
        } else if !store.personal || started {
            ProtoRoot(diagnostics: diagnostics)
        } else if let demo {
            NavigationStack {
                ProtoRoot().environment(demo)
                    .toolbar { Button("Exit demo") { self.demo = nil } }
            }
        } else {
            let look = store.settings.look(system: scheme)
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        OrbView(state: .idle, size: 30, animated: false)
                        DetailHeader(title: "Eden", subtitle: "Start with what you want to improve. You can connect your data now or later.")
                        SettingGroup(title: "Optional connections") {
                            NavigationLink { PersonalHealthPage() } label: {
                                SettingRow(symbol: "heart", title: "Apple Health", value: store.healthSteps.lastRead == nil ? nil : "Refreshed")
                            }.buttonStyle(.plain)
                            NavigationLink { ChatGPTSettingsView() } label: {
                                SettingRow(symbol: "person", title: "ChatGPT", value: store.chat.connection.isConnected ? "Connected" : nil)
                            }.buttonStyle(.plain)
                            NavigationLink { ProviderPage() } label: {
                                SettingRow(symbol: "sparkles", title: "AI provider")
                            }.buttonStyle(.plain)
                        }
                        if let hours = store.healthNights[store.todayKey] {
                            Text("Last night · " + Metric.sleep.formatWithUnit(hours)).foregroundStyle(look.ink)
                        }
                        VStack(spacing: 8) {
                            NavigationLink("Start my diary") { DiaryInterview(started: $started) }
                                .buttonStyle(RelayButton(kind: .primary, full: true))
                            Button("Explore with sample data") {
                                demo = AppStore(usesLiveData: false, persists: false, settings: SettingsModel(defaults: UserDefaults(suiteName: "EdenDemo")!))
                            }.buttonStyle(RelayButton(kind: .ghost, full: true))
                        }
                        Text("Demo entries disappear when you leave the demo.").font(TypeScale.caption).foregroundStyle(look.mute)
                    }.padding(.horizontal, 20).padding(.vertical, 24)
                }.background(PageBackground().ignoresSafeArea())
            }
            .environment(\.look, look)
            .tint(look.accentInk)
            .preferredColorScheme(store.settings.preferredScheme)
        }
    }
}

private struct DiaryInterview: View {
    @Environment(AppStore.self) private var store
    @Binding var started: Bool
    @State private var focus: GoalTarget.Metric?
    @State private var amount = ""
    var body: some View {
        Form {
            Section("What would you like to work on?") {
                Button("Sleep") { focus = .sleep_h; amount = "" }
                Button("Protein") { focus = .protein_g; amount = "" }
                Button("Training") { focus = .workouts; amount = "" }
                Button("Hydration") { focus = .water_ml; amount = "" }
            }
            if let focus {
                let title = focus == .sleep_h ? "Sleep" : focus == .protein_g ? "Protein" : focus == .water_ml ? "Water" : "Workouts"
                let unit = focus == .sleep_h ? "h" : focus == .protein_g ? "g" : focus == .water_ml ? "mL" : "workouts"
                let period = focus == .workouts ? "week" : "day"
                Section("How much fits your routine?") {
                    if focus == .sleep_h, !store.healthNights.isEmpty {
                        let mean = store.healthNights.values.reduce(0,+) / Double(store.healthNights.count)
                        Text("Average across \(store.healthNights.count) recorded nights · " + Metric.sleep.formatWithUnit(mean))
                    }
                    TextField("\(unit) per \(period)", text: $amount).keyboardType(.decimalPad)
                    if let value = try? Double(amount, format: .number), value.isFinite, value > 0,
                       focus != .sleep_h || value <= 24, focus != .workouts || value.rounded() == value {
                        Button("Approve \(title) · \(amount) \(unit) per \(period)") {
                            let target = GoalTarget(value: value, unit: unit, period: focus == .workouts ? .week : .day, metric: focus)
                            store.care.goals.append(Goal(title: title, kind: .number, target: target, startsOn: store.todayKey, backing: focus.backing))
                            store.save()
                            started = true
                        }
                    }
                }
            }
            Button("Skip for now") { started = true }
        }.navigationTitle("Your first goal")
    }
}
