import SwiftUI
import Observation

struct SavedView: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var specs: [BlockSpec]

    /// Never persist proposals (which contain captured data) or a chat's control identity.
    static func reusableSpecs(_ blocks: [BlockSpec], today: DayKey, engine: ChatEngine) -> [BlockSpec] {
        blocks.compactMap { block in
            switch block {
            case .proposal: return nil
            case .chart(let original):
                var spec = original.effectiveSpec(overrides: original.controlID.flatMap { engine.chartControls(for: $0) })
                spec.controlID = nil
                return .chart(spec)
            case .metricRow(var spec):
                if spec.day == today { spec.day = nil }
                return .metricRow(spec)
            case .page(var spec):
                if spec.day == today { spec.day = nil }
                return .page(spec)
            default: return block
            }
        }
    }
}

@MainActor @Observable
final class LNSavedViews {
    private(set) var views: [SavedView]
    @ObservationIgnored private let defaults: UserDefaults?
    static let key = "ln.savedViews.v1"

    init(defaults: UserDefaults? = LaunchArgs.has("--engine-demo") ? nil : .standard) {
        self.defaults = defaults
        views = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SavedView].self, from: $0) } ?? []
    }

    @discardableResult
    func save(title: String, specs: [BlockSpec]) -> SavedView? {
        let specs = specs.filter { $0.proposal == nil }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard specs.count >= 2, !title.isEmpty else { return nil }
        let view = SavedView(title: title, specs: specs)
        views.insert(view, at: 0)
        persist()
        return view
    }

    func rename(_ id: UUID, title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = views.firstIndex(where: { $0.id == id }) else { return }
        views[i].title = title
        persist()
    }

    func delete(_ id: UUID) {
        views.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(views) { defaults?.set(data, forKey: Self.key) }
    }
}

struct LNSavePageButton: View {
    var message: ChatMessage
    @Environment(AppStore.self) private var store
    @Environment(LNSavedViews.self) private var pages: LNSavedViews?
    @Environment(\.look) private var look
    @State private var naming = false
    @State private var title = ""
    @State private var savedID: UUID?

    var body: some View {
        if let pages, message.status == .complete, message.mode != .local,
           message.blocks.filter({ $0.proposal == nil }).count >= 2 {
            let saved = pages.views.contains { $0.id == savedID }
            Button {
                title = message.contextTitle ?? "My view"
                naming = true
            } label: {
                Label(saved ? "Saved in Pages" : "Save as a page", systemImage: saved ? "checkmark" : "rectangle.stack.badge.plus")
            }
            .buttonStyle(RelayButton(kind: .secondary, full: true))
            .disabled(saved)
            .alert("Save as a page", isPresented: $naming) {
                TextField("Page name", text: $title)
                Button("Cancel", role: .cancel) { }
                Button("Save") {
                    let specs = SavedView.reusableSpecs(message.blocks, today: store.todayKey, engine: store.chat)
                    savedID = pages.save(title: title, specs: specs)?.id
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: { Text("This page will update from your current data.") }
        }
    }
}

struct LNSavedPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var id: UUID
    @Environment(LNSavedViews.self) private var pages
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var title = ""

    var body: some View {
        Page(spacing: 18) {
            if let page = pages.views.first(where: { $0.id == id }) {
                DetailHeader(title: page.title, subtitle: "Live from your data").appear()
                HStack {
                    Button("Rename") { title = page.title; renaming = true }
                    Spacer()
                    Button("Delete", role: .destructive) { pages.delete(id); dismiss() }
                }
                .font(typeScale.label).foregroundStyle(look.accentInk).buttonStyle(.plain)
                ForEach(Array(page.specs.enumerated()), id: \.offset) { _, spec in
                    BlockView(block: spec)
                }
            } else { DetailHeader(title: "Page removed", subtitle: nil) }
        }
        .alert("Rename page", isPresented: $renaming) {
            TextField("Page name", text: $title)
            Button("Cancel", role: .cancel) { }
            Button("Save") { pages.rename(id, title: title) }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
