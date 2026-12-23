import SwiftUI

struct CoachEnginePicker: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    static let caption = "Apple runs on this iPhone or in Apple's private cloud; your data isn't stored by Apple or Life's server for these replies. ChatGPT uses your own ChatGPT plan."

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Panel(padding: 16) {
                    ForEach(Array(CoachEngine.allCases.enumerated()), id: \.element) { index, engine in
                        Button { store.settings.coachEngine = engine } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(engine.title).font(typeScale.body).foregroundStyle(look.ink)
                                    Text(status(engine)).font(typeScale.label).foregroundStyle(look.mute)
                                }
                                Spacer()
                                if store.settings.coachEngine == engine {
                                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(look.accentInk)
                                }
                            }
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(store.settings.coachEngine == engine ? .isSelected : [])
                        if index < CoachEngine.allCases.count - 1 { Rule() }
                    }
                }
                Text(Self.caption).font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .navigationTitle("Eden runs on")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ engine: CoachEngine) -> String {
        let connected = store.chat.connection.isConnected
        let onDevice = AppleTransport.isAvailable(.onDevice)
        let cloud = AppleTransport.isAvailable(.privateCloud)
        switch engine {
        case .auto:
            return engine.resolved(chatGPTConnected: connected, onDeviceAvailable: onDevice,
                                   privateCloudAvailable: cloud)?.title ?? "Not on this iPhone"
        case .chatgpt: return connected ? "Connected" : "Not connected"
        case .appleOnDevice: return onDevice ? "Available" : "Not on this iPhone"
        case .applePrivateCloud: return cloud ? "Available" : "Not available to Life yet"
        }
    }
}
