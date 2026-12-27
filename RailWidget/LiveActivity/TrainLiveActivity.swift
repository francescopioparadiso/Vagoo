import ActivityKit
import SwiftUI
import WidgetKit

// A journey on the Lock Screen, in the Dynamic Island and on the Apple Watch's Smart
// Stack. One file per place, each with its own sizes at the top:
//
//   TrainActivityLockScreen   the Lock Screen (and, through it, the Watch)
//   TrainActivityWatch        the Watch's Smart Stack
//   TrainActivityIsland       the island: expanded, compact and minimal
//   JourneyPieces             what they are all built from
//
// What the activity carries, and the rules that decide it, are in `TrainActivity.swift`.

typealias TrainActivityContext = ActivityViewContext<TrainActivityAttributes>

// MARK: - Configuration

struct TrainLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrainActivityAttributes.self) { context in
            TrainActivityLockScreen(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                // The top row, beside the camera, is kept by the island whether it is
                // used or not, so the header and seat go there and the bottom region
                // is left the stations and the chips.
                DynamicIslandExpandedRegion(.leading) {
                    TrainActivityIslandExpanded(context: context, region: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TrainActivityIslandExpanded(context: context, region: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TrainActivityIslandExpanded(context: context, region: .bottom)
                }
            } compactLeading: {
                TrainActivityIslandCompact(context: context, side: .leading)
            } compactTrailing: {
                TrainActivityIslandCompact(context: context, side: .trailing)
            } minimal: {
                TrainActivityIslandMinimal(context: context)
            }
            .widgetURL(TrainActivityLinks.journey(context.attributes))
            .keylineTint(JourneyPalette.target)
        }
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Previews

#if DEBUG

#Preview("Lock Screen", as: .content, using: TrainActivitySample.attributes) {
    TrainLiveActivity()
} contentStates: {
    // Not departed, with a seat: counting down to boarding.
    TrainActivitySample.state(TrainActivitySample.notDeparted, ticket: TrainActivitySample.ticket)
    // Running, late, and nobody has a seat.
    TrainActivitySample.state(TrainActivitySample.delayed)
    // Past the target: the countdown reads "Now".
    TrainActivitySample.state(TrainActivitySample.arrivingNow, ticket: TrainActivitySample.ticket)
    // Long names and a platform written out.
    TrainActivitySample.state(TrainActivitySample.longNames, ticket: TrainActivitySample.ticket)
    TrainActivitySample.state(TrainActivitySample.widePlatform)
}

#Preview("Island · expanded", as: .dynamicIsland(.expanded), using: TrainActivitySample.attributes) {
    TrainLiveActivity()
} contentStates: {
    TrainActivitySample.state(TrainActivitySample.notDeparted)
    TrainActivitySample.state(TrainActivitySample.notDeparted, ticket: TrainActivitySample.ticket)
    TrainActivitySample.state(TrainActivitySample.longNames, ticket: TrainActivitySample.ticket)
}

#Preview("Island · compact", as: .dynamicIsland(.compact), using: TrainActivitySample.attributes) {
    TrainLiveActivity()
} contentStates: {
    TrainActivitySample.state(TrainActivitySample.enRoute)
    TrainActivitySample.state(TrainActivitySample.noPlatform)
}

#Preview("Island · minimal", as: .dynamicIsland(.minimal), using: TrainActivitySample.attributes) {
    TrainLiveActivity()
} contentStates: {
    TrainActivitySample.state(TrainActivitySample.enRoute)
}

#endif
