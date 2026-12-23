import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Live workout: rest timer, next set, and controls to log a set or adjust rest by 15 seconds.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockActivityView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color(red: 0.07, green: 0.07, blue: 0.08).opacity(0.88))
                .activitySystemActionForegroundColor(EW.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) { Orb(size: 16); Text(context.attributes.routine).font(.system(size: 14, weight: .semibold)) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.setLabel).font(.system(size: 12)).foregroundStyle(EW.mute)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 10) {
                            RestText(state: context.state, size: 28, alignment: .leading).frame(width: 86, alignment: .leading)
                            VStack(alignment: .center, spacing: 1) {
                                Text(context.state.exercise).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                                if let n = context.state.nextLine { Text(n).font(.system(size: 11)).foregroundStyle(EW.mute).lineLimit(1) }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        ActivityButtons()
                    }
                }
            } compactLeading: {
                HStack(spacing: 4) { Orb(size: 14); Text(short(context.state.exercise)).font(.system(size: 13, weight: .semibold)).lineLimit(1) }
            } compactTrailing: {
                RestText(state: context.state, size: 13).frame(maxWidth: 44)
            } minimal: {
                RestText(state: context.state, size: 12)
            }
            .keylineTint(EW.accentInk)
        }
    }

    func short(_ s: String) -> String { String(s.split(separator: " ").prefix(1).joined()) }
}

