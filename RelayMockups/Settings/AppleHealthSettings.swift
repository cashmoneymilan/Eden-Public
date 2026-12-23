import SwiftUI
import UIKit

/// What Life can read from Apple Health right now, so "Health isn't syncing" can be seen and fixed (the user,
/// 2026-10-13). iOS never tells an app which reads were refused; empty rows here are the only sign.
struct AppleHealthSettings: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var reading = false

    var body: some View {
        let h = store.healthSteps
        let steps = h.days[store.todayKey]
        let weight = h.weights.max { $0.value.at < $1.value.at }?.value
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Apple Health", detail: h.lastRead.map { "read \(Clock.time($0))" } ?? "not read yet")
            Panel(padding: 16) {
                row("figure.walk", "Steps today", steps.map { Fmt.n($0) } ?? "Nothing from Health")
                Rule().padding(.vertical, 10)
                row("scalemass", "Latest weight", weight.map { "\(store.weightUnit.show($0.lb)) · \(store.clock.relativeDay($0.at))" } ?? "None in 60 days")
                Rule().padding(.vertical, 10)
                row("applewatch", "Apple Watch workouts", h.watchWorkouts.isEmpty ? "None in 60 days" : "\(h.watchWorkouts.count) in 60 days")
                Rule().padding(.vertical, 12)
                HStack(spacing: 18) {
                    Button {
                        reading = true
                        Task { await store.refreshLive(); reading = false }
                    } label: {
                        HStack(spacing: 6) {
                            if reading { BrailleSpinner(size: 13) }
                            Text(reading ? "Reading…" : "Read Health now")
                        }
                    }
                    .disabled(reading)
                    Button("Open Health") {
                        if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) }
                    }
                    Spacer()
                }
                .buttonStyle(.plain).font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.accentInk)
            }
            Text("Empty but it's in the Health app? Allow Eden: iPhone Settings → Health → Data Access & Devices → Eden → Turn On All. For your scale, turn on Apple Health in the RENPHO app.")
                .font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func row(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(look.mute).frame(width: 22)
            Text(title).font(typeScale.body).foregroundStyle(look.ink)
            Spacer(minLength: 8)
            Text(value).font(typeScale.secondary.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
        }
    }
}
