import SwiftUI

extension DetailsView {
    // MARK: - Route

    /// The route: every stop with its times, delay chip and platform.
    var stopsSection: some View {
        let displayedStops = baseStops

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(displayedStops.count) stops")

                Spacer()

                if stops.contains(where: { !$0.is_selected }) {
                    Text("Show all stops")

                    Toggle("", isOn: $showAllStops)
                        .labelsHidden()
                        .tint(Color.accentColor)
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.secondary)

            Divider()

            LazyVStack {
                ForEach(displayedStops.indices, id: \.self) { index in
                    let stop = displayedStops[index]
                    stopRow(stop, at: stops.firstIndex { $0 === stop } ?? index)
                        .padding(.horizontal, 4).padding(.vertical, 8)
                }
            }

            HStack(spacing: 8) {
                legend("Scheduled", .blue)
                legend("Not scheduled", .orange)
                legend("Cancelled", .red)
            }
            .font(.system(size: 10))
            .fontWeight(.medium)
            .frame(maxWidth: .infinity)
            .padding(.top, 32)

            // a future journey has nothing live to report yet
            if showsLastUpdate {
                Text("Last update: \(train.last_update_time.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(8)
            }
        }
        .fontDesign(appFontDesign)
        .padding()
    }

    /// `index` is the stop's place in the whole route.
    private func stopRow(_ stop: Stop, at index: Int) -> some View {
        let style = statusStyle(of: stop)

        return HStack(spacing: 8) {
            Image(systemName: style.symbol)
                .font(isLive ? .system(size: 40) : .largeTitle)
                .foregroundStyle(style.color)

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    // the name opens that station's own board, so a stop on the way
                    // is one tap from what else calls there
                    HStack(spacing: 3) {
                        Text(stop.name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .minimumScaleFactor(0.5)

                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .font(.caption).fontWeight(.semibold)
                    .strikethrough(isCancelled(stop))
                    .foregroundStyle(textColor(of: stop))
                    .contentShape(Rectangle())
                    .onTapGesture { openBoard(of: stop) }

                    stopTimes(stop, at: index)
                        .font(.caption2)
                }

                Spacer()

                if !isCancelled(stop), isRunDay {
                    stopStatusChip(for: stop, isBoardingStop: index == firstIndex)

                    HStack(spacing: 4) {
                        Image(systemName: index == firstIndex ? "arrow.up.right" : "arrow.down.right")
                            .padding(.vertical, 8).padding(.leading)
                        Text(stop.platform)
                            .padding(.vertical, 8).padding(.trailing)
                    }
                    .frame(minWidth: 64)
                    .font(.footnote)
                    .fontWeight(.medium)
                    .background(Color.yellow.opacity(0.5))
                    .cornerRadius(16)
                }
            }
        }
    }

    /// Arrival and departure; the journey's own first and last stop have only one.
    @ViewBuilder private func stopTimes(_ stop: Stop, at index: Int) -> some View {
        if isCancelled(stop) {
            Group {
                if index == firstIndex {
                    timeLabel(stop.dep_time_id, isArrival: false)
                } else {
                    timeLabel(stop.arr_time_id, isArrival: true)
                }
            }
            .foregroundStyle(Color.red)
            .strikethrough()
        } else {
            HStack(spacing: 8) {
                if index != firstIndex && index != firstIndexNoIssues {
                    timeLabel(isLive ? stop.arr_time_eff : stop.arr_time_id, isArrival: true)
                }
                if index != lastIndex && index != lastIndexNoIssues {
                    timeLabel(isLive ? stop.dep_time_eff : stop.dep_time_id, isArrival: false)
                }
            }
            .foregroundStyle(textColor(of: stop))
        }
    }

    private func timeLabel(_ time: Date, isArrival: Bool) -> some View {
        HStack(spacing: 2) {
            Image(systemName: isArrival ? "arrow.down.right.circle.fill" : "arrow.up.right.circle.fill")
            Text(time.formatted(.dateTime.hour().minute()))
                .monospacedDigit()
        }
    }

    private func legend(_ title: LocalizedStringKey, _ color: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "circle.fill")
            Text(title)
        }
        .foregroundStyle(color)
    }

    // MARK: - Chip

    /// The trailing chip on a stop row: how late the train was, that it is standing
    /// there now, or how long until it arrives.
    ///
    /// `isBoardingStop` is the journey's own first stop rather than the train's, so a
    /// favourite joined mid-route reports its departure delay instead of an arrival
    /// it never had.
    @ViewBuilder
    private func stopStatusChip(for stop: Stop, isBoardingStop: Bool) -> some View {
        if stop.is_completed && (!stop.is_in_station || Date() >= stop.arr_time_eff) {
            let delay = isBoardingStop ? stop.dep_delay : stop.arr_delay
            chip(durationLabel(minutes: delay), TrainStatusText.delayColor(delay))
        } else if stop.is_completed {
            chip(String(localized: "At the station"), .blue)
        } else {
            let time = isBoardingStop ? stop.dep_time_eff : stop.arr_time_eff
            let parts = Calendar.current.dateComponents([.hour, .minute], from: Date(), to: time)
            let hours = abs(parts.hour ?? 0)
            let minutes = abs(parts.minute ?? 0)
            let label = hours == 0 && minutes == 0
                ? String(localized: "At the station")
                : (hours > 0 ? "\(hours)h \(minutes % 60)m" : "\(minutes)m")
            chip(label, .blue)
        }
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(color)
            .padding(.vertical, 8)
            .padding(.horizontal)
            .background(color.opacity(0.2))
            .cornerRadius(16)
    }

    // MARK: - Status

    /// "5m", "1h", "1h 20m" — used for the delay carried by a stop.
    func durationLabel(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes)m" }
        let remainder = minutes % 60
        return remainder == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(remainder)m"
    }

    func isCancelled(_ stop: Stop) -> Bool {
        stop.status == 3 || train.isCancelled
    }

    /// A stop's name in the list: red as soon as it is cancelled, orange if it
    /// was not scheduled, once the train has left.
    private func textColor(of stop: Stop) -> Color {
        if isCancelled(stop) { return .red }
        return stop.status == 2 && Date() >= firstStopNoIssues.dep_time_id ? .orange : .primary
    }

    /// A stop's symbol and colour: scheduled, not scheduled, cancelled, and whether the
    /// train has been there.
    func statusStyle(of stop: Stop) -> (symbol: String, color: Color) {
        if isCancelled(stop) { return ("xmark.circle.fill", .red) }
        if Date() < firstStopNoIssues.dep_time_id { return ("circle.dashed", .blue) }
        // 0 and 1 are regular, 2 was not scheduled
        guard (0...2).contains(stop.status) else { return ("questionmark.circle.fill", .gray) }
        let isDone = stop.is_completed && firstStop.dep_time_id < Date()
        return (isDone ? "checkmark.circle.fill" : "circle.dashed", stop.status == 2 ? .orange : .blue)
    }
}
