import SwiftUI

/// Settings → ChatGPT (also reachable from Coach). Explains plan usage and asks for an explicit OK before the
/// first sign-in; then shows the account, the model picker (from /v1/models) and Disconnect.
struct ChatGPTSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var confirmDisconnect = false

    var conn: ChatGPTConnection { store.chat.connection }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                DetailHeader(title: "ChatGPT", subtitle: conn.isConnected ? "Connected · Eden uses your plan" : "Not connected · Eden is scripted").appear()
                if conn.isConnected { connected } else { notConnected }
                if let issue = conn.issue {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 13))
                        Text(issue).font(TypeScale.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(look.amber)
                    .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Disconnect ChatGPT?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { Task { await conn.disconnect() } }
        } message: {
            Text("Eden goes back to scripted answers. The sign-in is revoked and removed from this iPhone. Your chats stay.")
        }
    }

    // MARK: Not connected

    @ViewBuilder var notConnected: some View {
        @Bindable var c = conn
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "What connecting does")
            Panel(padding: 16) {
                point("person.badge.key", "You sign in on OpenAI's own page. Life never sees your password.")
                Rule(inset: 34)
                point("creditcard", "Eden's answers count toward your ChatGPT plan's usage. There's no API key and no pay-as-you-go billing. If the plan's limit is reached, Eden stops and says so.")
                Rule(inset: 34)
                point("arrow.up.message", "To answer, Eden sends your question and the sample data it looks up to OpenAI, with response storage off.")
                Rule(inset: 34)
                point("lock", "The sign-in stays in this iPhone's Keychain, shared by Life A and Life B. Disconnect here any time.")
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $c.consented) {
                Text("I understand Eden will use my ChatGPT plan").font(TypeScale.body).foregroundStyle(look.ink)
            }
            .tint(look.accent)
            .padding(.horizontal, 4)
            Button {
                Task { await conn.connect() }
            } label: {
                HStack(spacing: 10) {
                    if conn.busy { BrailleSpinner(color: look.onPrimary, size: 13) }
                    Text(conn.busy ? "Waiting for ChatGPT…" : "Continue with ChatGPT")
                }
            }
            .buttonStyle(RelayButton(kind: .primary, full: true))
            .disabled(!conn.consented || conn.busy)
            .opacity(conn.consented ? 1 : 0.5)
            Text(conn.busy ? "Finish signing in on the page that opened. If it closed, tap again."
                 : "Opens OpenAI's sign-in page. When it's done you come straight back here.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
    }

    func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(look.mute).frame(width: 22)
            Text(text).font(TypeScale.secondary).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }

    // MARK: Connected

    @ViewBuilder var connected: some View {
        Panel(padding: 16) {
            Line(symbol: "checkmark.seal", symbolColor: look.good, title: conn.account?.email ?? "ChatGPT account",
                 detail: "Plan usage on · this iPhone")
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Model", detail: conn.loadingModels ? "loading" : "\(conn.models.count) available")
                Button { Task { await conn.loadModels() } } label: {
                    Text("Refresh").font(.system(size: 15)).foregroundStyle(look.accentInk)
                }
                .buttonStyle(.plain).padding(.trailing, 4).disabled(conn.loadingModels)
            }
            Panel(padding: 16) {
                if conn.models.isEmpty {
                    HStack(spacing: 10) {
                        if conn.loadingModels { BrailleSpinner(size: 13) }
                        Text(conn.loadingModels ? "Asking ChatGPT which models you can use" : "No models listed yet. Tap Refresh.")
                            .font(TypeScale.secondary).foregroundStyle(look.mute)
                    }
                    .padding(.vertical, 6)
                }
                ForEach(Array(conn.models.enumerated()), id: \.element.id) { i, m in
                    Button { conn.selectedModel = m.slug } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.displayName).font(TypeScale.body).foregroundStyle(look.ink)
                                if m.displayName != m.slug { Text(m.slug).font(TypeScale.caption).foregroundStyle(look.faint) }
                            }
                            Spacer()
                            if conn.model == m.slug {
                                Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accentInk)
                            }
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < conn.models.count - 1 { Rule() }
                }
            }
            Text("The list comes from your ChatGPT account. Eden remembers your pick.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
        Button("Disconnect ChatGPT", role: .destructive) { confirmDisconnect = true }
            .buttonStyle(RelayButton(kind: .secondary, full: true, destructive: true))
            .disabled(conn.busy)
    }
}

/// Earlier conversations, newest first. Tap to reopen; swipe to delete.
struct ThreadsView: View {
    var onOpen: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        List {
            Section {
                ForEach(store.chat.history) { t in
                    Button {
                        store.chat.open(t.id)
                        onOpen()
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.title).font(TypeScale.body).foregroundStyle(look.ink).lineLimit(2)
                                Text(detail(t)).font(TypeScale.caption).foregroundStyle(look.faint)
                            }
                            Spacer()
                            if t.id == store.chat.currentID { Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.accentInk) }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(look.rule)
                    .swipeActions { Button("Delete", role: .destructive) { store.chat.delete(t.id) } }
                }
            } header: {
                DetailHeader(title: "Chats", subtitle: "\(store.chat.history.count) on this iPhone").textCase(nil).padding(.bottom, 8)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    func detail(_ t: ChatThread) -> String {
        let n = t.messages.filter { $0.role == .user }.count
        var s = "\(store.clock.relativeDay(t.updated)) · \(n) \(n == 1 ? "question" : "questions")"
        if let c = t.context { s += " · from \(c.title)" }
        return s
    }
}
