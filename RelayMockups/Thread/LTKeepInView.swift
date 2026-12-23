import SwiftUI

/// Life Next: keep a question (and its answer) on screen after something is added above it, e.g. a pin.
private struct LTKeepInViewKey: EnvironmentKey { static let defaultValue: (UUID) -> Void = { _ in } }
extension EnvironmentValues {
    var ltKeepInView: (UUID) -> Void {
        get { self[LTKeepInViewKey.self] }
        set { self[LTKeepInViewKey.self] = newValue }
    }
}
