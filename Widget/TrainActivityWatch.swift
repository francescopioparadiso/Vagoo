import SwiftUI
import WidgetKit

/// The journey on the Smart Stack, laid out like the expanded island: the train and
/// the seat, the two ends of the leg, then where next and which platform, all of it at
/// sizes small enough for the card.
///
/// There is no preview: Xcode has no canvas for the `.small` family, so this is
/// checked on a watch.
struct TrainActivityWatch: View {
    let context: TrainActivityContext

    // How far the content is set in: the system leaves the sides some room already,
    // but nothing above the header or below the chips.
    private let horizontalInset: CGFloat = 4
    private let verticalInset: CGFloat = 9
    /// Between the header, the stations and the chips.
    private let bandSpacing: CGFloat = 4
    /// The logo and the station rows sit a little further in than the chips, so
    /// their text lines up with the chips' own.
    private let textInset: CGFloat = 4

    private let logoHeight: CGFloat = 12
    private let numberFont: Font = .footnote
    /// Below the smallest text style, which is why it is a fixed size: the rows
    /// only need to be legible, the chips are what is read at a glance.
    private let stationFont: Font = .system(size: 11)
    private let chip = ChipStyle(font: .caption2, vertical: 3, horizontal: 6)
    private let seatChip = ChipStyle(font: .caption2, vertical: 2, horizontal: 6, iconSpacing: 2)

    var body: some View {
        VStack(alignment: .leading, spacing: bandSpacing) {
            HStack(spacing: 4) {
                TrainTitle(attributes: context.attributes, logoHeight: logoHeight, font: numberFont, spacing: 4)
                    .padding(.leading, textInset)

                Spacer(minLength: 4)

                if let ticket = context.state.shownTicket {
                    SeatChip(ticket: ticket, style: seatChip)
                }
            }

            JourneyStations(state: context.state, spacing: 1)
                .font(stationFont)
                .padding(.horizontal, textInset)

            JourneyFooter(state: context.state, isStale: context.isStale, style: chip, spacing: 4)
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, verticalInset)
    }
}
