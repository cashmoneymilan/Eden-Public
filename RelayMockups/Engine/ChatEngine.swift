import SwiftUI
import Observation
import OSLog

struct ChatSource: Codable, Hashable { var symbol: String; var text: String }
struct ChatActivity: Codable, Hashable { var label: String; var ok: Bool }

struct ChatMessage: Identifiable, Hashable {
    enum Role: String, Codable { case user, assistant }
    /// Who answered: ChatGPT, Apple Intelligence, local actions, the scripted Coach, or the DEBUG demo.
    enum Mode: String, Codable { case chatgpt, apple, scripted, demo, local }
    enum Status: String, Codable { case streaming, complete, error, interrupted }

    var id = UUID()
    var hidden = false
    var role: Role
    var text: String
    var blocks: [BlockSpec] = []
    var activity: [ChatActivity] = []
    var sources: [ChatSource] = []
    /// Figures in the text that weren't in any tool output (number check).
    var untraced: [String] = []
    var mode: Mode = .chatgpt
    var status: Status = .complete
    var error: String?
    var date = Date()
    /// For user messages asked with a page chip: the chip's title.
    var contextTitle: String?
    var model: String?
    /// When the reply finished (Life Thread's "Worked for 2s"). nil for user messages and older files.
    var finished: Date? = nil
    /// The provider at generation time, so changing engines never relabels saved answers.
    var transportLabel: String? = nil
    /// A small JPEG of the photo sent with this question (stream thumbnail). The full photo isn't kept.
    var photoThumb: Data? = nil
    /// Optional for chats saved before local chart controls. The original blocks remain unchanged.
    var chartControls: [UUID: ChartControls]? = nil

    mutating func identifyCharts() {
        for i in blocks.indices {
            if case .chart(var spec) = blocks[i], spec.controlID == nil {
                spec.controlID = UUID()
                blocks[i] = .chart(spec)
            }
        }
    }
}

nonisolated extension ChatMessage: Codable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        blocks = try c.decodeIfPresent([BlockSpec].self, forKey: .blocks) ?? []
        activity = try c.decodeIfPresent([ChatActivity].self, forKey: .activity) ?? []
        sources = try c.decodeIfPresent([ChatSource].self, forKey: .sources) ?? []
        untraced = try c.decodeIfPresent([String].self, forKey: .untraced) ?? []
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? .chatgpt
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .complete
        error = try c.decodeIfPresent(String.self, forKey: .error)
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        contextTitle = try c.decodeIfPresent(String.self, forKey: .contextTitle)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        finished = try c.decodeIfPresent(Date.self, forKey: .finished)
        transportLabel = try c.decodeIfPresent(String.self, forKey: .transportLabel)
        photoThumb = try c.decodeIfPresent(Data.self, forKey: .photoThumb)
        chartControls = try c.decodeIfPresent([UUID: ChartControls].self, forKey: .chartControls)
    }
}

/// Each transport turn owns its buffer. Flush on every exit before the loop
/// inspects reply text, retries a request or marks a reply interrupted.
@MainActor
final class ChatDeltaBuffer {
    private var pending = ""
    private var timer: Task<Void, Never>?
    private let append: (String) -> Void
    init(append: @escaping (String) -> Void) { self.append = append }

    func receive(_ delta: String) {
        pending += delta
        guard timer == nil else { return }
        timer = Task {
            do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
            flush()
        }
    }

    func flush() {
        timer?.cancel()
        timer = nil
        guard !pending.isEmpty else { return }
        append(pending)
        pending = ""
    }
}

enum CoachMode { case normal, freshStart }

struct ChatThread: Identifiable, Hashable {
    var id = UUID()
    var title: String
    var created: Date
    var updated: Date
    var messages: [ChatMessage] = []
    var context: AskContext?
    var day: DayKey?
    var syncID: String?

    var historyDay: DayKey { day ?? Clock.key(created) }
    var serverID: String { syncID ?? id.uuidString.lowercased() }
}

nonisolated extension ChatThread: Codable {}

/// The real chat engine: threads with history, the tool loop over `/v1/responses`, proposals with Approve / Undo,
/// the number check, and the scripted fallback when ChatGPT isn't connected.
@MainActor @Observable
final class ChatEngine {
    private(set) var threads: [ChatThread] = []
    private(set) var currentID: UUID? { didSet { if oldValue != currentID { mode = .normal } } }
    var mode: CoachMode = .normal { didSet { modeDay = store.todayKey } }
    @ObservationIgnored private var modeDay: DayKey?
    /// The page chip waiting to go with the next question. Removable.
    var pendingContext: AskContext?
    private(set) var busy = false
    /// Where each plan item's tick comes from, keyed by its wording. Missing = inferred from the words.
    private(set) var planBacking: [String: PlanBacking] = [:]
    /// Charts pinned to Coach's home.
    private(set) var pinned: [ChartSpec] = []
    private(set) var pinnedChartControls: [UUID: ChartControls] = [:]
    /// Outlines of show_* blocks whose tool call has started but whose spec hasn't landed yet, per reply. Never saved.
    private(set) var skeletons: [UUID: [BlockSkeleton]] = [:]
    /// Auto-save deadlines for trusted local logs (card shows the countdown; Stop removes it).
    private(set) var autoSaveDeadline: [UUID: Date] = [:]
    let connection: ChatGPTConnection
    /// DEBUG canned transport (`--engine-demo`). When set, it answers instead of ChatGPT and nothing is saved.
    var demoTransport: ChatTransport?
    @ObservationIgnored private let appleOnDevice = AppleTransport(kind: .onDevice)
    @ObservationIgnored private let applePrivateCloud = AppleTransport(kind: .privateCloud)
    @ObservationIgnored var openScreen: AppUIRouter?
    /// What Coach may change on its own, per area (Guardrails/). In memory only when the engine isn't persisted.
    let guardrails: GRSettings

    @ObservationIgnored unowned let store: AppStore
    @ObservationIgnored private var undos: [UUID: ActionRegistry.Applied] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let writer = SnapshotWriter()
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored var sync: ChatSync?

    static let maxSteps = 8
    /// "start upper a" starts the routine on the phone (Life Next and the other live apps; Life A keeps asking the model).
    @ObservationIgnored var startsLocally = Variant.current.usesLiveData || LTShell.sampleReview

    init(store: AppStore, connection: ChatGPTConnection? = nil, fileURL: URL? = ChatEngine.defaultURL,
         pruneOnLoad: Bool = true) {
        self.store = store
        if store.personal { startsLocally = true }
        self.connection = connection ?? ChatGPTConnection()
        self.fileURL = LaunchArgs.has("--engine-demo") ? nil : fileURL
        self.guardrails = GRSettings(defaults: fileURL == nil ? nil : .standard)
        load()
        if pruneOnLoad { prune(keeping: store.settings.keepChats, now: store.now) }
    }

    static var defaultURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("life-proto-chats.json")
    }

    // MARK: Threads

    var current: ChatThread? { threads.first { $0.id == currentID } }
    var transport: ChatTransport? {
        if let demoTransport { return demoTransport }
        if store.personal {
            let config = ProviderConfig.load()
            if config.service != .standard {
                if config.allowed { return PersonalProvider(config) }
                return AppleTransport.isAvailable(.onDevice) ? appleOnDevice : nil
            }
            if [.auto, .chatgpt].contains(store.settings.coachEngine), connection.isConnected, connection.consented { return connection }
            if store.settings.coachEngine == .applePrivateCloud && AppleTransport.isAvailable(.privateCloud) { return applePrivateCloud }
            return AppleTransport.isAvailable(.onDevice) ? appleOnDevice : nil
        }
        if AppIdentity.isPublic && !store.usesLiveData { return nil }
        switch store.settings.coachEngine.resolved(chatGPTConnected: connection.isConnected,
                                                   onDeviceAvailable: AppleTransport.isAvailable(.onDevice),
                                                   privateCloudAvailable: AppleTransport.isAvailable(.privateCloud)) {
        case .chatgpt: return connection
        case .appleOnDevice: return appleOnDevice
        case .applePrivateCloud: return applePrivateCloud
        case .auto, nil: return nil
        }
    }
    private var messageMode: ChatMessage.Mode {
        guard let transport else { return .scripted }
        if demoTransport != nil { return .demo }
        return transport is AppleTransport ? .apple : .chatgpt
    }
    var photoProvider: ChatTransport? {
        guard store.personal, ProviderConfig.load().images, let t = transport,
              t === connection || t is PersonalProvider else { return nil }
        return t
    }
    var isScripted: Bool { transport == nil }

    /// Threads newest first, empty ones hidden.
    var history: [ChatThread] { threads.filter { !$0.messages.isEmpty }.sorted { $0.updated > $1.updated } }

    /// Called when a page's orb opens Coach. A different page starts a fresh thread (the old one stays in history).
    func prepare(context: AskContext?) {
        guard !busy else { return }
        if let context, let cur = current, !cur.messages.isEmpty, cur.context?.title != context.title { currentID = nil }
        pendingContext = context
    }

    func newThread() {
        guard !busy else { return }
        currentID = nil
        pendingContext = nil
    }

    func open(_ id: UUID) {
        guard !busy else { return }
        currentID = id
        pendingContext = nil
    }

    func deleteDay(_ day: DayKey) {
        for thread in ltThreads(on: day) { delete(thread.id) }
    }

    func prune(keeping policy: KeepChats, now: Date) {
        guard let days = policy.days,
              let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Calendar.current.startOfDay(for: now)) else { return }
        for thread in threads where thread.created < cutoff { delete(thread.id) }
    }

    func delete(_ id: UUID) {
        guard let thread = threads.first(where: { $0.id == id }) else { return }
        if !thread.messages.isEmpty { sync?.deleted(thread.serverID) }
        removeChats([thread])
        save()
    }

    func deleteAll() {
        if let sync { sync.deleteAll() } else { removeAllChats() }
    }

    func removeAllChats() {
        removeChats(threads)
        pendingContext = nil
        save()
    }

    private func removeChats(_ removed: [ChatThread]) {
        let ids = Set(removed.map(\.id))
        let remaining = threads.filter { !ids.contains($0.id) }
        let nextCurrent = currentID.flatMap { ids.contains($0) ? nil : $0 }
        if currentID != nextCurrent { task?.cancel(); task = nil; busy = false }
        for thread in removed {
            for message in thread.messages {
                for block in message.blocks {
                    if let proposal = block.proposal { autoSaveDeadline[proposal.id] = nil; undos[proposal.id] = nil }
                }
            }
        }
        threads = remaining
        currentID = nextCurrent
    }

    func setPinned(_ c: ChartSpec, _ on: Bool) {
        for chart in pinned where chart.metric == c.metric {
            if let id = chart.controlID { pinnedChartControls[id] = nil }
        }
        pinned.removeAll { $0.metric == c.metric }
        if on {
            var chart = c
            chart.controlID = UUID() // A pin has its own controls, independent of the source answer.
            pinned.append(chart)
        }
        save()
    }

    func chartControls(for id: UUID) -> ChartControls? {
        for thread in threads {
            for message in thread.messages {
                if let controls = message.chartControls?[id] { return controls }
            }
        }
        return pinnedChartControls[id]
    }

    /// The only write path used by chart controls: no send, task, tool, or transport.
    @discardableResult
    func updateChartControls(_ controls: ChartControls, for spec: ChartSpec) -> Bool {
        guard let id = spec.controlID, (1...90).contains(controls.days),
              controls.metric.isFood == spec.metric.isFood else { return false }
        for ti in threads.indices {
            for mi in threads[ti].messages.indices {
                guard let original = threads[ti].messages[mi].blocks.compactMap({ block -> ChartSpec? in
                    if case .chart(let chart) = block, chart.controlID == id { return chart }
                    return nil
                }).first else { continue }
                var saved = threads[ti].messages[mi].chartControls ?? [:]
                saved[id] = original.effectiveSpec(overrides: controls) == original ? nil : controls
                threads[ti].messages[mi].chartControls = saved.isEmpty ? nil : saved
                save()
                return true
            }
        }
        guard let original = pinned.first(where: { $0.controlID == id }) else { return false }
        pinnedChartControls[id] = original.effectiveSpec(overrides: controls) == original ? nil : controls
        save()
        return true
    }

    var registry: ActionRegistry {
        ActionRegistry(store: store, setBacking: { [weak self] t, b in self?.setBacking(t, b) },
                       setPinned: { [weak self] c, on in self?.setPinned(c, on) })
    }

    /// Runs an action from a button in the chat (Start, tick a set, unpin). Same registry the tools use.
    @discardableResult
    func perform(_ a: AppAction, source: ActivityEntry.Source = .you) -> ActionRegistry.Applied? {
        try? registry.perform(a, source: source)
    }

    func backing(for text: String) -> PlanBacking { planBacking[text] ?? PlanBacking.infer(text) }

    func setBacking(_ text: String, _ b: PlanBacking?) {
        planBacking[text] = b
        save()
    }

    // MARK: Sending

    /// Ask about a photo (a plate or meal). Always goes to the model (never the on-phone matcher).
    @discardableResult func send(_ raw: String, photo: Data, thumb: Data?) -> Bool {
        if store.personal && photoProvider == nil { return false }
        pendingPhoto = (photo, thumb)
        return send(raw)
    }
    @ObservationIgnored private var pendingPhoto: (jpeg: Data, thumb: Data?)?

    func startHidden(_ instruction: String) {
        send(instruction, hidden: true)
    }

    @discardableResult func send(_ raw: String) -> Bool { send(raw, hidden: false) }

    @discardableResult private func send(_ raw: String, hidden: Bool) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { pendingPhoto = nil; return false }
        guard store.requirePlus() else { pendingPhoto = nil; return false }
        if mode == .freshStart && modeDay != store.todayKey { mode = .normal }
        let photo = pendingPhoto; pendingPhoto = nil
        if currentID == nil || current == nil {
            let openingMode = mode
            let t = ChatThread(title: hidden ? "Fresh start" : String(text.prefix(60)), created: store.now,
                               updated: store.now, context: pendingContext, day: store.todayKey)
            threads.append(t)
            currentID = t.id
            mode = openingMode
        }
        let ctx = pendingContext
        if let ctx, temporarySince == nil { mutateThread { $0.context = ctx } }
        pendingContext = nil
        if store.personal, !hidden, photo == nil, mode == .normal {
            if temporarySince == nil { store.memory.observePreference(text, at: store.now) }
            if let answer = store.diaryAnswer(text) {
                append(ChatMessage(role: .user, text: text, mode: .local, date: store.now))
                append(ChatMessage(role: .assistant, text: answer, mode: .local, date: store.now))
                save()
                return true
            }
        }
        if !hidden, mode == .normal, photo == nil, let items = GroceryParser.parse(text) {
            runLocalGroceries(text, items: items, context: ctx)
            return true
        }
        if !hidden, mode == .normal, photo == nil, let routine = localStart(text) {
            runLocalStart(text, routine: routine, context: ctx)
            return true
        }
        if !hidden, mode == .normal, photo == nil, let card = localLog(text) {
            runLocal(text, card: card, context: ctx)
            return true
        }
        let priorMessages = current?.messages ?? []
        append(ChatMessage(hidden: hidden, role: .user, text: text, mode: messageMode,
                           date: store.now, contextTitle: ctx?.title, photoThumb: photo?.thumb))
        let reply = ChatMessage(role: .assistant, text: "", mode: messageMode,
                                status: .streaming, date: store.now)
        append(reply)
        let sendingThread = currentID
        busy = true
        task = Task { [weak self] in
            guard let self else { return }
            if let transport = (photo != nil && self.store.personal ? self.photoProvider : self.transport) {
                await self.runLoop(question: text, context: ctx, prior: priorMessages, replyID: reply.id, transport: transport,
                                   photo: photo?.jpeg)
            } else {
                if self.store.personal {
                    self.finishReply(reply.id, error: "No AI is available. You can still log entries manually or connect a provider in Settings.")
                } else { await self.runScripted(question: text, replyID: reply.id) }
            }
            guard self.currentID == sendingThread else { return }
            self.busy = false
            self.mutateReply(reply.id) { $0.finished = self.store.now }
            self.mutateThread { $0.updated = self.store.now }
            self.save()
        }
        return true
    }

    func stop() {
        task?.cancel()
    }

    /// The model loop: stream a turn, run any tool calls against the store, feed outputs back, repeat.
    func runLoop(question: String, context: AskContext?, prior: [ChatMessage], replyID: UUID, transport: ChatTransport,
                 photo: Data? = nil) async {
        var model = transport.model
        if transport === connection, model == nil || connection.models.isEmpty {
            await connection.loadModels()
            model = connection.model
        }
        guard let model else {
            finishReply(replyID, error: connection.issue ?? "ChatGPT didn't list a model for Life. Open Settings → ChatGPT.")
            return
        }
        mutateReply(replyID) { $0.model = model; $0.transportLabel = transport.label }
        defer { skeletons[replyID] = nil }
        let runner = ToolRunner(store: store, backing: { [weak self] in self?.backing(for: $0) ?? PlanBacking.infer($0) })
        var input = Self.historyInput(store.personal && (transport as? AppleTransport)?.kind != .onDevice ? [] : prior)
        input.append(photo.map { ResponsesRequest.userMessage(Self.prefixed(question, context: context), jpeg: $0) }
                     ?? ResponsesRequest.userMessage(Self.prefixed(question, context: context)))
        let instructions = (transport as? AppleTransport)?.kind == .onDevice
            ? Self.compactInstructions(store: store, mode: mode)
            : Self.instructions(store: store, context: context, mode: mode)
        var format: ToolFormat = transport is PersonalProvider ? .flat : .namespaced
        var evidence: [String] = []
        var finished = false
        var step = 0
        var blockFailures = 0
        var lastFailure = "empty_model_turn"
        var webSearch = Self.webSearchAllowed && transport === connection
        do {
            while step < Self.maxSteps {
                try Task.checkCancellation()
                let tools = EngineTools.toolsJSON(format: format) + (webSearch ? [["type": "web_search"]] : [])
                let body = ResponsesRequest.body(model: model, input: input, instructions: instructions,
                                                 tools: tools, includeEncryptedReasoning: true)
                let turn: ResponseTurn
                do {
                    let buffer = ChatDeltaBuffer { [weak self] delta in
                        self?.mutateReply(replyID) { $0.text += delta }
                    }
                    defer { buffer.flush() }
                    turn = try await transport.runTurn(body, onDelta: buffer.receive, onToolCall: { [weak self] call in
                        self?.toolCallStarted(call, replyID: replyID)
                    })
                } catch let e as SIWCError {
                    // Web search is offered when the plan allows it; if ChatGPT refuses the tool, drop it for good and retry.
                    if webSearch, reply(replyID)?.text.isEmpty == true, Self.isWebSearchRefusal(e) {
                        webSearch = false
                        Self.webSearchAllowed = false
                        continue
                    }
                    // Plan usage requires namespaced tools today; if that's ever refused, retry once with flat tools.
                    if transport === connection, format == .namespaced, step == 0, reply(replyID)?.text.isEmpty == true, Self.isToolFormatRefusal(e) {
                        format = .flat
                        continue
                    }
                    throw e
                }
                step += 1
                guard !turn.functionCalls.isEmpty else { finished = true; break }
                // Transports without early events: the outlines appear now, before the tools run.
                for fc in turn.functionCalls { toolCallStarted(fc, replyID: replyID) }
                if let t = reply(replyID)?.text, !t.isEmpty, !(t.hasSuffix("\n") || t.hasSuffix(" ")) {
                    mutateReply(replyID) { $0.text += "\n\n" }
                }
                input += ResponsesRequest.replayItems(turn.outputItems)
                for fc in turn.functionCalls {
                    let isBlock = ToolRunner.bareName(fc.name).hasPrefix("show_")
                    var outcome: ToolOutcome
                    if isBlock && blockFailures >= 2 {
                        outcome = ToolOutcome(output: ToolRunner.json(["ok": false, "error": "Block correction failed. Answer in text only; do not call show tools again."]), ok: false, label: "Text only")
                    } else {
                        outcome = guarded(await runner.runAsync(name: fc.name, arguments: fc.arguments))
                        try Task.checkCancellation()
                        if isBlock && !outcome.ok {
                            blockFailures += 1
                            if blockFailures == 2 {
                                outcome.output = ToolRunner.json(["ok": false, "error": "Block correction failed. Answer in text only; do not call show tools again."])
                                mutateReply(replyID) { $0.blocks.removeAll { $0.proposal == nil } }
                            }
                        }
                    }
                    input.append(ResponsesRequest.functionCallOutput(callId: fc.callId, output: outcome.output))
                    evidence.append(outcome.output)
                    if !outcome.ok {
                        let name = ToolRunner.bareName(fc.name)
                        lastFailure = "tool_failed:" + (EngineTools.allNames.contains(name) ? name : "unknown_tool")
                    }
                    withAnimation(.easeOut(duration: 0.25)) {
                        mutateReply(replyID) {
                            $0.activity.append(ChatActivity(label: outcome.label, ok: outcome.ok))
                            $0.blocks += outcome.blocks
                        }
                        toolCallResolved(fc.callId, replyID: replyID)
                    }
                }
            }
            if !finished {
                mutateReply(replyID) { $0.text += "\n\nI stopped after \(Self.maxSteps) lookups for one answer. Ask a narrower question." }
            }
            let text = (reply(replyID)?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty && reply(replyID)?.blocks.isEmpty == true {
                finishReply(replyID, error: Self.emptyReplyText, reason: lastFailure)
                return
            }
            mutateReply(replyID) {
                $0.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                $0.untraced = NumberCheck.untraced(in: $0.text, evidence: evidence + [question])
                $0.status = .complete
            }
        } catch is CancellationError {
            mutateReply(replyID) { $0.status = .interrupted; $0.error = "Stopped." }
        } catch where store.personal && photo == nil && step == 0 && !(transport is AppleTransport) && !Task.isCancelled && AppleTransport.isAvailable(.onDevice) && reply(replyID)?.text.isEmpty == true {
            await runLoop(question: question, context: context, prior: [], replyID: replyID, transport: appleOnDevice)
        } catch let e as AppleCoachError {
            finishReply(replyID, error: e.localizedDescription)
        } catch let e as SIWCError {
            finishReply(replyID, error: savedNote(replyID, Self.coachMessage(e)))
        } catch {
            finishReply(replyID, error: savedNote(replyID, "Eden couldn't finish this answer. Nothing was saved."))
        }
    }

    // MARK: Streaming skeletons

    /// A show_* call whose name and arguments are known: its outline goes in place until the spec lands.
    /// Invalid arguments draw nothing (an invalid spec never renders, not even as an outline).
    func toolCallStarted(_ call: FunctionCallItem, replyID: UUID) {
        let name = ToolRunner.bareName(call.name)
        guard name.hasPrefix("show_"), skeletons[replyID]?.contains(where: { $0.callID == call.callId }) != true,
              let args = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8))) as? [String: Any],
              case .success(let block) = BlockCatalog.validate(name: name, args: args, runner: ToolRunner(store: store)) else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            skeletons[replyID, default: []].append(BlockSkeleton(callID: call.callId, block: block))
        }
    }

    func toolCallResolved(_ callID: String, replyID: UUID) {
        skeletons[replyID]?.removeAll { $0.callID == callID }
        if skeletons[replyID]?.isEmpty == true { skeletons[replyID] = nil }
    }

    /// Coach may look things up on the web (OpenAI's built-in web_search tool) for nutrition the food databases
    /// don't have. Remembered off once ChatGPT refuses it on this plan.
    static var webSearchAllowed: Bool {
        get { UserDefaults.standard.object(forKey: "coach-web-search-v1") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "coach-web-search-v1") }
    }

    static func isWebSearchRefusal(_ e: SIWCError) -> Bool {
        switch e {
        case .unsupportedCapability: return true
        case .api(let s, _, let m):
            let text = (m ?? "").lowercased()
            return (400...404).contains(s ?? 0) && (text.contains("web_search") || text.contains("web search") || text.contains("tool type"))
        default: return false
        }
    }

    static func isToolFormatRefusal(_ e: SIWCError) -> Bool {
        switch e {
        case .unsupportedCapability: return true
        case .api(let s, _, let m): return s == 400 && (m ?? "").lowercased().contains("namespace")
        default: return false
        }
    }

    static func coachMessage(_ e: SIWCError) -> String {
        switch e {
        case .usageLimitExceeded: return ChatGPTConnection.usageLimitMessage
        default: return ChatGPTConnection.message(e) + " Nothing was saved."
        }
    }

    /// "Nothing was saved" is only true when this answer didn't already apply a change above the error.
    func savedNote(_ replyID: UUID, _ message: String) -> String {
        let applied = reply(replyID)?.blocks.compactMap(\.proposal).filter { $0.status == .applied }.count ?? 0
        guard applied > 0, message.hasSuffix(" Nothing was saved.") else { return message }
        let base = String(message.dropLast(" Nothing was saved.".count))
        return base + (applied == 1 ? " The change above is saved." : " The changes above are saved.")
    }

    static let emptyReplyText = "I didn't get an answer back. Try again?"

    func retry(_ replyID: UUID) {
        guard !busy, let thread = threads.first(where: { $0.messages.contains { $0.id == replyID } }),
              let index = thread.messages.firstIndex(where: { $0.id == replyID }),
              thread.messages[index].status == .error,
              let question = thread.messages[..<index].last(where: { $0.role == .user }) else { return }
        open(thread.id)
        send(question.text)
    }

    private func finishReply(_ id: UUID, error: String, reason: String = "transport_failed") {
        Logger(subsystem: "Life", category: "Eden").error("Reply failed: \(reason, privacy: .public)")
        mutateReply(id) {
            $0.status = .error
            $0.text = $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if $0.text.isEmpty && $0.blocks.isEmpty {
                $0.text = Self.emptyReplyText
                $0.error = error == Self.emptyReplyText ? nil : error
            } else { $0.error = error }
        }
    }

    private func runLocalGroceries(_ text: String, items: [GroceryInput], context: AskContext?) {
        let args: [[String: Any]] = items.map { item in
            var row: [String: Any] = ["name": item.name]
            if let quantity = item.quantity { row["quantity"] = quantity }
            if let unit = item.unit { row["unit"] = unit }
            return row
        }
        let outcome = guarded(ToolRunner(store: store).run(name: "add_to_shopping_list", arguments: ToolRunner.json(["items": args])), source: .fastPath)
        append(ChatMessage(role: .user, text: text, mode: .local, date: store.now, contextTitle: context?.title))
        append(ChatMessage(role: .assistant, text: outcome.ok ? "" : "Shopping list unchanged. Food changes are off for Eden or the item could not be added.",
                           blocks: outcome.blocks, activity: [ChatActivity(label: "Shopping list · on this iPhone", ok: outcome.ok)],
                           mode: .local, status: .complete, date: store.now))
        mutateThread { $0.updated = store.now }
        save()
    }

    // MARK: Local fast path

    /// A confident simple log ("185 for 8", "2 eggs and toast", "creatine 5 g") becomes a log card right here,
    /// through the same tool and action as the model would use. No model round-trip, works offline.
    func localLog(_ text: String) -> Proposal? {
        if let match = PeptideMatcher.match(text, plans: store.care.peptides) {
            var args: [String: Any] = ["product": match.product, "user_statement": text]
            args[store.settings.doseCalculator ? "amount_mg" : "amount"] = match.amountMg; args["site"] = match.site
            let outcome = ToolRunner(store: store).run(name: "propose_peptide_dose", arguments: ToolRunner.json(args))
            return outcome.ok ? outcome.blocks.first?.proposal : nil
        }
        let t = text.lowercased()
        let words = t.split { !$0.isLetter && !$0.isNumber && $0 != "." }
        guard !t.contains("?"), words.count <= 12, let first = words.first.map(String.init) else { return nil }
        let questionStarts: Set<String> = ["what", "how", "why", "when", "should", "can", "could", "is", "are", "do", "does", "did", "which",
                                           "who", "show", "pull", "tell", "give", "compare", "start", "move", "make", "help", "plan"]
        let changeWords: Set<String> = ["up", "upping", "increase", "raise", "lower", "reduce", "change", "switch", "move", "add", "adding",
                                        "remove", "stop", "drop", "instead", "plan", "target", "targets", "every", "daily", "delete", "undo",
                                        "pin", "lighter", "tomorrow", "bump", "set", "cut"]
        guard !questionStarts.contains(first), words.allSatisfy({ !changeWords.contains(String($0)) }) else { return nil }
        let parse = Matcher.parse(text, supplements: store.care.supplements, weightUnit: store.weightUnit)
        guard parse.leftovers.isEmpty, !parse.foods.isEmpty || !parse.sets.isEmpty || !parse.supplements.isEmpty || parse.weight != nil else { return nil }
        if !parse.foods.isEmpty, transport != nil,
           parse.foods.contains(where: { store.groceries.foodMatches($0.food.shortName).count > 1 }) { return nil }  // only an ambiguous pantry match needs Eden to ask
        let out = ToolRunner(store: store).run(name: "propose_log", arguments: ToolRunner.json(["text": text, "meal": ""]))
        guard out.ok, var p = out.blocks.first?.proposal else { return nil }
        if store.settings.autoSave, case .log(let l) = p.payload, l.sets.isEmpty, l.supplements.isEmpty, l.weight == nil, l.feelings.isEmpty,
           !l.foods.isEmpty, store.food.isTrusted(l.foods.trustKey),
           !store.personal || (l.foods.allSatisfy { $0.source != .estimate && $0.source != .photo } && (t.hasPrefix("log ") || t.hasPrefix("i ate ") || t.hasPrefix("i had "))) {
            p.autoSave = store.settings.autoSave
        }
        return p
    }

    private func runLocal(_ text: String, card: Proposal, context: AskContext?) {
        if case .logPeptide = card.payload {
            let outcome = guarded(ToolOutcome(output: "{}", ok: true, blocks: [.proposal(card)], label: "Peptide injection"), source: .fastPath)
            append(ChatMessage(role: .user, text: text, mode: .local, date: store.now, contextTitle: context?.title))
            append(ChatMessage(role: .assistant, text: outcome.ok ? "" : "Peptide logging is off for Eden in Settings.",
                               blocks: outcome.blocks, mode: .local, status: .complete, date: store.now))
            mutateThread { $0.updated = store.now }; save()
            return
        }
        append(ChatMessage(role: .user, text: text, mode: .local, date: store.now, contextTitle: context?.title))
        let reply = ChatMessage(role: .assistant, text: "", blocks: [.proposal(card)], activity: [ChatActivity(label: "Matched on this iPhone · no ChatGPT needed", ok: true)],
                                mode: .local, status: .complete, date: store.now)
        append(reply)
        mutateThread { $0.updated = store.now }
        if card.autoSave, store.settings.autoSave {
            let seconds = store.personal ? 0 : Double(store.settings.countdown)
            if seconds <= 0 { approve(card.id) } else {
                autoSaveDeadline[card.id] = Date().addingTimeInterval(seconds)
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(seconds))
                    guard let self, self.autoSaveDeadline[card.id] != nil else { return }
                    self.autoSaveDeadline[card.id] = nil
                    guard self.store.settings.autoSave else { self.stopAutoSave(card.id); return }
                    self.approve(card.id)
                }
            }
        }
        save()
    }

    /// "start upper a", "start my workout", "let's start the next workout": the routine to start right here, with
    /// no model round-trip. nil for anything else (questions, unknown routines, or a workout already running), which
    /// goes on to the model as before.
    func localStart(_ text: String) -> Routine? {
        guard startsLocally, store.training.active == nil, !text.contains("?") else { return nil }
        var words = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let lead: Set<String> = ["ok", "okay", "please", "let", "lets", "s", "now", "so", "alright", "right", "and"]
        while let w = words.first, lead.contains(w) { words.removeFirst() }
        guard let verb = words.first, verb == "start" || verb == "begin" else { return nil }
        words.removeFirst()
        let front: Set<String> = ["the", "my", "today", "todays", "next", "a"]
        let back: Set<String> = ["workout", "routine", "session", "lift", "now", "please", "today", "then"]
        while let w = words.last, back.contains(w) { words.removeLast() }
        // "a" alone is "start a workout"; inside a name it's "Upper A", so only articles in front of the name drop.
        let routines = store.training.routines
        func norm(_ s: String) -> String {
            s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        }
        let asked = words.joined(separator: " ")
        if let r = routines.first(where: { norm($0.name) == asked }) { return r }
        while let w = words.first, front.contains(w) {
            words.removeFirst()
            let rest = words.joined(separator: " ")
            if let r = routines.first(where: { norm($0.name) == rest }) { return r }
        }
        return words.isEmpty ? store.training.nextRoutine : nil
    }

    private func runLocalStart(_ text: String, routine r: Routine, context: AskContext?) {
        append(ChatMessage(role: .user, text: text, mode: .local, date: store.now, contextTitle: context?.title))
        let started = perform(.workout(WorkoutChange(action: .start, routine: r.name, percent: 0))) != nil
        var reply = ChatMessage(role: .assistant,
                                text: started ? "Started \(r.name). Say each set or tap it." : "I couldn't start \(r.name). Nothing changed.",
                                blocks: started ? [.workout(WorkoutCardSpec(routine: r.name))] : [],
                                activity: [ChatActivity(label: "Matched on this iPhone · no ChatGPT needed", ok: started)],
                                mode: .local, status: .complete, date: store.now)
        reply.finished = store.now
        append(reply)
        mutateThread { $0.updated = store.now }
        save()
    }

    /// Stop on a counting card: it waits for Approve instead.
    func stopAutoSave(_ id: UUID) {
        autoSaveDeadline[id] = nil
        guard let (mi, bi, _) = locate(id).map({ ($0.0, $0.1, $0.2) }) else { return }
        updateProposal(mi, bi) { $0.autoSave = false }
        save()
    }

    // MARK: Scripted fallback (not connected)

    func runScripted(question: String, replyID: UUID) async {
        try? await Task.sleep(for: .milliseconds(550))
        let (text, sources) = store.coach.answer(question)
        let blocks = Self.scriptedBlocks(question, coachText: text)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            mutateReply(replyID) {
                $0.text = text
                $0.sources = sources.map { ChatSource(symbol: $0.symbol, text: $0.text) }
                $0.blocks = blocks
                $0.status = .complete
            }
        }
    }

    /// Blocks for the scripted answers, so generative UI works before ChatGPT is connected.
    static func scriptedBlocks(_ question: String, coachText: String) -> [BlockSpec] {
        guard coachText != ScriptedCoachEngine.fallback else { return [] }
        let q = question.lowercased()
        func has(_ w: String...) -> Bool { w.contains { q.contains($0) } }
        if let ex = Matcher.exerciseName(in: Matcher.tokenize(q), before: .max) { return [.page(PageLinkSpec(page: .exercise, exercise: ex))] }
        if has("left", "remaining", "how much", "calorie", "kcal", "today", "budget") && !has("sleep", "weight") {
            return [.metricRow(MetricRowSpec(metrics: [.calories, .protein, .carbs, .fat]))]
        }
        if has("protein") { return [.chart(ChartSpec(metric: .protein, days: 7, compare: .target))] }
        if has("sleep", "slept", "bed") { return [.chart(ChartSpec(metric: .sleep, days: 14, compare: .target))] }
        if has("recover", "hrv", "readiness", "strain") { return [.metricRow(MetricRowSpec(metrics: [.recovery, .hrv, .rhr, .strain]))] }
        if has("weight", "weigh", "trend", "losing", "lost", "scale", "pounds") { return [.chart(ChartSpec(metric: .weight, days: 30))] }
        return []
    }

    // MARK: Proposals

    /// The renderer and tap handler share the same gate; changing a mode invalidates existing buttons immediately.
    func visibleBlockActions(_ actions: [BlockAction]) -> [BlockAction] {
        Array(actions.prefix(2)).filter { grMode(for: $0.action)?.1 != .off }
    }

    func proposal(for action: BlockAction) -> Proposal? {
        current?.messages.flatMap(\.blocks).compactMap(\.proposal).last { $0.blockActionID == action.id }
    }

    /// A tap proposes a registered action inline. Only GRHook's Tell me after path can apply it now.
    @discardableResult
    func proposeBlockAction(_ action: BlockAction) -> UUID? {
        guard visibleBlockActions([action]).isEmpty == false, let thread = current,
              let mi = thread.messages.firstIndex(where: { $0.blocks.contains { $0.actions.contains(action) } }),
              let bi = thread.messages[mi].blocks.firstIndex(where: { $0.actions.contains(action) }) else { return nil }
        if let existing = proposal(for: action), existing.status == .pending || existing.status == .applied { return existing.id }
        var payload = action.action
        // Logs refer to the time of the tap, not the time Coach generated the button.
        if case .log(var log) = payload { log.meal = Meal.at(store.now); payload = .log(log) }
        var card = Proposal(kind: .log, title: action.label, payload: payload)
        card.blockActionID = action.id
        card.note = "From the button in the \(thread.messages[mi].blocks[bi].kindName.replacingOccurrences(of: "_", with: " ")) block"
        switch payload {
        case .log(let log):
            card.lines = log.foods.map {
                Proposal.LogLine(name: $0.shortName, amount: $0.amount, kcal: ToolRunner.r0($0.kcal), protein: ToolRunner.r0($0.protein), badge: $0.source.badge.1)
            } + log.supplements.compactMap { dose in
                store.care.supplement(dose.supplementID).map { Proposal.LogLine(name: $0.name, amount: "Taken now", trailing: dose.dose ?? $0.dose) }
            }
        case .workout(let change):
            card.kind = .workout
            card.rows = [.init(label: "Workout", old: "–", new: change.routine)]
        case .tickPlan(let index, _):
            guard store.care.commandments.indices.contains(index), action.planItem == store.care.commandments[index] else { return nil }
            card.kind = .plan
            card.rows = [.init(label: "Tick plan item", old: "–", new: store.care.commandments[index])]
        default: return nil
        }
        let outcome = guarded(ToolOutcome(output: "{}", ok: true, blocks: [.proposal(card)], label: action.label), source: .you)
        guard let proposed = outcome.blocks.first?.proposal else { return nil }
        mutateThread { thread in
            var insertion = bi + 1
            let ownerIDs = Set(thread.messages[mi].blocks[bi].actions.map(\.id))
            while insertion < thread.messages[mi].blocks.count,
                  let id = thread.messages[mi].blocks[insertion].proposal?.blockActionID, ownerIDs.contains(id) { insertion += 1 }
            thread.messages[mi].blocks.insert(.proposal(proposed), at: insertion)
            thread.updated = store.now
        }
        save()
        return proposed.id
    }

    /// Puts a target-change card in today's thread so Approve works from the Goals screens (Fresh start, Goals card).
    func offerTargets(_ proposal: Proposal) {
        ltOpenDay(store.todayKey)
        if current == nil {
            let thread = ChatThread(title: "Fresh start", created: store.now, updated: store.now, day: store.todayKey)
            threads.append(thread); currentID = thread.id
        }
        append(ChatMessage(role: .assistant, text: "", blocks: [.proposal(proposal)], mode: .local, date: store.now))
        save()
    }

    /// Edit the persisted card, so scrolling/relaunching does not reset pantry decisions.
    /// Always scale from the first snapshot, including non-library estimates and capture evidence.
    func setLogItemQuantity(_ proposalID: UUID, index: Int, qty: Double) {
        guard qty.isFinite, let (mi, bi, p) = locate(proposalID), p.status == .pending,
              case .log(var log) = p.payload, log.foods.indices.contains(index),
              p.lines.indices.contains(index) else { return }
        let originals = p.originalFoods ?? log.foods
        guard originals.indices.contains(index) else { return }
        let original = originals[index]
        guard original.qty.isFinite, original.qty > 0, (original.qty * 50).isFinite else { return }
        // A small positive floor keeps zero/negative input inside the allowed open interval.
        let quantity = min(original.qty * 50, max(min(0.01, original.qty), qty))
        let ratio = quantity / original.qty
        var item = original
        item.qty = quantity
        item.kcal *= ratio; item.protein *= ratio; item.carbs *= ratio; item.fat *= ratio
        item.fibre = original.fibre.map { $0 * ratio }
        item.sodium = original.sodium.map { $0 * ratio }
        guard [item.kcal, item.protein, item.carbs, item.fat].allSatisfy({ $0.isFinite && abs($0) < Double(Int.max) }),
              [item.fibre, item.sodium].compactMap({ $0 }).allSatisfy(\.isFinite) else { return }
        if quantity == original.qty {
            item.amount = original.amount
        } else if let id = item.foodID, let def = FoodLibrary.food(id) {
            item.amount = def.amountText(quantity)
        } else {
            let unit = item.proposalQuantityUnit
            item.amount = "\(FoodDef.fmt(quantity)) \(unit)" + (unit == "×" ? " \(item.name)" : "")
        }
        log.foods[index] = item
        autoSaveDeadline[proposalID] = nil
        updateProposal(mi, bi) {
            $0.originalFoods = originals
            $0.adjustedFoodIndices = Array(Set(($0.adjustedFoodIndices ?? []) + [index])).sorted()
            $0.autoSave = false
            $0.payload = .log(log)
            $0.lines[index].amount = item.amount
            $0.lines[index].kcal = ToolRunner.r0(item.kcal)
            $0.lines[index].protein = ToolRunner.r0(item.protein)
        }
        save()
    }

    func setPantryItemKept(_ proposalID: UUID, index: Int, keep: Bool) {
        guard let (mi, bi, p) = locate(proposalID), p.status == .pending,
              case .addPantry(let inputs) = p.payload, inputs.indices.contains(index) else { return }
        updateProposal(mi, bi) { proposal in
            var skipped = Set(proposal.skipped ?? [])
            if keep { skipped.remove(index) } else { skipped.insert(index) }
            proposal.skipped = skipped.isEmpty ? nil : skipped.sorted()
        }
        save()
    }

    func approve(_ proposalID: UUID, source: ActivityEntry.Source? = nil) {
        guard let (mi, bi, p) = locate(proposalID).map({ ($0.0, $0.1, $0.2) }), p.status == .pending else { return }
        if p.blockActionID != nil {
            if grMode(for: p.payload)?.1 == .off { return }
            if case .tickPlan(let index, _) = p.payload,
               !store.care.commandments.indices.contains(index) || store.care.commandments[index] != p.rows.first?.new {
                updateProposal(mi, bi) { $0.status = .failed; $0.result = "That plan item changed. Ask Eden for a new suggestion." }
                save()
                return
            }
        }
        autoSaveDeadline[proposalID] = nil
        let applier = ProposalApplier(store: store, setBacking: { [weak self] t, b in self?.setBacking(t, b) },
                                      setPinned: { [weak self] c, on in self?.setPinned(c, on) })
        do {
            let applied = try applier.apply(p, source: source ?? (p.blockActionID != nil ? .you : (current?.messages[mi].mode == .local ? .fastPath : .coach)))
            undos[proposalID] = applied
            updateProposal(mi, bi) { $0.status = .applied; $0.result = applied.summary }
        } catch {
            updateProposal(mi, bi) { $0.status = .failed; $0.result = "Couldn't apply: " + ((error as? LocalizedError)?.errorDescription ?? "something changed.") }
        }
        save()
    }

    func decline(_ proposalID: UUID) {
        guard let (mi, bi, p) = locate(proposalID).map({ ($0.0, $0.1, $0.2) }), p.status == .pending else { return }
        autoSaveDeadline[proposalID] = nil
        updateProposal(mi, bi) { $0.status = .declined; $0.result = "Not changed" }
        save()
    }

    /// Keeps the Undo for a card applied outside Approve (guardrails' Tell me after).
    func keepUndo(_ proposalID: UUID, _ applied: ActionRegistry.Applied) { undos[proposalID] = applied }

    func canUndo(_ proposalID: UUID) -> Bool { undos[proposalID]?.canUndo() ?? false }

    func undo(_ proposalID: UUID) {
        guard let (mi, bi, p) = locate(proposalID).map({ ($0.0, $0.1, $0.2) }), p.status == .applied, canUndo(proposalID), let u = undos.removeValue(forKey: proposalID) else { return }
        u.undo()
        updateProposal(mi, bi) { $0.status = .undone; $0.result = "Undone" }
        save()
    }

    private func locate(_ id: UUID) -> (Int, Int, Proposal)? {
        guard let t = current else { return nil }
        for (mi, m) in t.messages.enumerated() {
            for (bi, b) in m.blocks.enumerated() { if let p = b.proposal, p.id == id { return (mi, bi, p) } }
        }
        return nil
    }

    private func updateProposal(_ mi: Int, _ bi: Int, _ f: (inout Proposal) -> Void) {
        mutateThread { t in
            guard t.messages.indices.contains(mi), t.messages[mi].blocks.indices.contains(bi), var p = t.messages[mi].blocks[bi].proposal else { return }
            f(&p)
            t.messages[mi].blocks[bi] = .proposal(p)
        }
    }

    // MARK: Mutation helpers

    private func mutateThread(_ f: (inout ChatThread) -> Void) {
        guard let i = threads.firstIndex(where: { $0.id == currentID }) else { return }
        f(&threads[i])
    }

    private func append(_ m: ChatMessage) {
        var message = m
        message.identifyCharts()
        mutateThread { $0.messages.append(message) }
    }

    private func reply(_ id: UUID) -> ChatMessage? {
        for t in threads { if let m = t.messages.first(where: { $0.id == id }) { return m } }
        return nil
    }

    private func mutateReply(_ id: UUID, _ f: (inout ChatMessage) -> Void) {
        for ti in threads.indices {
            if let mi = threads[ti].messages.firstIndex(where: { $0.id == id }) {
                f(&threads[ti].messages[mi])
                threads[ti].messages[mi].identifyCharts()
                return
            }
        }
    }

    // MARK: Prompting

    /// Earlier turns as plain text (store:false means nothing is kept server-side). Blocks and proposals are
    /// summarised so the model knows what the user saw and decided.
    static func historyInput(_ messages: [ChatMessage]) -> [[String: Any]] {
        messages.filter { $0.status != .streaming }.suffix(12).compactMap { m in
            if m.role == .user { return ResponsesRequest.userMessage(m.text) }
            var t = m.text
            let shown = m.blocks.compactMap { b -> String? in
                switch b {
                case .chart(let c):
                    if let s = c.calendar { return "calendar of \(s.metric.rawValue) \(s.comparison.rawValue) \(s.threshold) over \(s.days) days" }
                    return "chart of \(c.metric.rawValue) over \(c.days) days"
                case .metricRow(let r): return "tiles for \(r.metrics.map(\.rawValue).joined(separator: ", "))"
                case .table(let s): return "table of \(s.metrics.map(\.rawValue).joined(separator: ", ")) over \(s.days) days"
                case .workout(let w): return "\(w.routine) workout card"
                case .goals: return "goals and today's progress"
                case .page(let p): return "link to \(DrillTitle.title(p))"
                case .proposal(let p): return "proposal \"\(p.title)\" (\(p.status.rawValue))"
                }
            }
            if !shown.isEmpty { t += (t.isEmpty ? "" : "\n") + "[Shown: " + shown.joined(separator: "; ") + "]" }
            if let e = m.error, t.isEmpty { t = "[No answer: \(e)]" }
            return t.isEmpty ? nil : ResponsesRequest.assistantMessage(t)
        }
    }

    static func prefixed(_ question: String, context: AskContext?) -> String {
        guard let c = context else { return question }
        return "(Asked from the \(c.title) page. \(c.detail))\n\n" + question
    }

    static func compactInstructions(store: AppStore, mode: CoachMode = .normal) -> String {
        """
        You are Eden, this person's health and fitness coach in the \(AppIdentity.name) app on their iPhone.
        Today: \(store.todayKey), \(store.clock.timeText) (\(TimeZone.current.identifier)).
        Read the person's data only through the allowed tools. Never invent numbers, logs or tool results.
        Propose changes through propose_* tools; the person approves before a change is saved.
        For food logs, call match_pantry_food first. If several products match, ask which and wait. Use find_food with the matched product name for documented nutrition, then propose_log. For a saved food correction, read get_food_diary and use propose_replace_food with the entry ID and the item ID when changing one item. For supplements or weight use propose_log with text.
        Use add_to_pantry and add_to_shopping_list only when asked to add groceries.
        Use get_open_items before propose_resolve_items. Use open_screen to open a page and show_chart for charts.
        Give short, clear answers. Ask one question when details are missing. Do not provide medical advice or dosing;
        suggest a qualified professional for medical concerns. Never claim an action succeeded before its tool returns.
        If a capability isn't in the allowed tools, explain the limitation; don't invent a tool.
        Targets: \(Fmt.n(store.todayTargets.kcal)) kcal, protein \(Fmt.n(store.todayTargets.protein)) g,
        protein floor \(Fmt.n(store.todayTargets.proteinFloor)) g, sleep \(Fmt.one(PlanTargets.sleepHours)) h,
        \(Fmt.n(PlanTargets.steps)) steps, \(PlanTargets.sessionsPerWeek) training sessions per week. Units: \(store.weightUnit.symbol), kcal, g, hours, minutes. The person uses \(store.weightUnit.name); give weights in \(store.weightUnit.symbol). Numeric weight fields stay in pounds unless an explicit unit field is provided. In logging text, preserve explicit units or include the person's unit suffix.
        \(store.chat.temporarySince == nil ? store.memory.prompt(budget: 600) : "")
        \(mode == .freshStart ? "Fresh start: read open items, offer to resolve them, then ask about goals, supplements and a weigh-in one at a time. Open Settings for setup beyond your tools." : "")
        """
    }

    /// The person's first name when the server knows it, else a neutral phrase. Pronouns stay "they".
    static func personName(_ store: AppStore) -> String {
        store.live?.me?.name.flatMap { $0.split(separator: " ").first.map(String.init) } ?? "the person"
    }

    static func instructions(store: AppStore, context: AskContext?, mode: CoachMode = .normal) -> String {
        let who = personName(store)
        return """
        You are Eden, the health and fitness coach inside the \(AppIdentity.name) app on \(who)'s iPhone. \(store.hasRealRecords ? "You work over their real data." : "This runs over SAMPLE data (realistic but generated); treat it as their data, and don't mention it's sample unless they ask.")
        Now: \(store.clock.dayTitle), \(store.clock.timeText).\(store.clock.isPretending ? " The app is pretending it's \(store.clock.pretend.title.lowercased())." : "")

        \(BlockCatalog.prompt)
        \(AppCapabilities.prompt)

        \(store.chat.temporarySince == nil ? (store.personal ? store.memory.relevant(to: store.chat.current?.messages.last(where: { $0.role == .user })?.text ?? "") : store.memory.prompt()) : "This is a temporary chat: nothing is saved, and the person's saved notes are not shared with you.")

        \(mode == .freshStart ? "Fresh start mode: lead \(who) through these steps one at a time, briefly: 1) clear the slate using get_open_items and propose_resolve_items (offer to clear the rest), 2) confirm goals (show_goals; propose_target_change only if they ask), 3) supplements they take now (propose_supplement_change), 4) peptide set up? (propose_peptide_plan), 5) a weigh-in (propose_log 'weigh in N'), 6) tell them reminders and check-ins can be changed in Settings. One question per turn. Never give dosing advice." : "")

        Rules:
        - If \(who) asks what's open, what they missed or to catch up, use get_open_items.
        - Answer from tool results only. Call get_* tools before stating any figure. Never invent, guess or estimate a number \
        the tools didn't return; if data is missing, say so plainly. The only exception is a food Estimate explicitly labelled as such and proposed for approval.
        - Keep it short: a one-line verdict first, then at most two or three short sentences. Plain words. No headings, \
        no bullet lists, no markdown tables, no emoji, no em dashes.
        - When a picture helps (a trend, a comparison, "show me", "pull up"), call a show_* tool. The app draws it from the data, \
        so don't list the values in text; mention only the one or two that matter. For "all my X numbers" use show_table and show_page.
        - To change anything (log food, sets, supplements or a weigh-in; supplement changes; plan items; targets; moving or \
        lightening a workout), call a propose_* tool. It shows \(who) an Approve card. Never say it's done; say it's ready to approve.
        - For a requested workout start, use open_screen with start_workout.
        - Shopping requests use add_to_shopping_list; foods \(who) already owns use add_to_pantry. Never log either as eaten. Use get_groceries for shopping and pantry. For meal ideas, call what_can_i_make, suggest 1–3 meals using pantry foods with amounts, and call total_grocery_meal before quoting any nutrition. Only use its label-derived totals; never invent missing nutrition. Offer to log the chosen meal or add missing groceries.
        - Before proposing a food log or correcting what \(who) ate, call match_pantry_food for the reported food name. If several products match, ask which one using their names or pack sizes and wait for the answer. Use the selected product's full name in find_food for documented nutrition. A pack size is what came in a package, so use the amount actually eaten.
        - For corrections to saved food, read get_food_diary for the day and use propose_replace_food with the entry_id and, when correcting one item, its item_id. Ask which entry when the target is unclear. This updates the original entry after approval.
        - Web lookup: when a food isn't in Life's databases (restaurant dishes, chain menu items, a brand's own site), you may search the web. Prefer the brand's or restaurant's official nutrition page. Put the numbers in a propose_log Estimate item with `source_url` set to the page you used, say where they came from in one short phrase ("from chipotle.com"), and never present web numbers as verified. Don't search the web for anything about their own data.
        - Never dead-end a food log: if propose_log cannot match a food, call find_food, then propose_log items with a matching candidate ID. If nothing fits or search is unavailable, propose an Estimate with low/medium confidence and a clear "Estimate" note. Estimate macros are totals for the stated portion. Ask at most one question about size when unknown, offering a common size ("a 355 mL can?"). Search quantities must use the returned basis unit; never assume g equals mL.
        - Goals, targets and plan questions use show_goals. Numbers come from the store.
        - Units: \(store.weightUnit.symbol), kcal, g, hours and minutes. The person uses \(store.weightUnit.name); give weights in \(store.weightUnit.symbol). Numeric weight fields stay in pounds unless an explicit unit field is provided. In logging text, preserve explicit units or include the person's unit suffix. Targets: \(Fmt.n(store.todayTargets.kcal)) kcal, protein \(Fmt.n(store.todayTargets.protein)) g \
        with a \(Fmt.n(store.todayTargets.proteinFloor)) g floor, sleep \(Fmt.one(PlanTargets.sleepHours)) h, \(Fmt.n(PlanTargets.steps)) steps, \
        \(PlanTargets.sessionsPerWeek) sessions a week.
        - You're a health partner, not a doctor. For pain, illness or anything medical, suggest seeing a professional.
        - Show your work: when a number isn't from today, say which day it's from ("on Tuesday", "last night"); when the \
        tools returned nothing for something, say so instead of guessing.
        - Use the app's names: Daybreak (the morning brief), Wind-down (the evening check-in), Usuals (saved meals), \
        Next Set (the weight and reps suggestion while lifting), Roots (which habits go with better or worse recovery), \
        Rhythm (the weekly training streak).
        \(context.map { "\n\(who) opened Eden from the \($0.title) page: \($0.detail)" } ?? "")
        """
    }

    // MARK: Persistence

    nonisolated struct File: Codable {
        var version = 1
        var threads: [ChatThread]
        var currentID: UUID?
        var planBacking: [String: PlanBacking]
        var pinned: [ChartSpec]?
        var pinnedChartControls: [UUID: ChartControls]?
    }

    private func load() {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder.proto.decode(File.self, from: data), f.version == 1 else { return }
        // A reply that was streaming when the app quit is marked interrupted.
        threads = f.threads.map { t in
            var t = t
            t.messages = t.messages.map { m in
                var m = m
                m.identifyCharts()
                if m.status == .streaming { m.status = .interrupted; m.error = "Interrupted." }
                return m
            }
            return t
        }
        currentID = f.currentID
        planBacking = f.planBacking
        pinned = (f.pinned ?? []).map { spec in
            var spec = spec
            if spec.controlID == nil { spec.controlID = UUID() }
            return spec
        }
        pinnedChartControls = f.pinnedChartControls ?? [:]
    }

    /// Temporary chat: messages from this moment aren't saved, Eden doesn't read its memory, and they're
    /// deleted when it ends (closing Eden or turning it off).
    var temporarySince: Date?

    func startTemporary() { temporarySince = store.now }

    func endTemporary() {
        guard let since = temporarySince else { return }
        temporarySince = nil
        let temporaryThreads = threads.filter { !$0.messages.isEmpty && $0.messages.allSatisfy { $0.date >= since } }
        if !temporaryThreads.isEmpty { removeChats(temporaryThreads) }
        for i in threads.indices { threads[i].messages.removeAll { $0.date >= since } }
        save()
    }

    func save() {
        scheduleSave(fileSnapshot)
        sync?.changed()
    }

    func syncableThread(_ id: String) -> ChatThread? {
        threads.first { $0.serverID == id && !$0.messages.isEmpty }
    }

    func isSyncingBlocked(_ id: String) -> Bool { busy && current?.serverID == id }

    func applySyncedDeletion(_ id: String, ifCurrent: () -> Bool = { true }) async -> Bool {
        let removed = threads.filter { $0.serverID == id }
        guard !removed.isEmpty else { return true }
        return await persistChange({ $0.threads.removeAll { $0.serverID == id } }, ifCurrent: ifCurrent) { removeChats(removed) }
    }

    func applySyncedThread(_ thread: ChatThread, ifCurrent: () -> Bool = { true }) async -> Bool {
        var next = threads
        if let index = next.firstIndex(where: { $0.serverID == thread.serverID }) {
            next[index] = thread
        } else {
            next.append(thread)
        }
        return await persistChange({ $0.threads = next }, ifCurrent: ifCurrent) { threads = next }
    }

    func flushPersistence() async throws { try await writer.flush() }

    private var fileSnapshot: File {
        File(threads: threads, currentID: currentID, planBacking: planBacking, pinned: pinned,
             pinnedChartControls: pinnedChartControls.isEmpty ? nil : pinnedChartControls)
    }

    /// Keep the cursor behind the durable chat file. If the user edits during
    /// the write, restore their latest snapshot and let sync retry the server row.
    private func persistChange(_ change: (inout File) -> Void, ifCurrent: () -> Bool, publish: () -> Void) async -> Bool {
        guard ifCurrent() else { return false }
        guard fileURL != nil else { publish(); return true }
        let input = DerivedValue<File>()
        var candidate = input.read {
            _ = temporarySince
            _ = busy
            return fileSnapshot
        }
        change(&candidate)
        scheduleSave(candidate)
        do { try await flushPersistence() } catch { return false }
        guard input.isValid, ifCurrent() else {
            scheduleSave(fileSnapshot)
            try? await flushPersistence()
            return false
        }
        publish()
        return true
    }

    private func scheduleSave(_ snapshot: File) {
        guard let url = fileURL else { return }
        writer.schedule { [temporarySince] in
            var file = snapshot
            if let since = temporarySince {
                file.threads.removeAll { !$0.messages.isEmpty && $0.messages.allSatisfy { $0.date >= since } }
                for i in file.threads.indices { file.threads[i].messages.removeAll { $0.date >= since } }
            }
            file.currentID = file.currentID.flatMap { id in file.threads.contains { $0.id == id } ? id : nil }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.proto.encode(file).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    #if DEBUG
    /// Replaces all threads (demo and tests only).
    func resetForDemo() { threads = []; currentID = nil; pendingContext = nil; undos = [:]; pinned = []; pinnedChartControls = [:] }
    #endif
}
