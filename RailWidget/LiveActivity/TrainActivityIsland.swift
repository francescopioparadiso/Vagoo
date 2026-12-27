import SwiftUI
import WidgetKit

// MARK: - Expanded

/// The island long-pressed open, drawn one region at a time.
///
/// The island is at most 160pt tall and keeps its top row, beside the camera,
/// whether anything is put there or not; the bottom region only starts below it. So
/// the train and the seat go in that top row, and the bottom holds just the two
/// station rows and the chips. With everything in the bottom, the chips were cut off.
struct TrainActivityIslandExpanded: View {
    enum Region { case leading, trailing, bottom }

    let context: TrainActivityContext
    let region: Region

    private let inset: CGFloat = 4
    /// The logo's own, on top of the inset: the island's curve at the top corner
    /// takes more of its left edge than the rows below.
    private let logoLeadingInset: CGFloat = 8

    private let logoHeight: CGFloat = 20
    private let numberFont: Font = .headline
    private let stationFont: Font = .subheadline
    private let chip = ChipStyle(font: .subheadline, vertical: 8, horizontal: 12)
    /// Sized to stand as tall as the logo and number beside it (~30pt).
    private let seatChip = ChipStyle(font: .subheadline, vertical: 5, horizontal: 10)

    var body: some View {
        switch region {
        case .leading: header
        case .trailing: seat
        case .bottom: journey
        }
    }

    /// Top left: the operator's mark and the train number.
    private var header: some View {
        TrainTitle(attributes: context.attributes, logoHeight: logoHeight, font: numberFont)
            .padding(.leading, inset + logoLeadingInset)
            // Offered the whole row rather than what it asks for: with no seat in the
            // trailing region the island hands this one too little, and the logo, which
            // has no width of its own to give up, was the part cut off.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Top right: the seat.
    @ViewBuilder
    private var seat: some View {
        if let ticket = context.state.shownTicket {
            SeatChip(ticket: ticket, style: seatChip)
                .padding(.trailing, inset)
                .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    /// Bottom: the two ends of the leg, then where next and which platform.
    private var journey: some View {
        VStack(alignment: .leading, spacing: 8) {
            JourneyStations(state: context.state, spacing: 4)
                .font(stationFont)

            JourneyFooter(state: context.state, isStale: context.isStale, style: chip, spacing: 8)
        }
        .padding(inset)
    }
}

// MARK: - Compact

/// The island closed, with the journey on its own: the countdown on the left, the
/// platform on the right — which stop is coming up reads before which side to walk
/// out on.
struct TrainActivityIslandCompact: View {
    enum Side { case leading, trailing }

    let context: TrainActivityContext
    let side: Side

    private let chip = ChipStyle(font: .caption, vertical: 4, horizontal: 8)

    var body: some View {
        let drawn = context.state.advanced(ifStale: context.isStale)

        switch side {
        case .leading:
            JourneyChip(background: JourneyPalette.targetBackground, foreground: JourneyPalette.target, style: chip) {
                CountdownText(target: drawn.state.targetDate, isStale: drawn.isStale)
            }
        case .trailing:
            // The island keeps this slot either way, so a missing platform holds its
            // place with a dash rather than leaving a hole that reads as a glitch.
            JourneyChip(background: JourneyPalette.platformBackground, style: chip) {
                PlatformLabel(
                    platform: Platform.isMissing(drawn.state.platform) ? "-" : drawn.state.platform,
                    isDeparture: drawn.state.isBoardingPlatform
                )
            }
        }
    }
}

// MARK: - Minimal

/// The island shared with another activity: the time left and nothing else, the
/// thing a traveller glances at most.
struct TrainActivityIslandMinimal: View {
    let context: TrainActivityContext

    private let font: Font = .caption2

    var body: some View {
        let drawn = context.state.advanced(ifStale: context.isStale)

        CountdownText(target: drawn.state.targetDate, isStale: drawn.isStale, alignment: .center)
            .font(font).fontWeight(.semibold)
            .foregroundStyle(JourneyPalette.target)
    }
}
