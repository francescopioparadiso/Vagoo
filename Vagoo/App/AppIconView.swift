import SwiftUI

/// Vagoo's icon, drawn after `AppIcon.icon` so it is sharp at any size: the one iOS hands to
/// the app is a small picture. Black on white, white on black in dark mode, like Tapfill's.
struct AppIconView: View {
    var size: CGFloat = 120
    /// Its own when nil: a bit less than a quarter of its size.
    var radius: CGFloat?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            // the icon's black is a dark grey fading down, so it shows on a black page
            LinearGradient(colors: dark ? [Color(white: 0.13), Color(white: 0.06)] : [.white], startPoint: .top, endPoint: .bottom)
            // the train, coming in from the left: its back is past the edge
            Image(systemName: "train.side.front.car")
                .resizable()
                .foregroundStyle(dark ? Color.white : Color(white: 0.1))
                .frame(width: size * 0.877, height: size * 0.508)
                .position(x: size * 0.341, y: size * 0.5)
                .overlay {
                    // a square window as tall as the front one, cut out of it and trimmed by the edge
                    RoundedRectangle(cornerRadius: size * 0.026)
                        .frame(width: size * 0.177, height: size * 0.177)
                        .position(x: size * 0.053, y: size * 0.445)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius ?? size * 0.225, style: .continuous))
        // so the white icon stands off a white page
        .shadow(color: .black.opacity(dark ? 0.5 : 0.18), radius: size * 0.13, y: size * 0.05)
        .accessibilityHidden(true)
    }
}
