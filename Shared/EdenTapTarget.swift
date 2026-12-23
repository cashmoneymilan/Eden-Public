import SwiftUI

extension View {
    /// Expands the hit shape of a fixed-size control into the surrounding spacing.
    /// Apply after drawing its visible surface and before the button style.
    func edenTapTarget(width: CGFloat = 44, height: CGFloat = 44) -> some View {
        let horizontal = max(0, (44 - width) / 2)
        let vertical = max(0, (44 - height) / 2)
        return padding(.horizontal, horizontal)
            .padding(.vertical, vertical)
            .contentShape(Rectangle())
            .padding(.horizontal, -horizontal)
            .padding(.vertical, -vertical)
    }
}
