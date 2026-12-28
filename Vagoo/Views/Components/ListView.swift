import SwiftUI
import CoreData

struct ListView: View {
    // MARK: - Properties

    let train: Train
    let stops: [Stop]
    let summary: StopSummary
    var now: Date = Date()

    /// The train named in the header, when it isn't `train`: a folded journey is
    /// headed by its first train while the one under way speaks for the rest.
    var headerTrain: Train? = nil
    /// The trains after the first in a folded journey, shown as "+2" beside it.
    var extraCount: Int = 0
    var isExpanded: Bool = false
    /// Set on a journey's lead row, which then carries the chevron that folds it.
    var onToggleExpanded: (() -> Void)? = nil

    // MARK: - Body

    var body: some View {
        if now < summary.lastNoIssues.arr_time_eff {
            ongoing
        } else if now >= summary.last.arr_time_eff {
            arrived
        }
    }

    // MARK: - Subviews

    private var ongoing: some View {
        VStack(spacing: 8) {
            header
                .padding(.horizontal, 16).padding(.top, 8)

            ends(isRunning: now >= stops.first?.dep_time_id ?? now)
                .padding(.horizontal, 16)

            if train.isCancelled {
                cancelledBar(verticalPadding: 8)
                    .padding(.bottom, 8).padding(.horizontal, 12)
            } else if now < summary.firstNoIssues.dep_time_id {
                let showsPlatform = (hasLeft || Calendar.current.isDate(summary.first.dep_time_id, inSameDayAs: now))
                    && summary.first.platform != "-"

                statusBar(
                    text: TrainStatusText.departure(of: summary.first, now: now),
                    tint: .primary,
                    background: .gray,
                    platform: showsPlatform ? summary.first.platform : nil,
                    platformIcon: "arrow.up.right"
                )
            } else {
                let color = TrainStatusText.delayColor(train.delay)

                statusBar(
                    text: TrainStatusText.delay(train.delay),
                    tint: color,
                    background: color,
                    platform: summary.last.platform == "-" ? nil : summary.last.platform,
                    platformIcon: "arrow.down.right"
                )
            }
        }
    }

    private var arrived: some View {
        HStack {
            // same calendar badge as the tickets fetched from email
            DepartureCalendarBadge(date: summary.lastNoIssues.arr_time_eff, fillsHeight: true)
                .padding(.leading, 12)
                .padding(.vertical, 8)

            VStack(spacing: 8) {
                header
                    .padding(.leading, 4).padding(.trailing, 16).padding(.top, 8)

                ends(isRunning: hasLeft)
                    .padding(.leading, 4).padding(.trailing, 16)

                // no delay chip here: the arrival time above is already tinted by the delay
                if train.isCancelled {
                    cancelledBar(verticalPadding: 6)
                        .padding(.trailing, 12)
                }
            }
            .padding(.vertical, 4)
            .padding(.bottom, 8)
        }
    }

    /// The train has left the station this person boards at.
    private var hasLeft: Bool { now >= summary.first.dep_time_id }

    /// Departure and arrival with their times. `isRunning` once a delay is worth showing.
    private func ends(isRunning: Bool) -> some View {
        let first = summary.firstNoIssues
        let last = summary.lastNoIssues

        return VStack(alignment: .leading, spacing: 4) {
            end(first.name, booked: first.dep_time_id, live: first.dep_time_eff,
                onTime: first.dep_time_id, delay: first.dep_delay, isRunning: isRunning)
            end(last.name, booked: last.arr_time_id, live: last.arr_time_eff,
                onTime: last.arr_time_eff, delay: last.arr_delay, isRunning: isRunning)
        }
    }

    private func end(_ name: String, booked: Date, live: Date, onTime: Date, delay: Int, isRunning: Bool) -> some View {
        let (time, color): (Date, Color) =
            if train.isCancelled { (live, .red) }
            else if isRunning && delay != 0 { (live, TrainStatusText.delayColor(delay)) }
            else if hasLeft && delay == 0 { (onTime, .green) }
            else { (booked, .primary) }

        return HStack {
            Text(name)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.5)

            Spacer()

            Text(time.formatted(.dateTime.hour().minute()))
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .font(.subheadline)
        .fontDesign(appFontDesign)
    }

    private func cancelledBar(verticalPadding: CGFloat) -> some View {
        Text(train.issue)
            .font(.subheadline)
            .fontDesign(appFontDesign)
            .foregroundStyle(Color.red)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity)
            .background(Color.red.opacity(0.15))
            .cornerRadius(16)
    }

    private var header: some View {
        let headed = headerTrain ?? train

        return HStack(spacing: 4) {
            Image(headed.logo)
                .resizable()
                .scaledToFit()
                .frame(height: UIFont.preferredFont(forTextStyle: .title3).lineHeight * 0.8)

            Text(headed.number)
                .font(.title3)
                .fontDesign(appFontDesign)
                .fontWeight(.semibold)
                .foregroundStyle(Color.primary)

            if extraCount > 0 && !isExpanded {
                Text("+\(extraCount)")
                    .font(.body)
                    .fontDesign(appFontDesign)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .transition(.opacity)
            }

            Spacer()

            if let onToggleExpanded {
                // the same chevron as the Choose Train rows, turning down once open
                Button(action: onToggleExpanded) {
                    Image(systemName: "chevron.right")
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .frame(width: 13, height: 13)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(.smooth, value: isExpanded)
                        .frame(width: 44, alignment: .trailing)
                        // a target taller than the header line, without making it taller
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .padding(.vertical, -10)
                }
                // its own tap inside the row, which otherwise opens the train
                .buttonStyle(.borderless)
                .accessibilityLabel(isExpanded ? "Collapse" : "Expand")
            }
        }
    }

    // full-width status bar, with the platform kept alongside it in its own yellow chip
    private func statusBar(
        text: LocalizedStringKey,
        tint: Color,
        background: Color,
        platform: String?,
        platformIcon: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.subheadline)
                .fontDesign(appFontDesign)
                .foregroundStyle(tint)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(background.opacity(0.15))
                .cornerRadius(16)

            if let platform {
                HStack(spacing: 4) {
                    Image(systemName: platformIcon)
                    Text(platform)
                        .fontDesign(appFontDesign)
                }
                .font(.subheadline)
                .fontWeight(.medium)
                .padding(.vertical, 8).padding(.horizontal, 12)
                .background(Color.yellow.opacity(0.5))
                .cornerRadius(16)
            }
        }
        .padding(.bottom, 8).padding(.horizontal, 12)
    }
}
