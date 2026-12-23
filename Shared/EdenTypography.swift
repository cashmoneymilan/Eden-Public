import SwiftUI

/// Scales existing design sizes from their original values at the default (Large) setting.
@propertyWrapper
struct EdenTypography: DynamicProperty {
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17
    var wrappedValue: CGFloat { bodySize / 17 }
}
