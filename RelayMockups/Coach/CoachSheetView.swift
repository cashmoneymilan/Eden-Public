import SwiftUI

/// Coach (tap the orb). With ChatGPT connected, answers come from the model over the sample store through tools,
/// with charts, tiles, tables, workout cards and Approve / Decline cards in the answer. Without it, the scripted
/// Coach answers a few questions and says how to connect. Only the latest turn shows; earlier ones fold behind a rule.
struct CoachSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var showEarlier = LaunchArgs.has("--show-earlier")
    @State private var dictating = false
    @State private var drill: PageLinkSpec?
    @State private var path: [Route] = []
    @FocusState private var focused: Bool

    enum Route: Hashable { case chatgpt, history }

    var chat: ChatEngine { store.chat }
    var messages: [ChatMessage] { (chat.current?.messages ?? []).filter { !$0.hidden } }

    /// User message + the reply that follows it.
    var turns: [(ChatMessage, ChatMessage?)] {
        var out: [(ChatMessage, ChatMessage?)] = []
        for (i, m) in messages.enumerated() {
            if m.role == .user {
                let next = i + 1 < messages.count && messages[i + 1].role == .assistant ? messages[i + 1] : nil
                out.append((m, next))
            } else if i == 0 || messages[i - 1].role != .user {
                // Coach can speak first. The empty pairing row is view-only and never enters model history.
                out.append((ChatMessage(id: m.id, hidden: true, role: .user, text: "", date: m.date), m))
            }
        }
        return out
    }

    var orbState: OrbState {
        if dictating { return .listening }
        if chat.busy { return .working }
        if messages.last.map({ $0.blocks.contains { $0.proposal?.status == .pending } }) == true { return .needs }
        return .idle
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        header.appear()
                        if turns.isEmpty {
                            intro.appear(0.04)
                        } else {
                            if turns.count > 1 { earlier }
                            if let last = turns.last { turn(last.0, last.1).id("latest") }
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .protoQAScroll()
                .onChange(of: messages.last?.text) { _, _ in withAnimation { proxy.scrollTo("latest", anchor: .bottom) } }
                .onChange(of: messages.last?.blocks.count) { _, _ in withAnimation { proxy.scrollTo("latest", anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if let c = chat.pendingContext { contextChip(c) }
                    composer
                }
                .padding(.horizontal, 14).padding(.bottom, 6)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.tint(look.ink) }
                ToolbarItemGroup(placement: .primaryAction) {
                    if !chat.history.isEmpty {
                        Button("History", systemImage: "clock.arrow.circlepath") { path.append(.history) }.tint(look.ink)
                    }
                    if !messages.isEmpty {
                        Button("New", systemImage: "square.and.pencil") { chat.newThread() }.tint(look.ink).disabled(chat.busy)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { r in
                switch r {
                case .chatgpt: ChatGPTSettingsView()
                case .history: ThreadsView(onOpen: { path.removeAll() })
                }
            }
        }
        .environment(\.openDrill, { drill = $0 })
        .environment(\.openWorkout, {
            dismiss()
            Task { try? await Task.sleep(for: .milliseconds(450)); store.ui.showWorkout = true }
        })
        .sheet(item: $drill) { spec in
            DrillSheet(spec: spec).protoSheet(look, store: store).presentationDetents([.large])
        }
        .onDisappear { if dictating { store.coach.speech.cancel(); dictating = false } }
        .task {
            if let r = LaunchArgs.value("--coach-push") { path = r == "history" ? [.history] : (r == "chatgpt" ? [.chatgpt] : []) }
            #if DEBUG
            if let m = LaunchArgs.value("--demo-drill").flatMap(Metric.init(loose:)) {
                try? await Task.sleep(for: .seconds(1.5))
                drill = PageLinkSpec(page: m == .weight ? .body : .metric, metric: m)
            }
            #endif
        }
    }

    // MARK: Header and intro

    var subtitle: String {
        if chat.busy { return "Thinking" }
        if dictating { return "Listening" }
        if chat.demoTransport != nil { return "Demo replies · canned, not ChatGPT" }
        if let transport = chat.transport { return transport.label }
        return "Scripted · sample data"
    }

    var header: some View {
        VStack(spacing: 10) {
            OrbView(state: orbState, size: 76)
            VStack(spacing: 3) {
                Text("Eden").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                Text(subtitle).font(TypeScale.subtitle).foregroundStyle(chat.demoTransport != nil ? look.amber : look.mute)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    var suggestions: [String] {
        if chat.isScripted { return ScriptedCoachEngine.suggestions }
        if let c = chat.pendingContext, !c.suggestions.isEmpty { return c.suggestions }
        return chat.isScripted ? ScriptedCoachEngine.suggestions : ["How am I doing today?", "Pull up all my strain numbers", "Start my next workout here", "I'm upping my magnesium"]
    }

    var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(chat.isScripted
                 ? "Ask about your protein, what's left today, your last lift, sleep or weight."
                 : "Ask anything about your food, training, body or plan. I answer from your data and show charts; changes wait for your OK.")
                .font(.system(size: 17)).foregroundStyle(look.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            WrapLayout(spacing: 8) {
                ForEach(suggestions, id: \.self) { s in
                    Button { chat.send(s) } label: {
                        Text(s).font(.system(size: 14)).foregroundStyle(look.ink)
                            .padding(.horizontal, 13).frame(height: 34)
                            .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)))
                    }
                    .buttonStyle(.plain)
                }
            }
            if !chat.pinned.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Pinned", detail: "touch and hold to unpin")
                    ForEach(chat.pinned, id: \.metric) { BlockView(block: .chart($0)) }
                }
                .padding(.top, 6)
            }
            if chat.isScripted { connectPrompt }
        }
    }

    var connectPrompt: some View {
        Button { path.append(.chatgpt) } label: {
            HStack(spacing: 12) {
                Image(systemName: "bubble.left.and.text.bubble.right").font(.system(size: 15)).foregroundStyle(look.accentInk).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect ChatGPT").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Text("For real answers, charts from any question and changes by talking. Uses your ChatGPT plan.")
                        .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
            }
            .padding(14)
            .relaySurface(radius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func contextChip(_ c: AskContext) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "scope").font(.system(size: 11, weight: .medium))
                Text("About \(c.title)").font(.system(size: 13, weight: .medium))
                Button { withAnimation { chat.pendingContext = nil } } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(c.title) context")
            }
            .foregroundStyle(look.ink)
            .padding(.leading, 11).padding(.trailing, 5).frame(height: 30)
            .glassEffect(.regular, in: .capsule)
            Spacer(minLength: 0)
        }
        .padding(.leading, 4)
    }

    // MARK: Turns

    var earlier: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            Button { withAnimation { showEarlier.toggle() } } label: {
                HStack {
                    Rectangle().fill(look.rule).frame(height: 0.5)
                    Text(showEarlier ? "Hide earlier" : "Earlier · \(turns.count - 1) \(turns.count == 2 ? "question" : "questions")")
                        .font(TypeScale.caption).foregroundStyle(look.faint).fixedSize()
                    Rectangle().fill(look.rule).frame(height: 0.5)
                }
            }
            .buttonStyle(.plain)
            if showEarlier {
                ForEach(turns.dropLast(), id: \.0.id) { t in turn(t.0, t.1).opacity(0.85) }
            }
        }
    }

    func turn(_ q: ChatMessage, _ a: ChatMessage?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !q.hidden {
                VStack(alignment: .trailing, spacing: 6) {
                    if let c = q.contextTitle {
                        Text("About \(c)").font(TypeScale.caption).foregroundStyle(look.faint).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    UserBubble(text: q.text)
                }
            }
            if let a { ChatAnswerView(message: a, onConnect: { path.append(.chatgpt) }) }
        }
        .appear()
    }

    // MARK: Composer

    var composer: some View {
        HStack(spacing: 10) {
            TextField("", text: $text, prompt: Text("Message Eden").foregroundStyle(look.faint), axis: .vertical)
                .lineLimit(1...4)
                .font(TypeScale.body).foregroundStyle(look.ink)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
            Button(action: toggleDictation) {
                Image(systemName: dictating ? "stop.fill" : "mic").font(.system(size: 17))
                    .foregroundStyle(dictating ? Look.listeningInk : look.mute).frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dictating ? "Stop dictation" : "Dictate")
            if chat.busy {
                Button { chat.stop() } label: {
                    Image(systemName: "stop.fill").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(look.onPrimary).frame(width: 34, height: 34)
                        .background(Circle().fill(look.primaryFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop")
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(canSend ? look.onPrimary : (look.isGlass ? Color.white : Color.black))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(canSend ? look.primaryFill : look.ink.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
        }
        .padding(.leading, 18).padding(.trailing, 7).padding(.vertical, 8).frame(minHeight: 50)
        .glassEffect(.regular, in: .rect(cornerRadius: 25))
        .onChange(of: store.coach.speech.transcript) { _, t in if dictating { text = t } }
        .plusGated("Eden’s answers", store: store)
    }

    var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !chat.busy }

    func send() {
        guard canSend else { return }
        if dictating { store.coach.speech.cancel(); dictating = false }
        if chat.send(text) { text = "" }
    }

    func toggleDictation() {
        if dictating {
            Task {
                let t = await store.coach.speech.finish()
                dictating = false
                if !t.isEmpty { text = t }
            }
        } else {
            Task {
                dictating = true
                let ok = await store.coach.speech.start()
                if !ok {
                    dictating = false
                    text = ""
                    focused = true
                }
            }
        }
    }
}

/// One reply: what Coach looked up, the text, the blocks, and any number-check or error notes.
struct ChatAnswerView: View {
    var message: ChatMessage
    var onConnect: () -> Void = {}
    @Environment(\.look) var look
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !message.activity.isEmpty {
                Text(message.activity.map(\.label).joined(separator: " · "))
                    .font(TypeScale.caption).foregroundStyle(look.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if message.status == .streaming && message.text.isEmpty {
                HStack(spacing: 10) {
                    BrailleSpinner(size: 15)
                    Text(message.activity.isEmpty ? "Reading your data" : "Working it out").font(TypeScale.body).foregroundStyle(look.mute)
                }
                .padding(.leading, 2)
            }
            if !message.text.isEmpty {
                Text(Self.rendered(message).attributed).font(.system(size: 17)).foregroundStyle(look.ink).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            ForEach(Array(message.blocks.enumerated()), id: \.offset) { _, b in
                BlockView(block: b).appear()
            }
            ForEach(store.chat.skeletons[message.id] ?? []) { BlockSkeletonView(skeleton: $0) }
            if !message.sources.isEmpty { FlowChips(items: message.sources.map { ($0.symbol, $0.text) }) }
            if !message.untraced.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "number").font(.system(size: 11, weight: .semibold))
                    Text("Number check: \(message.untraced.joined(separator: ", ")) \(message.untraced.count == 1 ? "isn't" : "aren't") in the data Eden read. Treat \(message.untraced.count == 1 ? "it" : "them") with care.")
                        .font(TypeScale.caption).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(look.amber)
            }
            if message.status == .error {
                Button("Retry") { store.chat.retry(message.id) }
                    .buttonStyle(.plain).font(TypeScale.secondary).foregroundStyle(look.accentInk)
                    .disabled(store.chat.busy)
            }
            if let e = message.error {
                Text(e).font(TypeScale.secondary).foregroundStyle(message.status == .interrupted ? look.mute : look.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if message.mode == .scripted && message.status == .complete {
                Button(action: onConnect) {
                    Text("Scripted answer · Connect ChatGPT for real ones").font(TypeScale.caption).foregroundStyle(look.accentInk)
                }
                .buttonStyle(.plain)
            }
            if message.mode == .demo && message.status == .complete {
                Text("Demo reply: canned text, real tools and data").font(TypeScale.caption).foregroundStyle(look.amber)
            }
        }
    }

    final class Rendered {
        let source: String
        let attributed: AttributedString
        let plain: String
        init(_ source: String) {
            self.source = source
            attributed = ChatAnswerView.attributed(source)
            plain = String(attributed.characters)
        }
    }
    private static let renderCache: NSCache<NSUUID, Rendered> = {
        let cache = NSCache<NSUUID, Rendered>()
        cache.countLimit = 256
        return cache
    }()
    static func rendered(_ message: ChatMessage) -> Rendered {
        let key = message.id as NSUUID
        if let hit = renderCache.object(forKey: key), hit.source == message.text { return hit }
        let value = Rendered(message.text)
        renderCache.setObject(value, forKey: key)
        return value
    }

    /// Light inline markdown (bold, italics) if the model uses it; anything else shows as plain text.
    static func attributed(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// Wraps children onto new lines (chips).
struct WrapLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
