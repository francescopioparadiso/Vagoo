import SwiftUI

/// Where a fare sits between the cheapest and dearest currently on screen.
///
/// A three-way green/amber/red split left almost everything amber once the list
/// grew, so this is a continuous ramp quantised to 11 steps: step 0 is full
/// green, step 10 full red, with 9 shades between. Interpolating through hue
/// rather than RGB keeps the midpoints yellow and orange instead of muddy brown.
struct SolutionPriceRank {
    /// 0 for the cheapest fare on screen, 1 for the dearest.
    let position: Double

    private static let steps = 10.0

    var color: Color {
        let clamped = min(max(position, 0), 1)
        let quantised = (clamped * Self.steps).rounded() / Self.steps
        // 0.33 is green, 0.16 yellow, 0.08 orange, 0 red
        return Color(hue: 0.33 * (1 - quantised), saturation: 0.9, brightness: 0.78)
    }
}

/// One journey in the Choose Train list: the whole trip, open or not. Its trains are
/// rows of their own, shown under it.
struct SolutionRow: View {
    // MARK: - Properties

    let solution: Solution
    let isExpanded: Bool
    let priceRank: SolutionPriceRank?
    let onToggleExpanded: () -> Void

    private static let chipHeight: CGFloat = 30

    // MARK: - Computed

    private var canExpand: Bool { solution.segments.count > 1 }

    private var changesText: LocalizedStringKey {
        "\(solution.changeCount) changes"
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let first = solution.segments.first, let last = solution.segments.last {
                VStack(alignment: .leading, spacing: 8) {
                    header(first)
                    SegmentRoute(
                        origin: first.origin,
                        destination: last.destination,
                        departure: first.departureTime,
                        arrival: solution.arrivalTime
                    )
                }
                chips
            }
        }
        .fontDesign(appFontDesign)
        .padding(.vertical, 4)
    }

    // MARK: - Subviews

    private func header(_ first: SolutionSegment) -> some View {
        HStack(spacing: 8) {
            SegmentName(segment: first)

            if canExpand {
                Text("+\(solution.segments.count - 1)")
                    .font(.body).fontWeight(.regular)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if canExpand {
                // resizable + scaledToFit puts the glyph's ink in the middle of a
                // square, so rotating about the frame centre rotates about the ink
                Image(systemName: "chevron.right")
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 13, height: 13)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 44, height: 32, alignment: .trailing)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onToggleExpanded)
            }
        }
    }

    private var chips: some View {
        HStack(spacing: 8) {
            chip(systemImage: "clock", text: Text(verbatim: journeyDuration(minutes: solution.durationMinutes)))

            // the changes chip doubles as the expand target
            if solution.changeCount > 0 {
                chip(systemImage: "tram.fill", text: Text(changesText))
                    .contentShape(Capsule())
                    .onTapGesture { if canExpand { onToggleExpanded() } }
            }

            Spacer(minLength: 0)

            if let price = solution.price {
                let tint = priceRank?.color ?? .secondary
                Text("\(solution.currency) \(price, format: .number.precision(.fractionLength(2)))")
                    .font(.footnote).fontWeight(.semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 12)
                    .frame(height: Self.chipHeight)
                    .background(tint.opacity(0.15), in: Capsule())
            }
        }
    }

    private func chip(systemImage: String, text: Text) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
            text
        }
        .font(.footnote).fontWeight(.semibold)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 12)
        .frame(height: Self.chipHeight)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

/// One train of an open journey, under the time there is to change onto it.
struct SolutionLegRow: View {
    let solution: Solution
    let index: Int

    var body: some View {
        let segment = solution.segments[index]

        VStack(alignment: .leading, spacing: 16) {
            if index > 0 {
                ConnectionDivider(minutes: minutesBetween(solution.segments[index - 1].arrivalTime, segment.departureTime))
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SegmentName(segment: segment)
                    Spacer(minLength: 0)
                    detail(segment)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                SegmentRoute(
                    origin: segment.origin,
                    destination: segment.destination,
                    departure: segment.departureTime,
                    arrival: segment.arrivalTime
                )
            }
        }
        .fontDesign(appFontDesign)
        .padding(.vertical, 4)
    }

    /// How long it takes and, with a ticket of its own, what it costs.
    private func detail(_ segment: SolutionSegment) -> Text {
        let duration = journeyDuration(minutes: minutesBetween(segment.departureTime, segment.arrivalTime))
        // a single ticket for all of it is already on the row above
        guard solution.ticketFares.count > 1, let price = solution.ticketFares[index] else { return Text(verbatim: duration) }
        return Text(verbatim: "\(duration) · \(solution.currency) \(price.formatted(.number.precision(.fractionLength(2))))")
    }

    private func minutesBetween(_ start: Date, _ end: Date) -> Int {
        max(0, Int(end.timeIntervalSince(start)) / 60)
    }
}

/// The logo and the number of a train.
private struct SegmentName: View {
    let segment: SolutionSegment

    var body: some View {
        HStack(spacing: 8) {
            if segment.isUntracked {
                Image(systemName: "tram.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            } else if segment.isBus {
                Image(systemName: "bus.fill")
                    .font(.title3)
                    .foregroundStyle(Color.blue)
            } else {
                Image(segment.logoAsset)
                    .resizable()
                    .scaledToFit()
                    .frame(height: UIFont.preferredFont(forTextStyle: .title3).lineHeight * 0.8)
            }

            label
                .font(.headline).fontWeight(.semibold)
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }

    private var label: Text {
        if segment.isUntracked { return Text("Transfer") }
        return segment.number.isEmpty ? Text("Bus") : Text(verbatim: segment.number)
    }

    private var tint: Color {
        if segment.isUntracked { return .secondary }
        return segment.isBus ? .blue : .primary
    }
}

private struct SegmentRoute: View {
    let origin: String
    let destination: String
    let departure: Date
    let arrival: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            line(origin, departure)
            line(destination, arrival)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private func line(_ station: String, _ time: Date) -> some View {
        HStack {
            Text(station)
            Spacer(minLength: 12)
            Text(time.formatted(Date.FormatStyle.dateTime.hour().minute()))
                .monospacedDigit()
        }
    }
}
