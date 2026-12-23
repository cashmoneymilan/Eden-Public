import SwiftUI

/// "Nothing logged for lunch": uses the shared missed-meal rule. Log it opens typing for that meal; Skipped hides it for today on this phone only.
struct LBMissedLogCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    /// "yyyy-MM-dd:lunch" entries, kept on this device only. Old days are pruned on each skip.
    @AppStorage("lb.skippedMeals") private var skipped = ""

    var body: some View {
        if let meal = Self.missed(store, skipped: skipped) { card(meal) }
    }

    /// Most recent slot that meets the shared habit and deadline rule.
    static func missed(_ store: AppStore, skipped: String) -> Meal? {
        [Meal.dinner, .lunch, .breakfast].first { store.isMealMissed($0, at: store.now, skipped: skipped) }
    }

    func card(_ meal: Meal) -> some View {
        let usual = store.usualTime(meal)
        let provenance = "Eden noticed · no \(meal.title.lowercased()) logged yet"
        return VStack(alignment: .leading, spacing: 10) {
            LBProvenance(text: provenance, state: .needs)
            Panel(padding: 16) {
                Text("Nothing logged for \(meal.title.lowercased())").font(.system(size: 22, design: .serif)).foregroundStyle(look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let usual {
                    Text("You usually log \(meal.title.lowercased()) around \(Clock.time(usual)).")
                        .font(TypeScale.secondary).foregroundStyle(look.mute).padding(.top, 4)
                }
                HStack(spacing: 10) {
                    Button("Skipped") { skip(meal) }.buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button("Log it") {
                        store.capture.beginTyping(prefill: "", notice: nil, source: .food(meal))
                    }
                    .buttonStyle(RelayButton(kind: .primary, full: true))
                }
                .padding(.top, 14)
            }
        }
    }

    func skip(_ meal: Meal) {
        let day = store.todayKey
        var marks = skipped.split(separator: "|").map(String.init).filter { $0.hasPrefix(day) }
        marks.append("\(day):\(meal.rawValue)")
        withAnimation(.snappy) { skipped = marks.joined(separator: "|") }
    }
}
