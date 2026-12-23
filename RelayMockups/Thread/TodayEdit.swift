import SwiftUI

// Edit Today (today-customize.html 1–3): what's on Today in order, per moment, with − and ≡; Add to Today (every
// number, chart and list Life has, searchable, or "Describe a card" for Coach); a card's setup with a live preview.

struct TodayEditSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var layout: TodayLayout
    /// Sends a card description to Coach (closes these sheets first).
    var describe: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(LNRecipeStore.self) private var pins
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var moment: TodayMoment = .day
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("When", selection: $moment) {
                        ForEach(TodayMoment.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } footer: {
                    Text(moment == .day ? "Until \(Clock.time(store.today(minutes: layout.state.eveningStart))), then the Evening list."
                                        : "From \(Clock.time(store.today(minutes: layout.state.eveningStart))) until midnight.")
                }
                Section {
                    let hidden = Set(layout.state.hidden[store.todayKey] ?? [])
                    ForEach(layout.state.order(moment), id: \.self) { id in
                        if let card = layout.state.card(id) { row(card, hiddenToday: hidden.contains(id)) }
                    }
                    .onMove { layout.move(moment, from: $0, to: $1) }
                    .onDelete { offsets in
                        let ids = offsets.map { layout.state.order(moment)[$0] }
                        for id in ids { remove(id) }
                    }
                    NavigationLink {
                        TodayAddView(layout: layout, moment: moment, describe: { text in dismiss(); describe(text) })
                    } label: {
                        Label("Add to Today", systemImage: "plus.circle.fill").foregroundStyle(look.accentInk)
                    }
                } footer: {
                    Text("Removing a card takes it off every day. Hide on Today is for today only.")
                }
                Section {
                    DatePicker("Evening starts", selection: Binding(
                        get: { store.today(minutes: layout.state.eveningStart) },
                        set: { d in
                            let c = store.clock.calendar
                            layout.setEveningStart(c.component(.hour, from: d) * 60 + c.component(.minute, from: d))
                        }), displayedComponents: .hourAndMinute)
                    Toggle(isOn: Binding(get: { layout.state.coachSuggests }, set: { layout.setCoachSuggests($0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Eden suggests changes")
                            Text("Always asks first").font(typeScale.caption).foregroundStyle(look.mute)
                        }
                    }
                    .tint(look.accent)
                }
                Section {
                    Button("Reset to Life's layout") { confirmReset = true }.foregroundStyle(look.accentInk)
                        .frame(maxWidth: .infinity)
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(PageBackground())
            .navigationTitle("Edit Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold).tint(look.accentInk) }
            }
            .confirmationDialog("Put Today back to Life's layout?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset") {
                    let before = layout.state
                    layout.reset()
                    store.capture.showToast(Toast(title: "Today reset", detail: nil, undo: { [layout] in layout.restore(before) }))
                }
            } message: {
                Text("Your pins and added cards stay, at the end of each list.")
            }
        }
    }

    func row(_ card: TodayCard, hiddenToday: Bool) -> some View {
        let info = TodayCatalog.items(store).first { $0.id == card.id }
        return HStack(spacing: 12) {
            Image(systemName: TodayEditSheet.symbol(card, info)).font(.system(size: 14)).foregroundStyle(look.accentInk)
                .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(look.accentSoft))
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title).foregroundStyle(look.ink).lineLimit(1)
                Text(detail(card, info, hiddenToday)).font(typeScale.caption).foregroundStyle(look.mute).lineLimit(1)
            }
        }
    }

    func detail(_ card: TodayCard, _ info: TodayCatalogItem?, _ hidden: Bool) -> String {
        var parts: [String] = []
        if hidden { parts.append("Hidden today") }
        switch card.kind {
        case .pin: parts.append("Pinned from Eden")
        case .metric(_, let style, let days):
            parts.append(style == .number ? "Number" : "\(style.title) · \(days) days")
            if card.onlyWhenUnusual { parts.append("only when unusual") }
        default: if let d = info?.detail { parts.append(d) }
        }
        return parts.joined(separator: " · ")
    }

    static func symbol(_ card: TodayCard, _ info: TodayCatalogItem?) -> String {
        if case .pin = card.kind { return "pin" }
        if let m = card.metric { return m.symbol }
        return info?.symbol ?? "square.grid.2x2"
    }

    func remove(_ id: String) {
        guard let card = layout.state.card(id) else { return }
        if case .pin(let name) = card.kind {
            pins.apply(.remove(name), time: store.clock.now, why: "Removed in Edit Today")
            layout.syncPins(pins.pinnedBlocks.map { ($0.name, $0.label) })
        } else {
            layout.remove(id, from: moment)
        }
    }
}

/// Everything Life can show, grouped and searchable, plus "Describe a card".
struct TodayAddView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var layout: TodayLayout
    var moment: TodayMoment
    var describe: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var query = ""
    @State private var description = ""

    var body: some View {
        let items = TodayCatalog.items(store).filter { TodayCatalog.matches($0, query) }
        List {
            Section {
                HStack(spacing: 11) {
                    OrbView(state: .idle, size: 24)
                    TextField("Describe a card", text: $description, prompt: Text("e.g. protein on lifting days vs rest days").foregroundStyle(look.faint), axis: .vertical)
                        .lineLimit(1...3)
                    if !description.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button("Make it") { describe(description.trimmingCharacters(in: .whitespacesAndNewlines)) }
                            .buttonStyle(.plain).font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
                    }
                }
            } footer: {
                Text("Not in the list? Describe it and Eden builds the card from your data. Pin its answer to put it on Today.")
            }
            ForEach(TodayCatalog.groups, id: \.self) { group in
                let rows = items.filter { $0.group == group }
                if !rows.isEmpty {
                    Section(group) {
                        ForEach(rows) { item in
                            NavigationLink { TodayCardSetup(layout: layout, item: item, moment: moment) } label: { row(item) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PageBackground())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "HRV, creatine, groceries…")
        .navigationTitle("Add to Today")
        .navigationBarTitleDisplayMode(.inline)
    }

    func row(_ item: TodayCatalogItem) -> some View {
        let on = layout.isOn(item.id, moment)
        return HStack(spacing: 12) {
            Image(systemName: item.symbol).font(.system(size: 14)).foregroundStyle(look.accentInk)
                .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(look.accentSoft))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.card.title).foregroundStyle(look.ink)
                Text(item.detail).font(typeScale.caption).foregroundStyle(look.mute).lineLimit(1)
            }
            Spacer(minLength: 6)
            if on { Text("On Today").font(typeScale.caption).foregroundStyle(look.accentInk) }
        }
    }
}

/// One card before it goes on Today: a live preview, and for numbers the style, range and "only when unusual".
struct TodayCardSetup: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var layout: TodayLayout
    var item: TodayCatalogItem
    var moment: TodayMoment
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var card: TodayCard
    @State private var when: Set<TodayMoment>

    init(layout: TodayLayout, item: TodayCatalogItem, moment: TodayMoment) {
        self.layout = layout; self.item = item; self.moment = moment
        let existing = layout.state.card(item.id)
        _card = State(initialValue: existing ?? item.card)
        let on = Set(TodayMoment.allCases.filter { layout.isOn(item.id, $0) })
        _when = State(initialValue: on.isEmpty ? [moment] : on)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TodayCardContent(card: card).allowsHitTesting(false)
                if case .metric(let m, let style, let days) = card.kind {
                    picker("Show as", TodayCard.MetricStyle.allCases.map { ($0.title, $0) }, style) { card.kind = .metric(m, style: $0, days: days) }
                    if style != .number {
                        picker("Range", [("7 days", 7), ("30 days", 30), ("90 days", 90)], days) { card.kind = .metric(m, style: style, days: $0) }
                    }
                    if !m.isFood {
                        Toggle(isOn: $card.onlyWhenUnusual) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Only when it's unusual").foregroundStyle(look.ink)
                                Text("Shows up when \(m.title.lowercased()) is outside your normal").font(typeScale.caption).foregroundStyle(look.mute)
                            }
                        }
                        .tint(look.accent).padding(14).relaySurface(radius: 16)
                    }
                }
                picker("When", [("Daytime", 0), ("Evening", 1), ("All day", 2)],
                       when == [.day] ? 0 : when == [.evening] ? 1 : 2) { v in
                    when = v == 0 ? [.day] : v == 1 ? [.evening] : Set(TodayMoment.allCases)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationTitle(card.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(layout.state.card(item.id) == nil || !TodayMoment.allCases.contains { layout.isOn(item.id, $0) } ? "Add" : "Save") {
                    layout.add(card, to: when)
                    dismiss()
                }
                .fontWeight(.semibold).tint(look.accentInk)
            }
        }
    }

    func picker<T: Hashable>(_ title: String, _ options: [(String, T)], _ value: T, set: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(typeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
            Picker(title, selection: Binding(get: { value }, set: set)) {
                ForEach(options, id: \.1) { Text($0.0).tag($0.1) }
            }
            .pickerStyle(.segmented)
        }
    }
}
