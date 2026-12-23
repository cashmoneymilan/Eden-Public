import SwiftUI
import Charts

struct PeptideSection: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var setup = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Medications & peptides")
            Panel(padding: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    if store.care.peptides.isEmpty {
                        Text("Track a weekly peptide: dose, injection site and vial.").font(TypeScale.label).foregroundStyle(look.faint)
                        Button("Add a peptide") { setup = true }.buttonStyle(RelayButton(kind: .secondary))
                    } else {
                        ForEach(Array(store.care.peptides.enumerated()), id: \.element.id) { index, plan in
                            if index > 0 { Rule() }
                            PeptidePlanRow(plan: plan)
                        }
                        Button("Add another peptide") { setup = true }
                            .font(TypeScale.label).foregroundStyle(look.accentInk).buttonStyle(.plain)
                    }
                }
            }
            ForEach(store.care.peptides) { plan in
                if let drug = MedicationLevels.drug(for: plan.product) {
                    let doses = MedicationLevels.eligibleDoses(store.care.peptideDoses, drug: drug)
                        .filter { $0.time <= store.clock.now }
                    if !doses.isEmpty {
                        MedicationLevelCard(plan: plan, drug: drug, doses: doses, allDoses: store.care.peptideDoses, now: store.clock.now)
                    }
                }
            }
        }
        .sheet(isPresented: $setup) { PeptideSetupSheet().presentationDetents([.large]) }
    }
}

private struct MedicationLevelCard: View {
    var plan: PeptidePlan
    var drug: MedicationLevels.Drug
    var doses: [PeptideDose]
    var allDoses: [PeptideDose]
    var now: Date
    @Environment(\.look) private var look

    var body: some View {
        let start = now.addingTimeInterval(-28 * 86400)
        let end = now.addingTimeInterval(7 * 86400)
        let history = MedicationLevels.curve(doses: doses, drug: drug, from: start, to: now)
        let future = MedicationLevels.curve(doses: doses, drug: drug, from: now, to: end)
        Panel(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Estimated level").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Text("\(plan.product) · mg (estimated)").font(TypeScale.label).foregroundStyle(look.mute)
                Chart {
                    ForEach(history.indices, id: \.self) { i in
                        AreaMark(x: .value("Date", history[i].0), y: .value("mg (estimated)", history[i].1))
                            .foregroundStyle(look.ink.opacity(0.06))
                        LineMark(x: .value("Date", history[i].0), y: .value("mg (estimated)", history[i].1), series: .value("Period", "Logged"))
                            .foregroundStyle(look.ink).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    ForEach(future.indices, id: \.self) { i in
                        LineMark(x: .value("Date", future[i].0), y: .value("mg (estimated)", future[i].1), series: .value("Period", "Future"))
                            .foregroundStyle(look.mute).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    ForEach(doses.filter { $0.time >= start }) { dose in
                        PointMark(x: .value("Logged dose", dose.time), y: .value("mg (estimated)", MedicationLevels.level(at: dose.time, doses: doses, drug: drug)))
                            .symbolSize(14).foregroundStyle(look.ink)
                    }
                }
                .chartXScale(domain: start...end)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 10)).foregroundStyle(look.faint)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(look.rule)
                        AxisValueLabel().font(.system(size: 10)).foregroundStyle(look.faint)
                    }
                }
                .frame(height: 150)
                Text("Dashed: next 7 days with no further doses. Points: logged doses.")
                    .font(TypeScale.caption).foregroundStyle(look.faint)
                if let countdown = MedicationLevels.countdown(plan: plan, after: now, doses: allDoses) {
                    Text(countdown).font(TypeScale.label).foregroundStyle(look.mute)
                }
                if allDoses.contains(where: { MedicationLevels.drug(for: $0.product) == drug && $0.unit.lowercased() != "mg" && $0.time <= now }) {
                    Text("Only doses logged in mg are included.").font(TypeScale.caption).foregroundStyle(look.mute)
                }
                Text("An estimate from published half-lives and the doses you logged, not a measurement.")
                    .font(TypeScale.caption).foregroundStyle(look.mute)
            }
        }
    }
}

private struct PeptidePlanRow: View {
    var plan: PeptidePlan
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var log = false
    @State private var mix = false
    @State private var edit = false
    private var today: DayKey { PeptideSchedule.day(store.clock.now) }
    private var due: DayKey? { PeptideSchedule.nextDue(plan, doses: store.care.peptideDoses, today: today) }
    private var taken: PeptideDose? { PeptideSchedule.taken(plan, doses: store.care.peptideDoses(on: today), on: today) }
    private var status: String {
        if let taken { return "Taken \(PeptideSchedule.format(taken.time, "h:mm a"))" + (taken.site.map { " · " + $0 } ?? "") }
        if let due, due < today, let date = PeptideSchedule.date(due) { return "Due since " + PeptideSchedule.format(date, "EEE") }
        if due == today { return plan.timing.lowercased() == "evening" ? "Due tonight" : "Due today" }
        return due.flatMap(PeptideSchedule.date).map { "Next: " + PeptideSchedule.format($0, "EEE, MMM d") } ?? "Set a schedule"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "syringe").foregroundStyle(look.ink).frame(width: 32, height: 32).background(look.raise, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.product).font(TypeScale.body).foregroundStyle(look.ink)
                    Text("\(FoodDef.fmt(plan.doseMg)) \(plan.unit) · \(dayNames) · \(plan.timing)").font(TypeScale.label).foregroundStyle(look.mute)
                }
                Spacer(minLength: 0)
            }
            if let countdown = MedicationLevels.countdown(plan: plan, after: store.clock.now, doses: store.care.peptideDoses) {
                Text(countdown).font(TypeScale.label).foregroundStyle(look.mute)
            }
            if taken != nil || MedicationLevels.countdown(plan: plan, after: store.clock.now, doses: store.care.peptideDoses) == nil {
                Text(status).font(TypeScale.label).foregroundStyle(look.mute)
            }
            if taken == nil, let due, due <= today {
                Button("Log dose") { log = true }.buttonStyle(RelayButton(kind: .primary, full: true))
            }
            if !store.settings.doseCalculator {
                Text(plan.remainingDoses(in: store.care.peptideDoses).map { "\($0) doses left" } ?? "Set doses left in Edit")
                    .font(TypeScale.label).foregroundStyle(look.mute)
            } else if let vial = store.care.activeVial(plan.product) {
                let left = PeptideMath.dosesLeft(vial, doses: store.care.peptideDoses, doseMg: plan.doseMg)
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vial: \(FoodDef.fmt(vial.strengthMg)) mg in \(FoodDef.fmt(vial.waterML)) mL · \(left) \(left == 1 ? "dose" : "doses") left")
                            .foregroundStyle(left <= 1 ? look.amber : look.mute)
                        if left <= 1 { Text("Mix a new vial soon").foregroundStyle(look.amber) }
                    }
                    Spacer()
                    Button("New vial") { mix = true }.foregroundStyle(look.accentInk).buttonStyle(.plain)
                        .accessibilityLabel("Mixed a new vial")
                }.font(TypeScale.label)
            } else {
                HStack {
                    Text("No vial tracked").foregroundStyle(look.mute)
                    Spacer()
                    Button("Add vial") { mix = true }.foregroundStyle(look.accentInk).buttonStyle(.plain)
                }.font(TypeScale.label)
            }
            HStack {
                NavigationLink("History") { PeptideHistoryPage(product: plan.product) }
                Spacer()
                Button("Edit") { edit = true }
            }.font(TypeScale.label).foregroundStyle(look.accentInk)
        }
        .sheet(isPresented: $log) { PeptideLogSheet(plan: plan).presentationDetents([.large]) }
        .sheet(isPresented: $mix) { PeptideMixSheet(product: plan.product, lastVial: store.care.vials.filter { $0.product == plan.product }.max { $0.mixedOn < $1.mixedOn }).presentationDetents([.large]) }
        .sheet(isPresented: $edit) { PeptideSetupSheet(plan: plan).presentationDetents([.large]) }
    }
    private var dayNames: String {
        let names = ["Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays"]
        return plan.weekdays.count == 7 ? "Daily" : plan.weekdays.filter { (1...7).contains($0) }.map { names[$0 - 1] }.joined(separator: ", ")
    }
}

struct PeptideLogSheet: View {
    var plan: PeptidePlan
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var amount: String
    @State private var site = ""
    @State private var unit: String
    @State private var notes = ""
    @State private var error: String?
    init(plan: PeptidePlan) { self.plan = plan; _amount = State(initialValue: FoodDef.fmt(plan.doseMg)); _unit = State(initialValue: plan.unit) }
    private var mg: Double? { PeptideInput.positive(amount) }
    private var vial: PeptideVial? { store.care.activeVial(plan.product) }
    private var suggested: String { PeptideSites.next(after: store.care.peptideDoses) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Log \(plan.product)").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                HStack {
                    TextField("0", text: $amount).keyboardType(.decimalPad).accessibilityLabel("Amount in \(unit)")
                        .fixedSize()
                    if store.settings.doseCalculator {
                        Text("mg").foregroundStyle(look.mute)
                    } else {
                        Picker("Unit", selection: $unit) {
                            ForEach(PeptideUnits.all, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Spacer()
                }.font(TypeScale.number).foregroundStyle(look.ink)
                if store.settings.doseCalculator, let vial, let mg, let draw = PeptideMath.drawML(mg, vial) {
                    Text(String(format: "Draw %.2f mL · %.0f units (U-100)", draw, PeptideMath.syringeUnits(draw)))
                        .font(TypeScale.body).foregroundStyle(look.ink)
                } else if store.settings.doseCalculator && vial == nil {
                    Text("Add your vial to see how much to draw").font(TypeScale.label).foregroundStyle(look.mute)
                }
                Text("Site").font(TypeScale.label).foregroundStyle(look.mute)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(PeptideSites.all, id: \.self) { choice in
                        VStack(spacing: 4) {
                            Button { site = choice } label: {
                                Text(choice).font(TypeScale.label).frame(maxWidth: .infinity).padding(12)
                                    .foregroundStyle(site == choice ? look.onAccent : look.ink)
                                    .background(site == choice ? look.accent : .clear, in: Capsule())
                                    .overlay(Capsule().strokeBorder(site == choice ? .clear : look.faint))
                            }.buttonStyle(.plain).accessibilityAddTraits(site == choice ? .isSelected : [])
                        }
                    }
                }
                Text(["Suggested: \(suggested)", store.care.peptideDoses.filter({ $0.site != nil }).max(by: { $0.time < $1.time })
                        .flatMap { last in last.site.map { "last: \($0), \(PeptideSchedule.format(last.time, "MMM d"))" } }]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(TypeScale.caption).foregroundStyle(look.mute)
                if store.settings.doseCalculator, let vial, let mg, let date = PeptideSchedule.date(vial.mixedOn) {
                    let draft = PeptideDose(product: plan.product, amountMg: mg, vialID: vial.id, day: store.todayKey, time: store.clock.now)
                    let left = PeptideMath.dosesLeft(vial, doses: store.care.peptideDoses + [draft], doseMg: plan.doseMg)
                    Text("From the vial mixed \(PeptideSchedule.format(date, "MMM d")) · \(left) doses left after this")
                        .font(TypeScale.caption).foregroundStyle(look.mute)
                }
                if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
                if !store.settings.doseCalculator {
                    TextField("Notes", text: $notes, axis: .vertical).font(TypeScale.body)
                }
                Button("Log dose") {
                    do {
                        _ = try store.performPeptide(.logPeptide(product: plan.product, amountMg: mg, site: site, unit: store.settings.doseCalculator ? nil : unit, notes: notes.isEmpty ? nil : notes))
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.buttonStyle(RelayButton(kind: .primary, full: true)).disabled(mg == nil || site.isEmpty)
                Button("Cancel") { dismiss() }.buttonStyle(RelayButton(kind: .ghost, full: true))
            }.padding(24)
        }.background(look.bg).onAppear { if site.isEmpty { site = suggested } }
    }
}

struct PeptideSetupSheet: View {
    var plan: PeptidePlan? = nil
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView { PeptideSetupForm(plan: plan, close: { dismiss() }).padding(24) }.background(look.bg)
    }
}

struct PeptideSetupForm: View {
    var close: () -> Void
    var plan: PeptidePlan?
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var name: String
    @State private var amount: String
    @State private var days: Set<Int>
    @State private var timing: String
    @State private var unit: String
    @State private var dosesLeft = ""
    @State private var notes: String
    @State private var strength = ""
    @State private var water = ""
    @State private var before = "0"
    @State private var error: String?
    @State private var removing = false
    /// Fields Save found empty, shown in amber so the gap is obvious even when it's scrolled out of view.
    @State private var missing: Set<String> = []
    init(plan: PeptidePlan? = nil, close: @escaping () -> Void = {}) {
        self.plan = plan
        self.close = close
        _name = State(initialValue: plan?.product ?? "")
        _amount = State(initialValue: plan.map { FoodDef.fmt($0.doseMg) } ?? "")
        _days = State(initialValue: Set(plan?.weekdays ?? []))
        _timing = State(initialValue: plan?.timing.lowercased() ?? "evening")
        _unit = State(initialValue: plan?.unit ?? "mg")
        _notes = State(initialValue: plan?.notes ?? "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(plan == nil ? "Add a peptide" : "Edit \(name)").font(TypeScale.sheetTitle)
            VStack(alignment: .leading, spacing: 8) {
                Text("Name").font(TypeScale.label).foregroundStyle(missing.contains("name") ? look.amber : look.mute)
                // A grey example, not a value: an empty name used to look filled in ("Retatrutide") and Save refused.
                TextField("e.g. Semaglutide, BPC-157, vitamin B12 shot", text: $name).disabled(plan != nil)
                    .onChange(of: name) { _, _ in missing.remove("name") }
            }
            PeptideNumberField(title: store.settings.doseCalculator ? "Dose mg" : "Amount", text: $amount, flagged: missing.contains("dose"))
                .onChange(of: amount) { _, _ in missing.remove("dose") }
            if !store.settings.doseCalculator {
                Picker("Unit", selection: $unit) {
                    ForEach(PeptideUnits.all, id: \.self) { Text($0).tag($0) }
                }
                PeptideNumberField(title: "Doses left in this pen or vial", text: $dosesLeft, integer: true)
                TextField("Notes", text: $notes, axis: .vertical)
            }
            Text("Days").font(TypeScale.label).foregroundStyle(missing.contains("days") ? look.amber : look.mute)
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { day in
                    Button { if days.contains(day) { days.remove(day) } else { days.insert(day) } } label: {
                        Text(["M", "T", "W", "T", "F", "S", "S"][day - 1]).font(TypeScale.label)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(days.contains(day) ? look.onAccent : look.ink)
                            .background(days.contains(day) ? look.accent : .clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(days.contains(day) ? .clear : look.faint))
                    }.buttonStyle(.plain)
                        .accessibilityLabel(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][day - 1])
                        .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
                }
            }
            Picker("Time of day", selection: $timing) {
                Text("Morning").tag("morning"); Text("Afternoon").tag("afternoon"); Text("Evening").tag("evening")
            }.pickerStyle(.segmented)
            if store.settings.doseCalculator && plan == nil {
                Rule()
                Text("Vial · optional").font(TypeScale.label).foregroundStyle(look.mute)
                PeptideNumberField(title: "Vial strength mg", text: $strength)
                PeptideNumberField(title: "Water mL", text: $water)
                PeptideNumberField(title: "Doses already used from this vial", text: $before, integer: true)
            }
            if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
            if !store.settings.doseCalculator {
                Text("Life keeps a log and reminds you. It doesn't calculate or recommend doses.")
                    .font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Button(plan == nil ? "Save peptide" : "Save") { save() }.buttonStyle(RelayButton(kind: .primary, full: true))
            Button("Cancel") { close() }.buttonStyle(RelayButton(kind: .ghost, full: true))
            if plan != nil {
                Button("Remove peptide") { removing = true }.buttonStyle(RelayButton(kind: .ghost, destructive: true))
            }
        }.font(TypeScale.body).foregroundStyle(look.ink)
        .onAppear {
            if dosesLeft.isEmpty, let left = plan?.remainingDoses(in: store.care.peptideDoses) { dosesLeft = String(left) }
        }
        .confirmationDialog("Remove \(name) from your plan?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove peptide", role: .destructive) {
                do { _ = try store.performPeptide(.peptidePlan(.init(action: .remove, product: name))); close() }
                catch { self.error = error.localizedDescription }
            }
        }
    }
    private func save() {
        var gaps: [(key: String, words: String)] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { gaps.append(("name", "the peptide's name (type it at the top)")) }
        if PeptideInput.positive(amount) == nil { gaps.append(("dose", "your amount")) }
        if days.isEmpty { gaps.append(("days", "at least one day")) }
        missing = Set(gaps.map(\.key))
        guard gaps.isEmpty, let dose = PeptideInput.positive(amount) else {
            error = "Still needed: " + gaps.map(\.words).joined(separator: ", ") + "."; return
        }
        let hasVial = store.settings.doseCalculator && plan == nil && (!strength.isEmpty || !water.isEmpty || before != "0")
        let vialStrength = PeptideInput.positive(strength), vialWater = PeptideInput.positive(water), used = PeptideInput.nonnegativeInteger(before)
        if hasVial && (vialStrength == nil || vialWater == nil || used == nil) {
            error = "Fill in both vial amounts and a whole number of doses already used."; return
        }
        if let vialStrength, let vialWater, !(vialStrength / vialWater).isFinite || vialStrength / vialWater <= 0 {
            error = "Check the vial amounts."; return
        }
        let left = Int(dosesLeft)
        if !store.settings.doseCalculator && !dosesLeft.isEmpty && (left == nil || left! < 0) {
            error = "Enter a whole number of doses left, zero or more."; return
        }
        do {
            let change = PeptidePlanChange(action: plan == nil ? .add : .change, product: name, doseMg: dose, weekdays: days.sorted(), timing: timing, unit: store.settings.doseCalculator ? nil : unit,
                                           dosesLeft: store.settings.doseCalculator ? nil : left, notes: notes)
            _ = try store.performPeptide(.peptidePlan(change))
            if hasVial, let vialStrength, let vialWater, let used {
                _ = try store.performPeptide(.mixVial(product: name, strengthMg: vialStrength, waterML: vialWater, dosesBefore: used))
            }
            close()
        } catch { self.error = error.localizedDescription }
    }
}

struct PeptideMixSheet: View {
    var product: String
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var strength: String
    @State private var water: String
    @State private var before = "0"
    @State private var error: String?
    init(product: String, lastVial: PeptideVial?) {
        self.product = product
        _strength = State(initialValue: lastVial.map { FoodDef.fmt($0.strengthMg) } ?? "")
        _water = State(initialValue: lastVial.map { FoodDef.fmt($0.waterML) } ?? "")
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Mixed a new vial").font(TypeScale.sheetTitle)
                Text(product).font(TypeScale.label).foregroundStyle(look.mute)
                PeptideNumberField(title: "Strength mg", text: $strength)
                PeptideNumberField(title: "Water mL", text: $water)
                PeptideNumberField(title: "Doses already used", text: $before, integer: true)
                if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
                Button("Save vial") {
                    guard let strength = PeptideInput.positive(strength), let water = PeptideInput.positive(water), let used = PeptideInput.nonnegativeInteger(before) else {
                        error = "Enter both vial amounts and a whole number of doses already used."; return
                    }
                    do { _ = try store.performPeptide(.mixVial(product: product, strengthMg: strength, waterML: water, dosesBefore: used)); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.buttonStyle(RelayButton(kind: .primary, full: true))
                Button("Cancel") { dismiss() }.buttonStyle(RelayButton(kind: .ghost, full: true))
            }.font(TypeScale.body).foregroundStyle(look.ink).padding(24)
        }.background(look.bg)
    }
}

struct PeptideHistoryPage: View {
    var product: String
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var deleting: UUID?
    @State private var error: String?
    var body: some View {
        List {
            ForEach(store.care.peptideDoses.filter { $0.product == product }.sorted { $0.time > $1.time }) { dose in
                Text(history(dose)).font(TypeScale.label).foregroundStyle(look.ink)
                    .listRowBackground(look.raise)
                    .swipeActions { Button("Delete", role: .destructive) { deleting = dose.id } }
            }
            if let error { Text(error).foregroundStyle(look.amber) }
        }.scrollContentBackground(.hidden).background(look.bg).navigationTitle("\(product) history")
            .confirmationDialog("Remove this injection?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete injection", role: .destructive) {
                    guard let id = deleting else { return }
                    do { _ = try store.performPeptide(.removePeptideDose(id)) }
                    catch { self.error = error.localizedDescription }
                    deleting = nil
                }
            }
    }
    private func history(_ dose: PeptideDose) -> String {
        var parts = [PeptideSchedule.format(dose.time, "EEE, MMM d"), PeptideSchedule.format(dose.time, "h:mm a"), "\(FoodDef.fmt(dose.amountMg)) \(dose.unit)"]
        if let site = dose.site { parts.append(site) }
        if store.settings.doseCalculator, let draw = dose.drawML { parts.append(String(format: "%.2f mL", draw)) }
        if let notes = dose.notes, !notes.isEmpty { parts.append(notes) }
        return parts.joined(separator: " · ")
    }
}

struct PeptideNumberField: View {
    var title: String
    @Binding var text: String
    var integer = false
    var flagged = false
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(TypeScale.label).foregroundStyle(flagged ? look.amber : look.mute)
            TextField(title, text: $text).keyboardType(integer ? .numberPad : .decimalPad)
                .font(TypeScale.body).foregroundStyle(look.ink).accessibilityLabel(title)
            Rule()
        }
    }
}

private enum PeptideInput {
    static func positive(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite, value > 0 else { return nil }
        return value
    }
    static func nonnegativeInteger(_ text: String) -> Double? {
        guard let value = Double(text), value.isFinite, value >= 0, value.rounded() == value else { return nil }
        return value
    }
}

private extension AppStore {
    @discardableResult func performPeptide(_ action: AppAction) throws -> ActionRegistry.Applied {
        let applied = try chat.registry.perform(action)
        capture.showToast(Toast(title: applied.summary, undo: applied.undo))
        return applied
    }
}
