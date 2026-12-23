import SwiftUI

// Round 2 navigation mockups (options C, D, E). Static frames rendered from the live sample store.
// Launch with `--r2 <id>`, e.g. `--r2 C-1-today`, `--r2 D-3-you`, `--r2 C-3-ask-home-glass` (the look comes from `--look`).
// ProtoRoot swaps its shell for `R2Root` when `--r2` is present; nothing else in the app changes.

enum R2Option: String { case c = "C", d = "D", e = "E" }

enum R2Tab: Hashable { case today, food, training, care, ask, you }

enum R2Dest: Hashable { case charts }

/// One frame: option letter + screen keyword (`today`, `ask-sheet`, `ask-home`, `ask`, `training`, `food`, `you`, `charts`).
struct R2Frame {
    var id: String
    var option: R2Option
    var screen: String

    static let current: R2Frame? = {
        guard let raw = LaunchArgs.value("--r2"), let first = raw.first, let opt = R2Option(rawValue: String(first).uppercased()) else { return nil }
        var parts = raw.split(separator: "-").map(String.init)
        if parts.last == "glass" { parts.removeLast() }
        // Drop the letter and the step number ("C-2-ask-sheet" → "ask-sheet").
        let screen = parts.dropFirst().drop { Int($0) != nil }.joined(separator: "-")
        return R2Frame(id: raw, option: opt, screen: screen)
    }()
}

struct R2Root: View {
    var frame: R2Frame
    var body: some View {
        switch frame.option {
        case .c: R2ShellC(frame: frame)
        case .d: R2ShellD(frame: frame)
        case .e: R2ShellE(frame: frame)
        }
    }
}

/// The orb drawn once into a bitmap so the native tab bar can show it (tab items only take images).
@MainActor enum OrbIcon {
    static func image(_ look: Look, size: CGFloat = 30) -> UIImage {
        let r = ImageRenderer(content: OrbCanvas(state: .idle, look: look, t: 2.4).frame(width: size, height: size))
        r.scale = 3
        return (r.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
    }
}
