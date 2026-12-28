import SwiftUI
import CoreLocation

/// A stop as the map shows it.
struct MapStop: Identifiable, Equatable {
    let id: String
    let latitude: Double
    let longitude: Double
    let symbol: String
    let color: Color
    /// Departure from the first stop, arrival at the others.
    let time: String?
    let platform: String?
    let isCompleted: Bool
    let isCancelled: Bool
    let call: TrainEstimator.Call
    /// The train stands here now: the name says so, in place of the train.
    var hasTrain = false

    var name: String { id }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// What the map is framed on.
enum MapFraming {
    /// From the first stop to the last.
    case route
    /// From the last stop reached to the next.
    case current
    /// Wherever it was moved to.
    case free
}

/// A journey on the map: its real track, its stops, and where the train is. The button over
/// the sheet brings the whole route back once the map was moved; while the train is under
/// way, it also goes from there to the stretch the train is on.
struct TrainMapView: View {
    let stops: [MapStop]
    /// How much of the map the sheet covers, from the bottom of the screen.
    let coveredHeight: CGFloat
    /// The sheet hides the whole map: nothing has to move on it.
    let isCovered: Bool
    /// Whether the phone may be on this train: never on one browsed off a board.
    let usesLocation: Bool
    /// The map beside the list: with no stops it is on the whole country, and its buttons
    /// are together on the right, clear of the map's own label.
    var showsCountry = false
    @Binding var framing: MapFraming
    /// The screen is done sliding in.
    let isShown: Bool
    let onSelect: (MapStop) -> Void
    /// Opens the website that sells the ticket: nil when there is nothing to buy.
    let onBuy: (() -> Void)?

    /// Keeps a button 48 high concentric with the corner of the iPhone Duo's screen, 55 round.
    static let cornerInset: CGFloat = 55 - 48 / 2

    @State private var buyButtonWidth: CGFloat = 0
    @State private var legs: [TrackLeg] = []
    @State private var estimator = TrainEstimator()
    @State private var train: TrainEstimator.Place?
    /// In km/h.
    @State private var speed = 0
    /// The stop the train stands at.
    @State private var station: MapStop.ID?
    @State private var speedManager = SpeedManager()
    @State private var isRendered = false

    /// No stop is left: the line shows where the train would have gone.
    private var isCancelled: Bool { stops.allSatisfy(\.isCancelled) }

    /// The train does not call at a cancelled stop, so the line goes past it.
    private var route: [MapStop] { isCancelled ? stops : stops.filter { !$0.isCancelled } }

    /// The stops, with the one the train stands at marked.
    private var shownStops: [MapStop] {
        stops.map { stop in
            var stop = stop
            stop.hasTrain = stop.id == station
            return stop
        }
    }

    /// Where to draw the train: nowhere while it stands at a stop.
    private var trainCoordinate: CLLocationCoordinate2D? {
        guard station == nil, let train, legs.indices.contains(train.leg) else { return nil }
        return legs[train.leg].coordinate(at: train.fraction)
    }

    /// The legs behind the train by the stops reached, for when its place is not known.
    private var legsDone: Int { route.dropFirst().prefix(while: \.isCompleted).count }

    /// How many legs are behind the train: the rest of the line is faded.
    private var progress: Double { isCancelled ? 0 : train?.progress ?? Double(legsDone) }

    /// The two stops the train is between.
    private var current: [MapStop] {
        guard route.count > 1 else { return route }
        let start = min(train?.leg ?? legsDone, route.count - 2)
        return Array(route[start...start + 1])
    }

    /// With the whole route in view, the button can only lead to a train under way.
    private var leadsToTrain: Bool { framing == .route && train != nil }
    private var showsButton: Bool { framing != .route || leadsToTrain }

    var body: some View {
        RouteMap(
            stops: shownStops,
            route: route,
            isCancelled: isCancelled,
            legs: legs,
            progress: progress,
            train: trainCoordinate,
            speed: speed,
            framed: framing == .current ? current : stops,
            showsCountry: showsCountry,
            coveredHeight: coveredHeight,
            hasButton: showsButton,
            buyButtonWidth: onBuy == nil ? 0 : buyButtonWidth,
            framing: $framing,
            onSelect: onSelect,
            onRendered: { isRendered = true }
        )
        .ignoresSafeArea()
        // at first the map is in colour, and while the screen slides in it draws a bar with
        // a line under it at the top: out of sight until both are over
        .overlay {
            appBackgroundColor
                .opacity(isShown && isRendered ? 0 : 1)
                .animation(.easeOut(duration: 0.25), value: isShown && isRendered)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .task(id: isShown) {
            // with a slow network there is little to see yet, but no reason to wait
            guard isShown, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
            isRendered = true
        }
        .overlay {
            GeometryReader { geo in
                HStack {
                    if showsCountry { Spacer() }
                    if showsButton { framingButton.transition(.scale.combined(with: .opacity)) }
                    if !showsCountry { Spacer() }
                    if let onBuy { buyButton(onBuy).transition(.scale.combined(with: .opacity)) }
                }
                .animation(.smooth, value: showsButton)
                .animation(.smooth, value: onBuy == nil)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, showsCountry ? Self.cornerInset : 16)
                .padding(.bottom, showsCountry ? Self.cornerInset : max(coveredHeight - geo.safeAreaInsets.bottom, 0) + 12)
            }
            .ignoresSafeArea(edges: showsCountry ? [.bottom, .trailing] : [])
        }
        .task(id: route.map(\.id)) {
            let points = route.map(\.coordinate)
            let known = await TrainRouteService.shared.knownTracks(through: points)
            guard !Task.isCancelled else { return }
            legs = zip(points, points.dropFirst()).enumerated().map { i, ends in
                if let track = known[i] { return TrackLeg(track, isReal: true) }
                var leg = TrackLeg([ends.0, ends.1], isReal: false)
                leg.isPending = true
                return leg
            }
            guard known.count < legs.count else { return }
            await TrainRouteService.shared.findTracks(through: points) { i, track in
                guard !Task.isCancelled else { return }
                legs[i] = TrackLeg(track, isReal: true)
            }
            guard !Task.isCancelled else { return }
            // offline, or no track between them: straight from stop to stop
            for i in legs.indices { legs[i].isPending = false }
        }
        .task(id: isCovered ? nil : isCancelled ? [] : route.map(\.call)) {
            // a cancelled train is nowhere
            guard !isCancelled else {
                train = nil
                station = nil
                return
            }
            // the train moves on every two seconds, by the latest times
            while !Task.isCancelled && !isCovered {
                moveTrain()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        // the GPS is on only while the train is under way
        .onChange(of: usesLocation && train != nil, initial: true) { _, isOn in
            if isOn { speedManager.startMonitoring() } else { speedManager.stopMonitoring() }
        }
        .onDisappear { speedManager.stopMonitoring() }
    }

    private func moveTrain() {
        let calls = route.map(\.call), location = speedManager.lastLocation, now = Date.now
        train = estimator.place(calls: calls, legs: legs, location: location, now: now)
        guard let train else {
            station = nil
            return
        }
        speed = Int((estimator.speed(at: train, calls: calls, legs: legs, location: location, now: now) * 3.6).rounded())
        station = estimator.station(at: train, legs: legs, location: location, now: now).map { route[$0].id }
    }

    private var framingButton: some View {
        Button {
            HapticFeedback.tap()
            withAnimation { framing = leadsToTrain ? .current : .route }
        } label: {
            Image(systemName: leadsToTrain ? "location.viewfinder" : "point.bottomleft.forward.to.point.topright.scurvepath")
                .font(.title3)
                .fontWeight(.medium)
                .foregroundStyle(Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(leadsToTrain ? Text("Show the train") : Text("Show the whole route"))
    }

    private func buyButton(_ action: @escaping () -> Void) -> some View {
        Button {
            HapticFeedback.tap()
            action()
        } label: {
            Label("Buy", systemImage: "ticket")
                .fontWeight(.medium)
                .fontDesign(appFontDesign)
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 16)
                .frame(height: 48)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { buyButtonWidth = $0 }
    }
}
