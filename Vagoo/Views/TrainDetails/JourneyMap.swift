import SwiftUI

/// The map beside the list on a wide window, as the iPhone Duo opened out. It is always there:
/// the journey opened over the list fills it, and hears from it what was tapped.
@Observable final class JourneyMap {
    struct Content: Equatable {
        let trainID: UUID
        let stops: [MapStop]
        let canBuy: Bool
    }

    enum Request: Equatable {
        case buy, board(String)
    }

    var content: Content?
    var framing = MapFraming.route
    /// What the journey is asked to open.
    var request: Request?
}

extension EnvironmentValues {
    /// Set on a wide window only: a journey then shows its details alone.
    @Entry var journeyMap: JourneyMap? = nil
    /// The window has the Duo's strip down the right bezel, where the toolbar's buttons go.
    @Entry var hasBezelStrip = false
}

/// The map's own half of the window. With no journey open it shows the country.
struct JourneyMapColumn: View {
    @Bindable var map: JourneyMap
    /// The journey open over the list.
    let trainID: UUID?

    /// Nothing of a journey that was closed.
    private var content: JourneyMap.Content? { map.content?.trainID == trainID ? map.content : nil }

    var body: some View {
        TrainMapView(
            stops: content?.stops ?? [],
            coveredHeight: 0,
            isCovered: false,
            usesLocation: content != nil,
            showsCountry: true,
            framing: $map.framing,
            isShown: true,
            onSelect: { map.request = .board($0.name) },
            onBuy: content?.canBuy == true ? { map.request = .buy } : nil
        )
        // another journey, or none: wherever the map was moved, it frames that
        .onChange(of: trainID) { map.framing = .route }
    }
}
