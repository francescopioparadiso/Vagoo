import SwiftUI

/// The floating bar of station names shown while a station is being typed, in the
/// Add Train form and on the station board alike.
struct StationSuggestionsBar: View {
    // MARK: - Properties

    let suggestions: [StationSuggestion]
    /// Whether these are the stations around the user rather than matches for
    /// what was typed, each then marked with a location glyph.
    var isNearby: Bool = false
    let onSelect: (StationSuggestion) -> Void

    /// How much the chips fade at each end, from 0 to 1.
    @State private var fades = Fades()

    private struct Fades: Equatable {
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
    }

    // MARK: - Body

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { station in
                    Button {
                        onSelect(station)
                    } label: {
                        HStack(spacing: 6) {
                            if isNearby {
                                Image(systemName: "location.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tint)
                            }

                            Text(station.name)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .font(.subheadline).fontWeight(.medium)
                        .fontDesign(appFontDesign)
                        .frame(height: 32)
                        .padding(.vertical, 6).padding(.horizontal, 16)
                        .background(.thinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            // as far from the ends of the pill as from its top, so the round ends are concentric
            .padding(.horizontal, 4)
            .frame(maxHeight: .infinity)
        }
        // an end fades only as far as there are chips past it: the first one shows whole
        .onScrollGeometryChange(for: Fades.self) { scroll in
            func fade(_ hidden: CGFloat) -> CGFloat { min(max(hidden / 24, 0), 1) }
            return Fades(
                leading: fade(scroll.visibleRect.minX),
                trailing: fade(scroll.contentSize.width - scroll.visibleRect.maxX)
            )
        } action: { _, new in
            fades = new
        }
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        // fade the chips at the edges, masking before the glass keeps the pill solid
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(1 - fades.leading), location: 0),
                    .init(color: .black, location: 0.12),
                    .init(color: .black, location: 0.88),
                    .init(color: .black.opacity(1 - fades.trailing), location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .clipShape(.capsule)
        .glassEffect(.regular)
    }
}
