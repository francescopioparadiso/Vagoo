import SwiftUI

/// A trip the assistant proposes: each way on its line, what it costs, and a button to keep it.
struct TripOptionCard: View {
    // MARK: - Types

    enum AddState { case idle, adding, added }

    // MARK: - Properties

    let option: TripOption
    let state: AddState
    let onAdd: () -> Void

    // MARK: - Computed

    private var title: LocalizedStringKey {
        switch option.kind {
        case .best: "Best"
        case .cheapest: "Cheapest"
        case .otherDates: "Other dates"
        }
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline).fontWeight(.semibold)

                if let saving = option.saving {
                    Text("−\(saving, format: .currency(code: "EUR"))")
                        .font(.footnote).fontWeight(.semibold)
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.green.opacity(0.15), in: .capsule)
                }

                Spacer(minLength: 0)

                if let price = option.price {
                    Text(price, format: .currency(code: "EUR"))
                        .font(.headline)
                }
            }
            .monospacedDigit()

            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(option.journeys) { journey in
                        TripJourneyRow(journey: journey)
                    }
                }

                addButton
            }
        }
        .fontDesign(appFontDesign)
        .chatCard()
    }

    // MARK: - Subviews

    private var addButton: some View {
        Button(action: onAdd) {
            ZStack {
                switch state {
                case .idle: Image(systemName: "plus")
                case .adding: ProgressView()
                case .added: Image(systemName: "checkmark")
                }
            }
            .fontWeight(.semibold)
            .foregroundStyle(state == .added ? Color.green : Color.accentColor)
            .frame(width: 44, height: 44)
            .background((state == .added ? Color.green : Color.accentColor).opacity(0.15), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(state != .idle)
        .accessibilityLabel(state == .added ? "Added" : "Add")
    }
}

/// One way of a trip: its day, its trains, when it leaves and gets there.
private struct TripJourneyRow: View {
    let journey: Solution

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(journey.departureTime, format: .dateTime.weekday().day().month())
                    .fontWeight(.medium)
                    .foregroundStyle(Color.primary)
                    .padding(.trailing, 2)

                if let first = journey.trackableSegments.first {
                    Image(first.logoAsset)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 12)
                    Text(verbatim: first.number)
                }
                if journey.changeCount > 0 {
                    Text(verbatim: "+\(journey.changeCount)")
                }
            }
            .lineLimit(1)

            HStack(spacing: 6) {
                Text(journey.departureTime, format: .dateTime.hour().minute())
                Image(systemName: "arrow.right")
                    .font(.caption2)
                    .accessibilityHidden(true)
                Text(journey.arrivalTime, format: .dateTime.hour().minute())
                Text(verbatim: "· \(journeyDuration(minutes: journey.durationMinutes))")
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(Color.primary)
        }
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
