import SwiftUI

extension DetailsView {
    /// Train, stations, delay and alerts: what the closed sheet shows.
    var details: some View {
        VStack {
            HStack(spacing: 4) {
                Image(train.logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: UIFont.preferredFont(forTextStyle: .title3).lineHeight * 0.8)

                Text(train.number)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.primary)

                Spacer()
            }
            .padding(.horizontal).padding(.top, 28)

            VStack(alignment: .leading, spacing: 4) {
                end(firstStopNoIssues.name, booked: firstStopNoIssues.dep_time_id,
                    live: firstStopNoIssues.dep_time_eff, delay: firstStopNoIssues.dep_delay)
                end(lastStopNoIssues.name, booked: lastStopNoIssues.arr_time_id,
                    live: lastStopNoIssues.arr_time_eff, delay: lastStopNoIssues.arr_delay)
            }
            .padding(.horizontal).padding(.top, 8)

            statusBar

            HStack(spacing: 16) {
                if !train.direction.isEmpty && train.direction != "--" {
                    fact("train.side.front.car", Text(train.direction))
                }
                if let routeDistanceKm, routeDistanceKm != 0 {
                    fact("point.bottomleft.forward.to.point.topright.scurvepath.fill", Text("\(routeDistanceKm) km"))
                }
                fact("clock.fill", Text(verbatim: duration))
            }

            if !train.issue.isEmpty && !train.isCancelled {
                HStack {
                    Image(systemName: "exclamationmark.bubble.fill")
                        .font(.title)

                    Text(train.issue)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.red)
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.red.opacity(0.15))
                .cornerRadius(24)
                .padding()
                .padding(.top, 24)
            }
        }
        .fontDesign(appFontDesign)
    }

    /// Where the journey starts or ends and when: the live time beside the booked one
    /// from the day of the run on.
    private func end(_ name: String, booked: Date, live: Date, delay: Int) -> some View {
        HStack {
            Text(name)
                .foregroundStyle(train.isCancelled ? Color.red : Color.primary)
                .strikethrough(train.isCancelled)

            Spacer()

            if train.isCancelled {
                clockText(booked, .red)
                    .strikethrough()
            } else if isRunDay {
                if delay != 0 {
                    clockText(booked, .secondary)
                        .strikethrough()
                }
                clockText(live, TrainStatusText.delayColor(delay))
            } else {
                clockText(booked, .primary)
            }
        }
        .font(.subheadline)
    }

    private func clockText(_ time: Date, _ color: Color) -> Text {
        Text(time.formatted(.dateTime.hour().minute()))
            .foregroundStyle(color)
            .monospacedDigit()
    }

    @ViewBuilder private var statusBar: some View {
        if train.isCancelled {
            bar(Text(train.issue), .red, background: .red)
                .padding(.vertical, 8).padding(.horizontal, 16)
        } else if Date() < firstStop.dep_time_id {
            bar(Text(TrainStatusText.departure(of: firstStop, now: Date())), .primary, background: .gray)
                .padding(.vertical, 8).padding(.horizontal, 16)
        } else if Date() > lastStop.arr_time_eff {
            let delay = lastStopNoIssues.arr_delay
            let color = TrainStatusText.delayColor(delay)

            HStack(spacing: 8) {
                bar(Text("Arrived on \(lastStopNoIssues.arr_time_eff.formatted(date: .abbreviated, time: .omitted))"), .primary, background: .gray)

                bar(delay == 0 ? Text("On time") : Text(verbatim: hoursAndMinutes(abs(delay))), color, background: color, isWide: false)
            }
            .padding(.vertical, 8).padding(.horizontal)
        } else {
            let color = TrainStatusText.delayColor(train.delay)

            bar(Text(TrainStatusText.delay(train.delay)), color, background: color)
                .padding(.vertical, 8).padding(.horizontal, 16)
        }
    }

    private func bar(_ text: Text, _ color: Color, background: Color, isWide: Bool = true) -> some View {
        text
            .font(.subheadline)
            .foregroundStyle(color)
            .padding(.vertical, 8).padding(.horizontal)
            .frame(maxWidth: isWide ? .infinity : nil)
            .background(background.opacity(0.15))
            .cornerRadius(16)
    }

    private func hoursAndMinutes(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    private func fact(_ icon: String, _ text: Text) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon)
            text
        }
        .font(.caption)
        .foregroundStyle(Color.secondary)
    }

    /// How long the journey takes: as booked until it leaves, then as it runs.
    private var duration: String {
        let first = firstStopNoIssues
        let last = lastStopNoIssues
        let isBooked = Date() < first.dep_time_id
        let minutes = Calendar.current.dateComponents(
            [.minute],
            from: isBooked ? first.dep_time_id : first.dep_time_eff,
            to: isBooked ? last.arr_time_id : last.arr_time_eff
        ).minute ?? 0
        return durationLabel(minutes: minutes)
    }
}
