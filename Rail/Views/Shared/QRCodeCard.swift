import SwiftUI

/// The QR code in the seat and pass forms: as wide as the row, on white so it scans.
struct QRCodeCard: View {
    let image: UIImage

    /// The same on every side, around the card and inside it.
    static let padding: CGFloat = 16

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .padding(Self.padding)
            .frame(maxWidth: .infinity)
            .background(Color.white)
            // the row's own curve, less the padding around the card
            .clipShape(ConcentricRectangle(corners: .concentric, isUniform: true))
    }
}
