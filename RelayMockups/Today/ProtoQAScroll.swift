import SwiftUI

/// Simulator-only viewport positioning for screenshot QA; inert without --qa-scroll.
private struct ProtoQAScroll: ViewModifier {
    @State private var position = ScrollPosition()
    func body(content: Content) -> some View {
        content.scrollPosition($position)
            .task {
                guard Variant.current == .b,
                      let value = LaunchArgs.value("--qa-scroll"), let y = Double(value) else { return }
                try? await Task.sleep(for: .milliseconds(1700))
                position.scrollTo(y: y)
            }
    }
}

extension View {
    @ViewBuilder func protoQAScroll() -> some View {
#if DEBUG && targetEnvironment(simulator)
        if Variant.current == .b, LaunchArgs.value("--qa-scroll") != nil {
            modifier(ProtoQAScroll())
        } else { self }
#else
        self
#endif
    }
}
