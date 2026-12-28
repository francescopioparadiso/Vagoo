import SwiftUI
import WidgetKit

/// The journey in three bands: which train and which seat, the two ends of the leg,
/// and what is left to wait.
///
/// The system asks for this view on the Apple Watch's Smart Stack too, as the small
/// family, where it hands over to `TrainActivityWatch`.
struct TrainActivityLockScreen: View {
    let context: TrainActivityContext

    @Environment(\.activityFamily) private var family

    /// The same on every side, so the chips' round ends follow the card's corners.
    private let inset: CGFloat = 8
    /// The text is set in a little further, to line up with the chips' own.
    private let textInset: CGFloat = 4
    private let bandSpacing: CGFloat = 10

    private let logoHeight: CGFloat = 22
    private let numberFont: Font = .title3
    private let stationFont: Font = .subheadline
    private let chip = ChipStyle(font: .subheadline, vertical: 8, horizontal: 12)

    var body: some View {
        Group {
            if family == .small {
                TrainActivityWatch(context: context)
            } else {
                card
                    .activityBackgroundTint(JourneyPalette.frost)
                    .activitySystemActionForegroundColor(JourneyPalette.target)
                    // The frost is dark whatever the phone is set to, so the text on it
                    // has to stay light.
                    .environment(\.colorScheme, .dark)
            }
        }
        .widgetURL(TrainActivityLinks.journey(context.attributes))
    }

    private var card: some View {
        let state = context.state

        return VStack(spacing: bandSpacing) {
            // Header: the train, and the seat, a tap on which opens the ticket.
            HStack(spacing: 8) {
                TrainTitle(attributes: context.attributes, logoHeight: logoHeight, font: numberFont)
                    .padding(.leading, textInset)

                Spacer()

                if let ticket = state.shownTicket, let link = TrainActivityLinks.seat(context.attributes, ticket) {
                    Link(destination: link) {
                        SeatChip(ticket: ticket, style: chip)
                    }
                }
            }
            // as tall without a seat as with one
            .frame(minHeight: 34)

            JourneyStations(state: state, spacing: 4)
                .font(stationFont)
                .padding(.horizontal, textInset)

            JourneyFooter(state: context.state, isStale: context.isStale, style: chip, spacing: 8, showsWholePlatform: true)
        }
        .padding(inset)
    }
}
