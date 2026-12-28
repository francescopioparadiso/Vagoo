import SwiftUI

/// On top of the list while the mailboxes are read for what arrived since the last time.
struct EmailFetchingNewestIndicator: View {
    let title: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 8)
        .fontDesign(appFontDesign)
    }
}
