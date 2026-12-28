import SwiftUI
import UIKit

// What every presentation of the Live Activity is built from. The app has it too, for the
// onboarding's picture of the Lock Screen.

/// The rounded face the whole app is set in, shared by every widget and the Live Activity.
let widgetFontDesign: Font.Design = .rounded

/// Every colour the journey views use, named once.
enum JourneyPalette {
    /// The accent: the countdown and nothing else.
    static let target = Color.blue
    static let targetBackground = Color.blue.opacity(0.25)

    /// A time that has slipped, and one that has not.
    static let late = Color.red
    static let onTime = Color.green

    /// Yellow, as the platform has been everywhere in the app.
    static let platformBackground = Color.yellow.opacity(0.5)

    /// The seat, which carries no news.
    static let seatBackground = Color.gray.opacity(0.35)

    /// The Lock Screen's card: dark frosted glass. The system blurs the wallpaper only a
    /// little and offers no more (a material is drawn as plain black), so how much shows
    /// is up to this opacity: enough left to read as glass, too little to get in the
    /// way of the text, whatever the wallpaper.
    static let frost = Color(white: 0.11).opacity(0.75)
}

/// How big a chip is: its text, and the room around it.
struct ChipStyle {
    let font: Font
    let vertical: CGFloat
    let horizontal: CGFloat
    /// Between a chip's icon and its text.
    var iconSpacing: CGFloat = 4
}

/// A capsule around a word or two. Every chip here is one of these.
struct JourneyChip<Content: View>: View {
    let background: Color
    var foreground: Color = .primary
    let style: ChipStyle
    var fillsWidth: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(style.font)
            .fontDesign(widgetFontDesign)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.vertical, style.vertical)
            .padding(.horizontal, style.horizontal)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .background(background, in: Capsule())
    }
}

/// The operator's mark and the train number.
struct TrainTitle: View {
    let attributes: TrainActivityAttributes
    let logoHeight: CGFloat
    let font: Font
    var spacing: CGFloat = 8

    var body: some View {
        HStack(spacing: spacing) {
            TrainLogo(logo: attributes.logo, height: logoHeight)

            Text(attributes.number)
                .font(font).fontWeight(.semibold).fontDesign(widgetFontDesign)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
        }
    }
}

/// The passenger's coach and seat, with the same mark as in the app.
struct SeatChip: View {
    let ticket: TrainActivityAttributes.ContentState.Ticket
    let style: ChipStyle

    var body: some View {
        JourneyChip(background: JourneyPalette.seatBackground, style: style) {
            HStack(spacing: style.iconSpacing) {
                Image(systemName: "figure.seated.seatbelt")
                    .accessibilityLabel(Text("Seat"))
                Text(ticket.label)
            }
        }
    }
}

/// The two ends of the leg.
struct JourneyStations: View {
    let state: TrainActivityAttributes.ContentState
    let spacing: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            StationRow(row: state.departure, isCancelled: state.isCancelled)
            StationRow(row: state.arrival, isCancelled: state.isCancelled)
        }
    }
}

/// Where next and how long, and which platform.
struct JourneyFooter: View {
    let state: TrainActivityAttributes.ContentState
    let isStale: Bool
    let style: ChipStyle
    let spacing: CGFloat
    /// "12 Ovest" on the Lock Screen; elsewhere it is too long beside the countdown,
    /// and the number stands alone.
    var showsWholePlatform = false

    var body: some View {
        // Passing the stop it was counting to moves the chips on to the next one, with
        // no update from the app; see `ContentState.advanced(ifStale:)`.
        let drawn = state.advanced(ifStale: isStale)
        let platform = drawn.state.platform

        HStack(spacing: spacing) {
            JourneyChip(background: JourneyPalette.targetBackground, foreground: JourneyPalette.target, style: style, fillsWidth: true) {
                TargetLabel(name: drawn.state.targetName, date: drawn.state.targetDate, isStale: drawn.isStale)
            }

            if !Platform.isMissing(platform) {
                JourneyChip(background: JourneyPalette.platformBackground, style: style) {
                    PlatformLabel(
                        platform: showsWholePlatform ? platform : Platform.number(platform),
                        isDeparture: drawn.state.isBoardingPlatform
                    )
                }
                // the countdown gives way, never the platform
                .layoutPriority(1)
            }
        }
    }
}

/// "Alessandria in 20:27": where the train is heading next, and how long that is.
/// The "in" is what keeps the countdown from reading as a time of day; once the train
/// is due there it goes, and the label reads "Alessandria · Now".
struct TargetLabel: View {
    let name: String
    let date: Date
    let isStale: Bool

    var body: some View {
        HStack(spacing: 4) {
            if !name.isEmpty {
                Text(name)
                    .truncationMode(.tail)
                if isStale {
                    Text(verbatim: "·")
                } else {
                    Text("in")
                }
            }
            CountdownText(target: date, isStale: isStale)
        }
    }
}

/// The platform with an arrow up out of a departure platform, or down into an
/// arrival one — the same arrows the details view and the station board use.
struct PlatformLabel: View {
    let platform: String
    let isDeparture: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isDeparture ? "arrow.up.right" : "arrow.down.right")
            Text(verbatim: platform)
        }
        .fontWeight(.semibold)
        .monospacedDigit()
    }
}

/// One line of a journey: the station on the left, its time on the right.
///
/// The name stays the primary colour; only the time speaks for the delay — red when
/// the train is behind, green when it is not. A cancelled train shows its booked time
/// struck through, in red.
struct StationRow: View {
    let row: TrainActivityAttributes.ContentState.Row
    let isCancelled: Bool

    var body: some View {
        HStack {
            Text(row.name)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            Text(isCancelled ? row.scheduled : row.effective, format: .dateTime.hour().minute())
                .foregroundStyle((isCancelled || row.delay > 0) ? JourneyPalette.late : JourneyPalette.onTime)
                .strikethrough(isCancelled)
                .monospacedDigit()
        }
        .fontDesign(widgetFontDesign)
    }
}

/// The time left to the stop the journey is aimed at.
///
/// It has to keep running with Vagoo closed, so the system is handed the two dates
/// and counts between them itself. `Text(timerInterval:)` rather than a format style
/// with units, because the units froze: they only moved when the app pushed an
/// update. The cost is "20:27" instead of "20m 27s", which is what `TargetLabel`'s
/// "in" is for. When the target arrives the activity goes stale and this reads "Now".
struct CountdownText: View {
    let target: Date
    let isStale: Bool
    /// Where the digits sit in the room made for them. The width is fixed when the
    /// view is drawn, so once the time drops a digit it can be left a little wide;
    /// centred, that slack is split across both sides instead of piling up on the
    /// right.
    var alignment: Alignment = .leading

    /// Held at least a moment ahead of now: a backwards range traps rather than draws.
    private var interval: ClosedRange<Date> {
        let now = Date()
        return now...max(target, now.addingTimeInterval(1))
    }

    /// The widest the countdown will get, in the same number of digits.
    ///
    /// A timer text takes every point of width it is offered, which pushed the island
    /// wide open, and `fixedSize()` is the one modifier the activity's archive can't
    /// take — the whole chip came back empty. So a hidden text of the same digits
    /// makes the room and the timer is drawn over it. With no hours field ("80:12"),
    /// the width only changes with the digits in the minutes.
    private var widest: String {
        let minutes = target.timeIntervalSinceNow / 60
        if minutes >= 100 { return "000:00" }
        return minutes >= 10 ? "00:00" : "0:00"
    }

    var body: some View {
        Group {
            if isStale {
                Text("Now")
            } else {
                Text(widest)
                    .hidden()
                    .overlay(alignment: alignment) {
                        Text(timerInterval: interval, countsDown: true, showsHours: false)
                            .multilineTextAlignment(alignment == .center ? .center : .leading)
                    }
            }
        }
        .fontDesign(widgetFontDesign)
        .monospacedDigit()
        // Made smaller when it does not fit, never broken across two lines.
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// An operator's mark, sized to sit on a line of text.
///
/// The asset is named by the operator code stored on the train ("FR", "ITALO", …)
/// and lives in the widget extension's catalogue as a vector, declared 50pt tall.
/// Keep new logos at that height: the activity's archive rasterises them at their
/// declared size, and anything over 576 pixels blanks the whole activity.
struct TrainLogo: View {
    let logo: String
    var height: CGFloat = 24

    var body: some View {
        if !logo.isEmpty {
            if UIImage(named: logo) != nil {
                // By name, never `Image(uiImage:)`: that puts the decoded bitmap in
                // the archive, which is enough to stop the activity drawing at all.
                Image(logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: height)
            } else {
                // A category the app has no badge for falls back to its acronym.
                Text(logo)
                    .font(.caption).fontWeight(.bold)
                    .fontDesign(widgetFontDesign)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}
