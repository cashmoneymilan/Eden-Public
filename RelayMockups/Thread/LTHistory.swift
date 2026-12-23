import SwiftUI

/// Past days, one conversation each, newest first. Search filters days by any word in their messages, meals, brief
/// or check-in and marks the matches; a day opens read-only.
struct LTHistory: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var initialQuery = ""
    /// Debug: open "Asked today" on appear.
    var openAsked = false
    /// Life Next: "Asked today" goes back to a question in today's conversation.
    var onAsked: ((UUID) -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selected: DayKey?
    @State private var path: [DayKey] = []
    @State private var showAsked = false
    @State private var deleting: DayKey?
    @Environment(LNRecipeStore.self) private var pins: LNRecipeStore?
    @FocusState private var searching: Bool

    var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let days = LTDay.past(store)
        let hits = trimmed.isEmpty ? days : days.filter { $0.matches(trimmed, store) }
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                top(hits)
                List {
                    if trimmed.isEmpty {
                        askedLink.listRowBackground(Color.clear)
                        GRActivityLink().listRowBackground(Color.clear)
                        list(days)
                    } else if let day = hits.first(where: { $0.key == selected }) ?? hits.first {
                        dayHeader(day).listRowBackground(Color.clear)
                        LTDayStream(day: day.key, live: false, query: trimmed).listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                             .init(color: .black, location: 0.96), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .lnPastRoutes()
            .navigationDestination(for: DayKey.self) { key in
                LTPastDay(day: LTDay(key: key, date: Clock.date(key) ?? store.clock.today))
            }
            .navigationDestination(isPresented: $showAsked) {
                LNAskedToday { id in onAsked?(id) }
            }
        }
        .confirmationDialog("Delete this conversation?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible) {
            Button("Delete conversation", role: .destructive) {
                if let day = deleting { store.chat.deleteDay(day) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
        .onAppear {
            if query.isEmpty { query = initialQuery }
            if openAsked { showAsked = true }
        }
        .onChange(of: trimmed) { _, _ in selected = nil }
    }

    // MARK: Top

    func top(_ hits: [LTDay]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                        Text("Today").font(.system(size: 16 * fontScale, weight: .medium))
                    }
                    .foregroundStyle(look.ink).padding(.horizontal, 15).frame(height: 42)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                Spacer()
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(look.mute)
                TextField("", text: $query, prompt: Text("Search your days").foregroundStyle(look.faint))
                    .font(.system(size: 17 * fontScale)).foregroundStyle(look.ink)
                    .focused($searching).submitLabel(.search)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(look.faint)
                            .frame(width: 16, height: 16).edenTapTarget(width: 16, height: 16)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 16).frame(height: 48)
            .glassEffect(.regular.interactive(), in: .capsule)
            if !trimmed.isEmpty {
                if hits.isEmpty {
                    Text("No days mention “\(trimmed)”.").font(typeScale.caption).foregroundStyle(look.faint)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(hits) { d in chip(d, on: d.key == (selected ?? hits.first?.key)) }
                        }
                    }
                    .scrollIndicators(.hidden)
                    Text("Days that mention “\(trimmed)”, newest first").font(typeScale.caption).foregroundStyle(look.faint)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 8)
    }

    func chip(_ d: LTDay, on: Bool) -> some View {
        Button { withAnimation(reduceMotion ? nil : .snappy) { selected = d.key } } label: {
            Text(d.chip(store)).font(.system(size: 14 * fontScale, weight: .medium)).foregroundStyle(on ? look.onPrimary : look.ink)
                .padding(.horizontal, 13).frame(height: 32)
                .background {
                    if on { Capsule().fill(look.primaryFill) }
                    else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.12) : Color.white.opacity(0.15)) }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: List

    /// Life Next: today's questions ("where did that answer go").
    @ViewBuilder var askedLink: some View {
        if onAsked != nil, let pins {
            let n = store.lnAnswers(day: store.todayKey, pins: pins).asked.count
            Button { showAsked = true } label: {
                HStack(spacing: 8) {
                    Text("Asked today").font(.system(size: 16 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                    Text(n == 0 ? "nothing yet" : "\(n) question\(n == 1 ? "" : "s")").font(typeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                }
                .padding(.horizontal, 4).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, -18)
        }
    }

    @ViewBuilder func list(_ days: [LTDay]) -> some View {
        if days.isEmpty {
            Text("No earlier days yet. Each day's conversation lands here at midnight.")
                .font(typeScale.secondary).foregroundStyle(look.mute).padding(.top, 8)
        } else {
            ForEach(days) { d in
                Button { path.append(d.key) } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(d.title(store)).font(.system(size: 20 * fontScale, design: .serif)).foregroundStyle(look.ink)
                                Text(Clock.format(d.date, "MMM d")).font(typeScale.caption).foregroundStyle(look.faint)
                            }
                            Text(d.summary(store)).font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                    }
                    .padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .accessibilityActions {
                    if !store.chat.ltThreads(on: d.key).isEmpty {
                        Button("Delete chats for this day", role: .destructive) { deleting = d.key }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !store.chat.ltThreads(on: d.key).isEmpty {
                        Button("Delete", role: .destructive) { deleting = d.key }
                    }
                }
            }
        }
    }

    func dayHeader(_ d: LTDay) -> some View {
        Button { path.append(d.key) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(d.title(store)).font(.system(size: 28 * fontScale, design: .serif)).foregroundStyle(look.ink)
                Text(Clock.format(d.date, "EEEE, MMMM d")).font(typeScale.label).foregroundStyle(look.mute)
            }
        }
        .buttonStyle(.plain)
    }
}

/// One past day's conversation, read-only.
struct LTPastDay: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var day: LTDay
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(day.title(store)).font(.system(size: 28 * fontScale, design: .serif)).foregroundStyle(look.ink)
                    Text(Clock.format(day.date, "EEEE, MMMM d")).font(typeScale.label).foregroundStyle(look.mute)
                }
                NavigationLink(value: LNPastRoute.today(day.key)) {
                    HStack(spacing: 10) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 14)).foregroundStyle(look.accentInk)
                        Text("This day on Today").font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.faint)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).relaySurface(radius: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                LTDayStream(day: day.key, live: false, conversationOnly: true)
            }
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationBarTitleDisplayMode(.inline)
    }
}
