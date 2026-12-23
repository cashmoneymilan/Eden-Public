import SwiftUI

/// Tonight's check-in: a 1–5 score per kind plus a note, saved through the action registry. Words heard earlier
/// (voice feelings in the draft) prefill the scores. Once saved, the block shows what was saved.
struct LBCheckInBlock: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var scores: [CheckKind: Int] = [:]
    @State private var note = ""
    @State private var prefilled = false

    var body: some View {
        if let saved = store.care.checkIn(on: store.todayKey) {
            savedView(saved)
        } else {
            form
        }
    }

    var draft: CheckIn? { store.care.draft?.day == store.todayKey ? store.care.draft : nil }

    // MARK: Form

    var form: some View {
        Panel(padding: 16) {
            header(detail: store.clock.timeText)
            VStack(spacing: 0) {
                ForEach(Array(CheckKind.allCases.enumerated()), id: \.element) { i, kind in
                    scoreRow(kind)
                    if i < CheckKind.allCases.count - 1 { Rule() }
                }
            }
            .padding(.top, 8)
            TextField("Note", text: $note, axis: .vertical)
                .font(TypeScale.secondary).foregroundStyle(look.ink).lineLimit(1...4)
                .padding(.horizontal, 12).padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(look.raise))
                .padding(.top, 12)
            Button("Save check-in", action: save)
                .buttonStyle(RelayButton(kind: scores.isEmpty ? .secondary : .accent, full: true))
                .disabled(scores.isEmpty)
                .padding(.top, 14)
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.accent.opacity(0.35)))
        .onAppear(perform: prefill)
    }

    func header(detail: String) -> some View {
        HStack(spacing: 10) {
            OrbView(state: .idle, size: 26)
            Text("Evening check-in").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
            Spacer()
            Text(detail).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
        }
    }

    func scoreRow(_ kind: CheckKind) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 15)).foregroundStyle(look.ink)
                if let q = draft?.score(kind)?.quote, draft?.score(kind)?.value == scores[kind] {
                    Text("“\(q)”").font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { v in
                    let on = scores[kind] == v
                    Button {
                        withAnimation(.snappy) { scores[kind] = on ? nil : v }
                    } label: {
                        Text("\(v)").font(.system(size: 14, weight: on ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(on ? look.onAccent : look.mute)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(on ? look.accent : Color.clear))
                            .overlay(Circle().strokeBorder(on ? Color.clear : look.track, lineWidth: 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(kind.title) \(v) of 5")
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
        }
        .padding(.vertical, 9)
    }

    func prefill() {
        guard !prefilled else { return }
        prefilled = true
        for s in draft?.scores ?? [] { scores[s.kind] = s.value }
        if let n = draft?.note, note.isEmpty { note = n }
    }

    func save() {
        let list = CheckKind.allCases.compactMap { k -> CheckScore? in
            guard let v = scores[k] else { return nil }
            let heard = draft?.score(k)
            return CheckScore(kind: k, value: v, quote: heard?.value == v ? heard?.quote : nil)
        }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation(.snappy) { _ = store.chat.perform(.saveCheckIn(scores: list, note: text.isEmpty ? nil : text)) }
    }

    // MARK: Saved

    func savedView(_ saved: CheckIn) -> some View {
        let c = Self.unpacked(saved)
        return Panel(padding: 16) {
            header(detail: "saved \(Clock.time(c.time))")
            VStack(spacing: 0) {
                let kinds = CheckKind.allCases.filter { c.score($0) != nil }
                ForEach(Array(kinds.enumerated()), id: \.element) { i, k in
                    let s = c.score(k)!
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(k.title).font(.system(size: 15)).foregroundStyle(look.ink)
                            if let q = s.quote { Text("“\(q)”").font(TypeScale.caption).foregroundStyle(look.faint).lineLimit(1) }
                        }
                        Spacer()
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(s.value)").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                            Text("/ 5").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        }
                    }
                    .padding(.vertical, 9)
                    if i < kinds.count - 1 { Rule() }
                }
            }
            .padding(.top, 8)
            if let n = c.note, !n.isEmpty {
                Text(n).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
        }
    }
}

extension LBCheckInBlock {
    /// The server keeps only energy, mood and soreness as fields; sleep and stress (and any heard words) travel in the
    /// note as "Sleep 4/5 (slept badly)" lines. This puts those lines back as scores so all five rows read the same,
    /// and leaves the rest of the note as the note.
    static func unpacked(_ c: CheckIn) -> CheckIn {
        guard let note = c.note, !note.isEmpty else { return c }
        var out = c
        var rest: [String] = []
        for raw in note.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let s = scoreLine(line) {
                if let i = out.scores.firstIndex(where: { $0.kind == s.kind }) {
                    if out.scores[i].quote == nil { out.scores[i].quote = s.quote }
                } else {
                    out.scores.append(s)
                }
            } else if !line.isEmpty {
                rest.append(line)
            }
        }
        out.note = rest.isEmpty ? nil : rest.joined(separator: "\n")
        return out
    }

    /// "Stress 3/5" or "Sleep 4/5 (slept badly)" → a score; anything else → nil.
    static func scoreLine(_ line: String) -> CheckScore? {
        guard let m = line.wholeMatch(of: /(?i)([a-z]+)\s+([1-5])\s*\/\s*5(?:\s*\((.*)\))?/),
              let kind = CheckKind(rawValue: String(m.1).lowercased()), let v = Int(m.2) else { return nil }
        let quote = m.3.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
        return CheckScore(kind: kind, value: v, quote: quote)
    }
}
