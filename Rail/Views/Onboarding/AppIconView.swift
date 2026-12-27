import SwiftUI

/// Rail's icon, drawn after `Rail.icon` so it is sharp at any size: the one iOS hands to
/// the app is a small picture.
struct AppIconView: View {
    var size: CGFloat = 120
    /// Its own when nil: a bit less than a quarter of its size.
    var radius: CGFloat?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.68, green: 0, blue: 0), Color(red: 0.96, green: 0.15, blue: 0.15)], startPoint: .leading, endPoint: .trailing)
            // the blue the icon's glass lets through at the bottom
            LinearGradient(colors: [.clear, Color(red: 0.36, green: 0.42, blue: 0.75).opacity(0.75)], startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom)
            // the track: an ellipse on its side, centred on the bottom left corner
            Ellipse()
                .fill(LinearGradient(colors: [.white, Color(red: 0.46, green: 0.74, blue: 1)], startPoint: UnitPoint(x: 0.75, y: 0), endPoint: UnitPoint(x: 0.25, y: 0.6)))
                .frame(width: size * 1.76, height: size * 0.78)
                .rotationEffect(.degrees(-45))
                .position(x: size * 0.01, y: size * 0.99)
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius ?? size * 0.225, style: .continuous))
        .accessibilityHidden(true)
    }
}
