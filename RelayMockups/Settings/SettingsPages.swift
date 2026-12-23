import SwiftUI
import UIKit

// The pages Settings opens (docs/design/settings/settings.html, screens 4–9). Every row on the Settings page shows its
// current answer; these pages hold the controls.

/// A Settings row: glyph, title, the current answer on the right, chevron.
struct SettingRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var symbol: String
    var title: String
    var value: String? = nil
    var valueColor: Color? = nil
    var chevron = true
    var orb = false
    @Environment(\.look) private var look

    var body: some View {
        EdenAdaptiveRow(spacing: 12) {
            Group {
                if orb { OrbView(state: .idle, size: 18, animated: false) }
                else { Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(look.mute) }
            }
            .frame(width: 22)
            Text(title).font(typeScale.body).foregroundStyle(look.ink).lineLimit(textSize.isAccessibilitySize ? nil : 1)
            Spacer(minLength: 8)
            if let value {
                Text(value).font(typeScale.secondary.monospacedDigit()).foregroundStyle(valueColor ?? look.mute)
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(textSize.isAccessibilitySize ? 1 : 0.85)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
    }
}

/// A group of rows in one panel, hairline between them.
struct SettingGroup<Content: View>: View {
    var title: String?
    var detail: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { SectionHeader(title: title, detail: detail) }
            Panel(padding: 0) {
                Group(subviews: content) { rows in
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                            if i > 0 { Rule(inset: 34) }
                            row
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 2)
            }
        }
    }
}

/// Page shell used by every Settings page: back button from the stack, serif title, optional subtitle.
struct SettingsPage<Content: View>: View {
    var title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                DetailHeader(title: title, subtitle: subtitle).appear()
                content
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    /// Settings-page caption under a panel.
    func settingsCaption(_ look: Look) -> some View {
        font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Reminders (screen 5)

struct RemindersSettingsPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    private var timing: CheckInTiming { store.settings.checkInTiming }

    private func update(_ change: (inout CheckInTiming) -> Void) {
        var t = timing; change(&t); store.chat.perform(.checkInTiming(t))
    }
    private func time(_ key: WritableKeyPath<CheckInTiming, Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: timing[keyPath: key] / 60, minute: timing[keyPath: key] % 60, second: 0, of: store.now)! },
                set: { d in update { $0[keyPath: key] = Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d) } })
    }

    var body: some View {
        let s = store.settings
        SettingsPage(title: "Reminders", subtitle: "Nothing if you've opened \(AppIdentity.name) in the last 2 hours.") {
            Panel(padding: 14) { DayLine(events: events, quiet: (timing.quietStart, timing.quietEnd)) }
            HStack(spacing: 14) {
                legend(look.accentInk, "Eden"); legend(Domain.protein(look), "Supplements"); legend(look.amber, "Dose"); legend(Domain.sleep(look).opacity(0.6), "Quiet")
            }
            .padding(.horizontal, 4).padding(.top, -12)

            SettingGroup(title: nil) {
                HStack(spacing: 12) {
                    OrbView(state: .idle, size: 16, animated: false).frame(width: 22)
                    Text("Check-ins").font(typeScale.body).foregroundStyle(look.ink)
                    Spacer()
                    Toggle("Check-ins", isOn: Binding(get: { s.coachCheckIns },
                                                      set: { store.chat.perform(.reminderSettings(care: s.careReminders, coach: $0)) }))
                        .labelsHidden().tint(look.accent)
                }
                .padding(.vertical, 8)
                if s.coachCheckIns {
                    timeRow("Midday", enabled: \.middayEnabled, minute: \.midday)
                    timeRow("Evening", enabled: \.eveningEnabled, minute: \.evening)
                }
                HStack(spacing: 12) {
                    Image(systemName: "pills").font(.system(size: 15)).foregroundStyle(look.mute).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Supplements & dose").font(typeScale.body).foregroundStyle(look.ink)
                        Text("When they're not ticked by their time").font(typeScale.label).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Toggle("Supplements & dose", isOn: Binding(get: { s.careReminders },
                                                               set: { store.chat.perform(.reminderSettings(care: $0, coach: s.coachCheckIns)) }))
                        .labelsHidden().tint(look.accent)
                }
                .padding(.vertical, 8)
                HStack(spacing: 12) {
                    Image(systemName: "moon").font(.system(size: 15)).foregroundStyle(look.mute).frame(width: 22)
                    Text("Quiet").font(typeScale.body).foregroundStyle(look.ink).fixedSize()
                    Spacer(minLength: 4)
                    DatePicker("From", selection: time(\.quietStart), displayedComponents: .hourAndMinute).labelsHidden()
                    Text("–").foregroundStyle(look.mute)
                    DatePicker("To", selection: time(\.quietEnd), displayedComponents: .hourAndMinute).labelsHidden()
                }
                .padding(.vertical, 8)
            }
            if s.edenEnabled {
                SettingGroup(title: "Eden speaks up when", detail: "\(s.nudges.count) of \(NudgeKind.allCases.count)") {
                    ForEach(NudgeKind.allCases, id: \.self) { kind in
                        HStack(spacing: 12) {
                            Text(kind.title).font(typeScale.body).foregroundStyle(look.ink).lineLimit(2)
                            Spacer(minLength: 8)
                            Toggle(kind.title, isOn: Binding(get: { s.nudges.contains(kind) }, set: { on in
                                var kinds = s.nudges
                                if on { kinds.insert(kind) } else { kinds.remove(kind) }
                                store.chat.perform(.nudgeSettings(kinds))
                            })).labelsHidden().tint(look.accent)
                        }
                        .padding(.vertical, 8)
                    }
                }
                Text("At most 3 a day, 2 hours apart, never during a workout or quiet hours.").settingsCaption(look).padding(.top, -14)
            }
        }
    }

    private func timeRow(_ title: String, enabled: WritableKeyPath<CheckInTiming, Bool>, minute: WritableKeyPath<CheckInTiming, Int>) -> some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 22)
            Text(title).font(typeScale.body).foregroundStyle(timing[keyPath: enabled] ? look.ink : look.mute)
            Spacer()
            DatePicker(title, selection: time(minute), displayedComponents: .hourAndMinute).labelsHidden()
                .disabled(!timing[keyPath: enabled]).opacity(timing[keyPath: enabled] ? 1 : 0.4)
            Toggle(title, isOn: Binding(get: { timing[keyPath: enabled] }, set: { v in update { $0[keyPath: enabled] = v } }))
                .labelsHidden().tint(look.accent)
        }
        .padding(.vertical, 6)
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) { Circle().fill(color).frame(width: 8, height: 8); Text(text) }
            .font(typeScale.caption).foregroundStyle(look.mute)
    }

    /// What will speak up today: check-ins, supplements at their usual times, and a dose this week.
    private var events: [DayLine.Event] {
        var out: [DayLine.Event] = []
        let s = store.settings
        if s.coachCheckIns {
            if timing.middayEnabled { out.append(.init(minute: timing.midday, title: "Check-in", color: look.accentInk)) }
            if timing.eveningEnabled { out.append(.init(minute: timing.evening, title: "Check-in", color: look.accentInk)) }
        }
        if s.careReminders {
            let sc = store.supplementClock
            let groups = Dictionary(grouping: store.care.supplements) { sc.nudge($0, doses: store.care.doses, now: store.now) / 30 * 30 }
            for (minute, items) in groups.sorted(by: { $0.key < $1.key }).prefix(3) {
                let first = SupplementNames.short(items[0].name)
                out.append(.init(minute: minute, title: first + (items.count > 1 ? " +\(items.count - 1)" : ""), color: Domain.protein(look)))
            }
            if let plan = store.care.peptides.first,
               let next = MedicationLevels.nextDose(plan: plan, after: store.now.addingTimeInterval(-12 * 3600), doses: store.care.peptideDoses) {
                let c = Calendar.current
                out.append(.init(minute: c.component(.hour, from: next) * 60 + c.component(.minute, from: next),
                                 title: plan.product + " · " + Clock.format(next, "EEE"), color: look.amber))
            }
        }
        return out.sorted { $0.minute < $1.minute }
    }
}

/// One day from 6 AM to midnight with what speaks up and when it stays quiet. Labels alternate above and below.
struct DayLine: View {
    @EdenTypography private var fontScale
    struct Event: Identifiable { var id: String { "\(minute)\(title)" }; var minute: Int; var title: String; var color: Color }
    var events: [Event]
    var quiet: (Int, Int)
    @Environment(\.look) private var look

    private let start = 6 * 60, end = 24 * 60
    private func x(_ minute: Int, _ w: CGFloat) -> CGFloat {
        CGFloat(min(max(minute, start), end) - start) / CGFloat(end - start) * w
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, mid: CGFloat = 62
            ZStack(alignment: .topLeading) {
                // Quiet hours: evening part and the morning tail before quiet ends.
                let qs = quiet.0, qe = quiet.1
                if qs > start { quietBand(from: x(qs, w), to: w, y: mid) }
                if qe > start { quietBand(from: 0, to: x(qe, w), y: mid) }
                Capsule().fill(look.rule.opacity(2.5)).frame(width: w, height: 2).offset(y: mid - 1)
                ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                    let px = x(e.minute, w)
                    Circle().fill(e.color).frame(width: 11, height: 11)
                        .overlay(Circle().stroke(look.isGlass ? Color.white : Color.black, lineWidth: 2))
                        .offset(x: px - 5.5, y: mid - 5.5)
                    VStack(spacing: 1) {
                        Text(e.title).font(.system(size: 12 * fontScale, weight: .medium)).foregroundStyle(look.ink).lineLimit(1)
                        Text(Clock.time(Calendar.current.date(bySettingHour: e.minute / 60, minute: e.minute % 60, second: 0, of: .now)!))
                            .font(.system(size: 11 * fontScale).monospacedDigit()).foregroundStyle(look.mute)
                    }
                    .fixedSize()
                    .frame(width: 110)
                    .position(x: min(max(px, 55), w - 55), y: i.isMultiple(of: 2) ? mid - 32 : mid + 32)
                }
                ForEach([(6, "6 AM"), (12, "12 PM"), (18, "6 PM"), (24, "12 AM")], id: \.0) { h, label in
                    Text(label).font(.system(size: 10 * fontScale)).foregroundStyle(look.faint).fixedSize()
                        .position(x: min(max(x(h * 60, w), 16), w - 18), y: mid + 62)
                }
            }
        }
        .frame(height: 134)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(events.map { "\($0.title) at \(Clock.time(Calendar.current.date(bySettingHour: $0.minute / 60, minute: $0.minute % 60, second: 0, of: .now)!))" }.joined(separator: ", "))
    }

    private func quietBand(from a: CGFloat, to b: CGFloat, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 7).fill(Domain.sleep(look).opacity(0.16))
            .frame(width: max(0, b - a), height: 26).offset(x: a, y: y - 13)
    }
}

// MARK: Look (screen 9)

struct LookSettingsPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        @Bindable var settings = store.settings
        SettingsPage(title: "Theme & colour", subtitle: "Colour changes the orb, links and ticks. Data colours stay the same.") {
            Panel(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    if store.usesLiveData || Variant.current == .c { LBGlanceStrip() }
                    HStack(spacing: 10) {
                        OrbView(state: .idle, size: 26, animated: true)
                        Text(LTBrief(store, day: store.todayKey).verdict ?? "Good morning")
                            .font(typeScale.secondary).foregroundStyle(look.mute)
                    }
                }
            }
            Picker("Appearance", selection: $settings.appearance) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Colour", detail: settings.accent.title)
                Panel(padding: 14) {
                    HStack(spacing: 0) {
                        ForEach(Accent.allCases, id: \.self) { a in
                            Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { settings.accent = a } } label: {
                                ZStack {
                                    if a == settings.accent { Circle().strokeBorder(look.ink, lineWidth: 1.5).frame(width: 44, height: 44) }
                                    OrbView(state: .idle, size: 32, animated: a == settings.accent)
                                        .environment(\.look, Look(material: look.material, accentKind: a))
                                }
                                .frame(maxWidth: .infinity).frame(height: 48)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(a.title)
                            .accessibilityAddTraits(a == settings.accent ? .isSelected : [])
                        }
                    }
                }
            }
        }
    }
}

// MARK: Training (screen 8)

struct TrainingSettingsPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        let routines = store.training.routines
        SettingsPage(title: "Training", subtitle: routines.isEmpty ? nil : routines.map(\.name).joined(separator: " · ")) {
            SettingGroup(title: nil) {
                SettingRow(symbol: "target", title: "Sessions a week", value: "\(PlanTargets.sessionsPerWeek)", chevron: false)
                SettingRow(symbol: "timer", title: "Default rest", value: "2:00 · 3:00 heavy · 1:30 small", chevron: false)
            }
            Text("Set a different rest for any exercise from the Rest button under its name during a workout.").settingsCaption(look)

            SettingGroup(title: "Next Set") {
                SettingRow(symbol: "arrow.up.right", title: "Add weight", value: "When every set hits the top", chevron: false)
                SettingRow(symbol: "plus.forwardslash.minus", title: "Step up by", value: store.weightUnit == .kg ? "2.5 kg upper · 5 kg lower" : "5 lb upper · 10 lb lower", chevron: false)
                SettingRow(symbol: "heart.text.square", title: "Recovery under 34%", value: "Repeat last weight", chevron: false)
            }
            Text("Next Set never lowers the weight on its own. Records are counted from every workout you've logged.").settingsCaption(look)
        }
    }
}

// MARK: Auto-save

struct AutoSaveSettingsPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        @Bindable var settings = store.settings
        SettingsPage(title: "Saving", subtitle: "How long a log waits before it saves on its own") {
            Panel(padding: 16) {
                Toggle(isOn: $settings.autoSave) {
                    Text("Save trusted meals on their own").font(typeScale.body).foregroundStyle(look.ink)
                }
                .tint(look.accent)
            }
            if settings.autoSave {
            Panel(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        CountdownRing(remaining: 1, label: "\(settings.countdown)", size: 30)
                        Text(settings.countdown == 0 ? "Trusted meals save right away" : "Saving in \(settings.countdown)…")
                            .font(typeScale.body).foregroundStyle(look.ink)
                        Spacer()
                    }
                    Slider(value: Binding(get: { Double(settings.countdown) }, set: { settings.countdown = Int($0.rounded()) }),
                           in: 0...10, step: 1) { Text("Countdown") }
                        .tint(look.accent)
                }
            }
            }
            Text(settings.autoSave
                 ? "A meal saves on its own after you've approved it \(FoodModel.trustThreshold) times. Photo estimates and target changes always ask first."
                 : "Every log waits for you to tap Save.")
                .settingsCaption(look)
        }
    }
}

// MARK: Widgets help

struct WidgetsHelpPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.look) private var look
    var body: some View {
        SettingsPage(title: "Widgets", subtitle: "Eleven on the Home Screen, five on the Lock Screen, three controls") {
            SettingGroup(title: "Home Screen") {
                step("1", "Touch and hold an empty spot on the Home Screen, then tap Edit → Add Widget.")
                step("2", "Search for \(AppIdentity.name). Now changes itself through the day; the others each show one thing.")
                step("3", "Stack a few on top of each other and \(AppIdentity.name) tells iOS which one matters right now.")
            }
            SettingGroup(title: "Lock Screen") {
                step("1", "Touch and hold the Lock Screen, tap Customize, then the space under the clock.")
                step("2", "Pick Recovery, Protein, Next up, Steps or Next dose.")
            }
            SettingGroup(title: "Control Center") {
                step("1", "Swipe down from the top right, tap +, then Add a Control.")
                step("2", "Talk to Eden, Tick supplements or Log usual meal.")
            }
        }
    }
    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(n).font(.system(size: 13 * fontScale, weight: .semibold).monospacedDigit()).foregroundStyle(look.accentInk).frame(width: 22)
            Text(text).font(typeScale.secondary).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }
}

// MARK: You (screen 7)

struct ProfileSettingsPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    let live: LiveStore
    @Environment(AppStore.self) private var store
    @State private var savingUnits = false
    @State private var unitsError: String?
    @Environment(\.look) private var look
    @State private var editingName = false
    @State private var name = ""
    @State private var confirmSignOut = false

    var body: some View {
        SettingsPage(title: (live.me?.name).flatMap { $0.isEmpty ? nil : $0 } ?? "You", subtitle: live.me?.email) {
            SettingGroup(title: nil) {
                Button { name = live.me?.name ?? ""; editingName = true } label: {
                    SettingRow(symbol: "person", title: "Name", value: live.me?.name ?? "Add")
                }.buttonStyle(.plain)
                HStack {
                    Label("Units", systemImage: "scalemass")
                    Spacer()
                    Picker("Units", selection: Binding(get: { store.weightUnit }, set: { unit in
                        savingUnits = true; unitsError = nil
                        Task {
                            defer { savingUnits = false }
                            do {
                                try await live.updateUnits(unit)
                                store.settings.weightUnit = unit
                                store.training.setInputs = [:]
                            } catch { unitsError = "Couldn't save units. Try again." }
                        }
                    })) {
                        ForEach(WeightUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                    }.pickerStyle(.segmented).frame(width: 140)
                        .disabled(savingUnits || live.me?.canEdit == false)
                }.padding(.vertical, 10)
                if let unitsError { Text(unitsError).font(typeScale.caption).foregroundStyle(look.amber) }
                NavigationLink { StartingWeightSettingsPage() } label: {
                    SettingRow(symbol: "scalemass", title: "Starting weight", value: store.body.startingWeighIn.map {
                        "\(store.weightUnit.show($0.weight)) · \(Fmt.short($0.time))"
                    } ?? "Add")
                }
                .buttonStyle(.plain)
                .disabled(live.me?.canEdit == false)
                SettingRow(symbol: "globe", title: "Days count in", value: PersonZone.cityName, chevron: false)
            }
            Text("Your time zone follows this iPhone.").settingsCaption(look).padding(.top, -14)
            AccountSettings(live: live, showsHeader: false)
            Button { confirmSignOut = true } label: {
                Text("Sign out").font(typeScale.body).foregroundStyle(look.accentInk).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
        }
        .alert("Your name", isPresented: $editingName) {
            TextField("Name", text: $name)
            Button("Save") { Task { await live.updateName(name) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Eden uses it when it talks to you.") }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await live.signOut() } }
        } message: { Text("Your records stay in your account. This iPhone forgets the sign-in.") }
    }
}

private struct StartingWeightSettingsPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var date = Date.now
    @State private var error: String?

    var body: some View {
        SettingsPage(title: "Starting weight", subtitle: nil) {
            SettingGroup(title: nil) {
                TextField("Weight in \(store.weightUnit.symbol)", text: $weight)
                    .keyboardType(.decimalPad)
                    .padding(.vertical, 10)
                DatePicker("Date", selection: $date, in: ...store.now, displayedComponents: .date)
                    .padding(.vertical, 10)
            }
            .environment(\.timeZone, store.clock.calendar.timeZone)
            Button("Save") { save() }
                .buttonStyle(.plain)
                .foregroundStyle(look.accentInk)
                .disabled(weight.isEmpty)
            if let error { Text(error).settingsCaption(look) }
        }
        .onAppear {
            if let entry = store.body.startingWeighIn {
                weight = store.weightUnit.number(entry.weight)
                date = entry.time
            } else {
                date = store.now
            }
        }
    }

    private func save() {
        if let entry = store.body.startingWeighIn,
           store.clock.calendar.isDate(entry.time, inSameDayAs: date),
           weight == store.weightUnit.number(entry.weight) {
            dismiss()
            return
        }
        guard let pounds = store.weightUnit.parse(weight) else {
            error = "Enter a weight in \(store.weightUnit.symbol)."
            return
        }
        do {
            _ = try store.chat.registry.perform(.startingWeight(pounds, date: date), source: .you)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: Apple Health page

struct HealthSettingsPage: View {
    var body: some View {
        SettingsPage(title: "Apple Health", subtitle: "Read only, and only what you allow") { AppleHealthSettings() }
    }
}

struct WhoopSettingsPage: View {
    let live: LiveStore
    var body: some View {
        SettingsPage(title: "WHOOP", subtitle: nil) { ConnectionsSettings(live: live) }
    }
}
