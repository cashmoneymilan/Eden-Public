import SwiftUI

/// Settings → Eden → What Eden remembers. Add, edit and delete the facts Eden reads before every answer.
/// Every change goes through `store.chat.perform(.memory)`, so it lands in What Eden did with Undo.
struct MemoryPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @AppStorage("eden.learn") private var learning = true
    @State private var draft = ""
    @State private var kind: MemoryItem.Kind = .goal
    @State private var editing: MemoryItem?
    @FocusState private var addFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                DetailHeader(title: "What Eden remembers",
                             subtitle: memorySubtitle).appear()
                if store.personal { Toggle("Learn preferences automatically", isOn: $learning) }
                addPanel
                if store.memory.items.isEmpty {
                    Text("Tell Eden things that should always shape its advice: a goal date, an injury, your training days, foods you avoid. You can also say \"remember that…\" in a conversation.")
                        .font(typeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                ForEach(MemoryItem.Kind.allCases) { k in
                    let items = store.memory.items.filter { $0.kind == k }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: k.title)
                            Panel(padding: 16) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                    row(item)
                                    if i < items.count - 1 { Rule(inset: 34) }
                                }
                            }
                        }
                    }
                }
                Text("Stays on this iPhone. Eden only adds something after you approve it, and every change shows in What Eden did with Undo.")
                    .font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { item in
            MemoryEditSheet(item: item) { text, kind in
                store.chat.perform(.memory(.edit(id: item.id, text: text, kind: kind)))
            }
            .presentationDetents([.medium])
        }
    }

    /// Eden reads as many whole items as fit (most important kinds first); say so when some are left out.
    private var memorySubtitle: String {
        let n = store.memory.items.count
        guard n > 0 else { return "Nothing yet" }
        let read = store.memory.readCount(budget: 2_000)
        return read < n ? "Eden reads the first \(read) of \(n) · health and goals first" : "\(n) thing\(n == 1 ? "" : "s") · read before every answer"
    }

    private var addPanel: some View {
        Panel(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Something Eden should know", text: $draft, axis: .vertical)
                    .font(typeScale.body).foregroundStyle(look.ink).lineLimit(1...4)
                    .focused($addFocused).submitLabel(.done)
                    .onSubmit(add)
                HStack {
                    Menu {
                        Picker("Kind", selection: $kind) {
                            ForEach(MemoryItem.Kind.allCases) { Label($0.singular, systemImage: $0.symbol).tag($0) }
                        }
                    } label: {
                        Label(kind.singular, systemImage: kind.symbol).font(typeScale.label).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Button("Remember", action: add)
                        .font(.system(size: 15 * fontScale, weight: .semibold)).foregroundStyle(look.accentInk)
                        .disabled(EdenMemory.clean(draft) == nil)
                }
            }
        }
    }

    private func row(_ item: MemoryItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: item.kind.symbol).font(.system(size: 14)).foregroundStyle(look.mute).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.text).font(typeScale.body).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                Text((item.byEden ? "Added by Eden · " : "") + Clock.format(item.added, "d MMM"))
                    .font(typeScale.caption).foregroundStyle(look.faint)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Edit", systemImage: "pencil") { editing = item }
                Button("Forget", systemImage: "trash", role: .destructive) { store.chat.perform(.memory(.remove(item.id))) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(look.mute).frame(width: 32, height: 32).edenTapTarget(width: 32, height: 32)
            }
            .accessibilityLabel("Options for \(item.text)")
        }
        .padding(.vertical, 8)
    }

    private func add() {
        guard let text = EdenMemory.clean(draft) else { return }
        store.chat.perform(.memory(.add(MemoryItem(text: text, kind: kind, added: store.now))))
        draft = ""
        addFocused = false
    }
}

private struct MemoryEditSheet: View {
    var item: MemoryItem
    var save: (String, MemoryItem.Kind) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @State private var text = ""
    @State private var kind: MemoryItem.Kind = .other

    var body: some View {
        NavigationStack {
            Form {
                TextField("What Eden should know", text: $text, axis: .vertical).lineLimit(2...6)
                Picker("Kind", selection: $kind) {
                    ForEach(MemoryItem.Kind.allCases) { Text($0.singular).tag($0) }
                }
            }
            .navigationTitle("Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let t = EdenMemory.clean(text) { save(t, kind) }
                        dismiss()
                    }
                    .disabled(EdenMemory.clean(text) == nil)
                }
            }
        }
        .onAppear { text = item.text; kind = item.kind }
    }
}
