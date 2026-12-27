import SwiftUI

/// A train looked up by its number, which is not one of the person's own.
struct AssistantTrainRow: View {
    let train: AssistantTrain

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(train.logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 16)
                Text(verbatim: train.number)
                    .font(.headline)

                Spacer(minLength: 0)

                Text(train.delay > 0 ? "\(train.delay) min late" : "On time")
                    .font(.footnote).fontWeight(.semibold)
                    .foregroundStyle(train.delay > 0 ? Color.red : Color.green)
            }
            stop(train.origin, at: train.departure)
            stop(train.destination, at: train.arrival)
        }
        .monospacedDigit()
        .fontDesign(appFontDesign)
    }

    private func stop(_ name: String, at time: Date) -> some View {
        HStack {
            Text(name)
                .lineLimit(1)
            Spacer()
            Text(time, format: .dateTime.hour().minute())
        }
        .font(.subheadline)
    }
}
