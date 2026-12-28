import SwiftUI
import MapKit

/// Apple's map without its colours, so the line, the stops and the train are all that has
/// any. It is a `MKMapView` because SwiftUI's `Map` cannot blend an overlay into the map.
struct RouteMap: UIViewRepresentable {
    let stops: [MapStop]
    /// The stops the line goes through, one more than its legs.
    let route: [MapStop]
    /// The whole train is: its line is red.
    let isCancelled: Bool
    let legs: [TrackLeg]
    /// How many legs are behind the train.
    let progress: Double
    let train: CLLocationCoordinate2D?
    let speed: Int
    /// The stops to keep in view.
    let framed: [MapStop]
    /// With none of them, the whole country is.
    let showsCountry: Bool
    let coveredHeight: CGFloat
    /// The button over the sheet is there, at the left.
    let hasButton: Bool
    /// The one at the right, 0 without it.
    let buyButtonWidth: CGFloat
    @Binding var framing: MapFraming
    let onSelect: (MapStop) -> Void
    /// All that is in view is drawn.
    let onRendered: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> SizedMapView {
        let map = SizedMapView()
        map.delegate = context.coordinator
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.showsCompass = false
        // over the whole world: blended by saturation, a gray takes the colour out of the map
        let world = MKMapRect.world
        let corners = [MKMapPoint(x: world.minX, y: world.minY), MKMapPoint(x: world.maxX, y: world.minY),
                       MKMapPoint(x: world.maxX, y: world.maxY), MKMapPoint(x: world.minX, y: world.maxY)]
        map.addOverlay(MKPolygon(points: corners, count: corners.count), level: .aboveLabels)
        let doubleTap = UITapGestureRecognizer()
        doubleTap.numberOfTapsRequired = 2
        for recognizer in [UIPanGestureRecognizer(), UIPinchGestureRecognizer(), doubleTap] {
            recognizer.addTarget(context.coordinator, action: #selector(Coordinator.mapMoved))
            recognizer.delegate = context.coordinator
            map.addGestureRecognizer(recognizer)
        }
        map.onResize = { [weak coordinator = context.coordinator, weak map] in
            if let map { coordinator?.frame(map, animated: false) }
        }
        return map
    }

    func updateUIView(_ map: SizedMapView, context: Context) {
        context.coordinator.update(map, with: self)
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        private var parent: RouteMap
        private var stops: [StopAnnotation] = []
        private var lines: [LegLine] = []
        /// Whether the lines were drawn for a cancelled train.
        private var areLinesCancelled = false
        private var renderers: [ObjectIdentifier: MKPolylineRenderer] = [:]
        /// The radius on screen of each stop's circle.
        private var radii: [String: CGFloat] = [:]
        private let train = MKPointAnnotation()
        private var isTrainShown = false
        /// What was in view when the names were last arranged.
        private var arranged = MKMapRect.null
        /// What was last framed: nothing yet at first, empty once the map is moved.
        private var lastFrame: [String]?

        init(_ parent: RouteMap) { self.parent = parent }

        func update(_ map: SizedMapView, with new: RouteMap) {
            parent = new
            updateStops(on: map)
            updateLines(on: map)
            updateTrain(on: map)
            frame(map, animated: !UIAccessibility.isReduceMotionEnabled)
        }

        private func updateStops(on map: MKMapView) {
            if stops.map(\.stop.id) != parent.stops.map(\.id) {
                map.removeAnnotations(stops)
                stops = parent.stops.map { StopAnnotation(stop: $0) }
                map.addAnnotations(stops)
                arrangeNames(on: map)
            } else if stops.map(\.stop) != parent.stops {
                for (annotation, stop) in zip(stops, parent.stops) where annotation.stop != stop {
                    annotation.stop = stop
                    (map.view(for: annotation) as? StopAnnotationView)?.show(stop)
                }
                arrangeNames(on: map)
            }
        }

        private func updateLines(on map: MKMapView) {
            let old = lines
            // cancelled while on screen: all of them again, in the other colour
            let kept = areLinesCancelled == parent.isCancelled ? old : []
            areLinesCancelled = parent.isCancelled
            // each leg is a faded line with the part behind the train over it, drawn once
            // its real track is there
            lines = parent.legs.enumerated().map { i, leg in
                kept.indices.contains(i) && kept[i].matches(leg) ? kept[i] : LegLine(leg)
            }
            for line in old where !lines.contains(where: { $0 === line }) {
                map.removeOverlays(line.overlays)
                line.overlays.forEach { renderers[ObjectIdentifier($0)] = nil }
            }
            for line in lines where !old.contains(where: { $0 === line }) {
                map.addOverlays(line.overlays, level: .aboveLabels)
            }
            strokeLines(on: map)
        }

        /// Draws each leg from the edge of a stop's circle to the edge of the next, which are
        /// see-through, and the part of it behind the train in full colour.
        private func strokeLines(on map: MKMapView) {
            let route = parent.route
            let scale = map.bounds.width / map.visibleMapRect.width
            for (i, line) in lines.enumerated() where route.indices.contains(i + 1) {
                let length = max(line.length * scale, 1)
                // a leg shorter than its circles keeps some of its line
                let start = min((radii[route[i].id] ?? 0) / length, 0.35)
                let end = 1 - min((radii[route[i + 1].id] ?? 0) / length, 0.35)
                let done = min(max(parent.progress - Double(i), 0), 1)
                stroke(line.ahead, from: start, to: end, length: length)
                stroke(line.done, from: start, to: max(min(done, end), start), length: length)
            }
        }

        private func stroke(_ line: MKPolyline, from start: CGFloat, to end: CGFloat, length: CGFloat) {
            // drawing it again is costly: only for a change that shows, of half a point
            guard let renderer = renderers[ObjectIdentifier(line)],
                  max(abs(renderer.strokeStart - start), abs(renderer.strokeEnd - end)) * length > 0.5 else { return }
            renderer.strokeStart = start
            renderer.strokeEnd = end
            // nothing to show: a line of no length would still leave its round end
            renderer.alpha = end > start ? 1 : 0
            renderer.setNeedsDisplay()
        }

        private func updateTrain(on map: MKMapView) {
            guard let place = parent.train else {
                guard isTrainShown else { return }
                map.removeAnnotation(train)
                isTrainShown = false
                // the names take back its room
                arrangeNames(on: map)
                return
            }
            (map.view(for: train) as? TrainAnnotationView)?.show(speed: parent.speed)
            if isTrainShown {
                // over the whole route it takes a while to move by a point: until then it rests
                let from = map.convert(train.coordinate, toPointTo: map), to = map.convert(place, toPointTo: map)
                guard hypot(to.x - from.x, to.y - from.y) >= 1 else { return }
                // as long as the wait for the next place, so it glides
                UIView.animate(withDuration: 2, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
                    self.train.coordinate = place
                }
                // the names make way for it
                arrangeNames(on: map)
            } else {
                train.coordinate = place
                map.addAnnotation(train)
                isTrainShown = true
            }
        }

        // MARK: Framing

        /// The corners of Italy, from the Aosta Valley to Lampedusa and Otranto.
        private static let country = [CLLocationCoordinate2D(latitude: 47.1, longitude: 6.6), CLLocationCoordinate2D(latitude: 36.6, longitude: 18.5)]

        @objc func mapMoved(_ recognizer: UIGestureRecognizer) {
            // a tap has no beginning, just its end
            if recognizer.state == .began || recognizer is UITapGestureRecognizer, parent.framing != .free {
                withAnimation { parent.framing = .free }
            }
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// Fits the stops asked for between the toolbar and the sheet, when they or the room change.
        func frame(_ map: SizedMapView, animated: Bool) {
            guard map.bounds.width > 0 else { return }
            if parent.showsCountry {
                // the map's own label right in the corner, over the home indicator's room
                map.insetsLayoutMarginsFromSafeArea = false
                map.layoutMargins = UIEdgeInsets(top: map.safeAreaInsets.top, left: map.safeAreaInsets.left, bottom: 0, right: map.safeAreaInsets.right)
            }
            guard parent.framing != .free else {
                lastFrame = []
                return
            }
            let key = parent.framed.map(\.id) + ["\(map.bounds.size) \(map.safeAreaInsets.left) \(parent.coveredHeight)"]
            guard key != lastFrame, !parent.framed.isEmpty || parent.showsCountry else { return }
            let isFirst = lastFrame == nil
            lastFrame = key

            let places = parent.framed.isEmpty ? Self.country : parent.framed.map(\.coordinate)
            var box = places.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: MKMapSize())) }
            // never closer than a few kilometres, even for two neighbouring stations
            let least = 3_000 * MKMapPointsPerMeterAtLatitude(places[0].latitude)
            box = box.insetBy(dx: min((box.width - least) / 2, 0), dy: min((box.height - least) / 2, 0))
            // what the sheet covers, over the home indicator
            let covered = max(parent.coveredHeight - map.safeAreaInsets.bottom, 0)
            // on top of the bars, which the map keeps clear of by itself
            map.setVisibleMapRect(
                box,
                // the country has no names around it to leave room for
                edgePadding: parent.framed.isEmpty ? .zero : UIEdgeInsets(top: 60, left: 56, bottom: covered + 32, right: 56),
                animated: animated && !isFirst)
        }

        // MARK: Names

        func mapViewDidChangeVisibleRegion(_ map: MKMapView) {
            // called for every frame of a movement: only now and then is there a new place for them
            let now = map.visibleMapRect
            let zoom = now.width / arranged.width
            let isFar = max(abs(now.midX - arranged.midX), abs(now.midY - arranged.midY)) > now.width / 6
            if !(0.93...1.07).contains(zoom) || isFar { arrangeNames(on: map) }
        }
        func mapViewDidFinishRenderingMap(_ map: MKMapView, fullyRendered: Bool) { parent.onRendered() }
        func mapView(_ map: MKMapView, regionDidChangeAnimated animated: Bool) { arrangeNames(on: map) }
        func mapView(_ map: MKMapView, didAdd views: [MKAnnotationView]) { arrangeNames(on: map) }

        /// Gives a name to every stop with room for it, the most important first: the one the
        /// train stands at, both ends and the next one. Where the stops crowd, the lesser ones shrink to a dot.
        private func arrangeNames(on map: MKMapView) {
            arranged = map.visibleMapRect
            let next = stops.first { !$0.stop.isCompleted && !$0.stop.isCancelled }
            let main = [stops.first(where: \.stop.hasTrain), stops.first, stops.last, next].compactMap { $0 }
            let ordered = main + stops.filter { stop in !main.contains { $0 === stop } }

            var seen = Set<ObjectIdentifier>()
            var full: [CGPoint] = []
            // the list beside a wide map lies over its left side
            let visible = map.bounds.inset(by: UIEdgeInsets(top: 0, left: map.safeAreaInsets.left, bottom: 0, right: map.safeAreaInsets.right))
            // no name under the buttons over the sheet
            let buyWidth = parent.buyButtonWidth, inset = TrainMapView.cornerInset
            let buttonsTop = map.bounds.height - (parent.showsCountry ? inset + 48 : parent.coveredHeight + 60)
            let buyX = (parent.showsCountry ? map.bounds.maxX - inset : visible.maxX - 16) - buyWidth
            var taken: [CGRect] = []
            if parent.hasButton {
                let x = parent.showsCountry ? buyX - (buyWidth > 0 ? 8 : 0) - 48 : visible.minX + 16
                taken.append(CGRect(x: x, y: buttonsTop, width: 48, height: 48))
            }
            if buyWidth > 0 { taken.append(CGRect(x: buyX, y: buttonsTop, width: buyWidth, height: 48)) }
            if isTrainShown, let view = map.view(for: train) as? TrainAnnotationView {
                taken.append(CGRect(center: map.convert(train.coordinate, toPointTo: map), size: view.capsuleSize))
            }
            var views: [(view: StopAnnotationView, point: CGPoint)] = []
            for annotation in ordered where seen.insert(ObjectIdentifier(annotation)).inserted {
                guard let view = map.view(for: annotation) as? StopAnnotationView else { continue }
                let point = map.convert(annotation.coordinate, toPointTo: map)
                let isCrowded = full.contains { hypot($0.x - point.x, $0.y - point.y) < 22 }
                if !isCrowded { full.append(point) }
                view.setSmall(isCrowded)
                let radius: CGFloat = isCrowded ? 5 : 11
                radii[annotation.stop.id] = radius
                taken.append(CGRect(center: point, size: CGSize(width: radius * 2, height: radius * 2)))
                views.append((view, point))
            }

            strokeLines(on: map)

            // clear of the bar at the top; the sheet has its own room at the bottom
            let screen = visible.insetBy(dx: 4, dy: 0)
            let top = map.safeAreaInsets.top
            /// Whether the name found its place, or needs none.
            func place(_ view: StopAnnotationView, at point: CGPoint, onEverySide: Bool) -> Bool {
                guard screen.contains(point) else {
                    view.placeName(at: nil)
                    return true
                }
                let size = view.nameSize
                var spots = [CGPoint(x: 17, y: -size.height / 2), CGPoint(x: -17 - size.width, y: -size.height / 2)]
                if onEverySide {
                    // over or under its stop, a name slides sideways to stay on screen
                    let middle = min(max(point.x - size.width / 2, visible.minX + 8), visible.maxX - 8 - size.width) - point.x
                    spots += [CGPoint(x: middle, y: -17 - size.height), CGPoint(x: middle, y: 17)]
                }
                for spot in spots {
                    let box = CGRect(origin: CGPoint(x: point.x + spot.x, y: point.y + spot.y), size: size)
                    guard box.minX >= screen.minX, box.maxX <= screen.maxX, box.minY >= top,
                          !taken.contains(where: { $0.intersects(box) }) else { continue }
                    view.placeName(at: spot)
                    taken.append(box.insetBy(dx: -2, dy: -2))
                    return true
                }
                view.placeName(at: nil)
                return false
            }

            // first to a side of its stop, so as not to take a neighbour's; the main ones and
            // who is left also over or under it
            let unplaced = views.filter { view, point in
                !place(view, at: point, onEverySide: main.contains { $0 === view.annotation })
            }
            for (view, point) in unplaced { _ = place(view, at: point, onEverySide: true) }
        }

        // MARK: Drawing

        func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let world = overlay as? MKPolygon {
                let renderer = MKPolygonRenderer(polygon: world)
                renderer.fillColor = .gray
                renderer.blendMode = .saturation
                return renderer
            }
            let renderer = MKPolylineRenderer(overlay: overlay)
            renderer.lineCap = .round
            renderer.lineJoin = .round
            guard let line = lines.first(where: { $0.overlays.contains { $0 === overlay } }) else { return renderer }
            let isDone = overlay === line.done
            renderer.strokeColor = (parent.isCancelled ? UIColor.systemRed : .systemBlue).withAlphaComponent(isDone ? 1 : 0.4)
            renderer.lineWidth = line.isReal ? 4 : 2
            if !line.isReal { renderer.lineDashPattern = [4, 6] }
            renderers[ObjectIdentifier(overlay)] = renderer
            DispatchQueue.main.async { self.strokeLines(on: map) }
            return renderer
        }

        func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let annotation = annotation as? StopAnnotation {
                let view = map.dequeueReusableAnnotationView(withIdentifier: "stop") as? StopAnnotationView
                    ?? StopAnnotationView(annotation: annotation, reuseIdentifier: "stop")
                view.annotation = annotation
                view.show(annotation.stop)
                return view
            }
            let view = map.dequeueReusableAnnotationView(withIdentifier: "train") as? TrainAnnotationView
                ?? TrainAnnotationView(annotation: annotation, reuseIdentifier: "train")
            // a view used again forgets it, and the circle of the stop it leaves would cover it
            view.zPriority = .max
            view.show(speed: parent.speed)
            return view
        }

        func mapView(_ map: MKMapView, didSelect annotation: MKAnnotation) {
            map.deselectAnnotation(annotation, animated: false)
            if let annotation = annotation as? StopAnnotation { parent.onSelect(annotation.stop) }
        }
    }
}

/// Tells when it gets its size: only then can it be framed.
final class SizedMapView: MKMapView {
    var onResize: (() -> Void)?
    private var lastSize = CGSize.zero
    /// The list beside a wide map lies over its side: its width shows only here.
    private var lastLeftInset: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize || safeAreaInsets.left != lastLeftInset else { return }
        lastSize = bounds.size
        lastLeftInset = safeAreaInsets.left
        // once the layout is over: framed in the middle of it, the map and its annotations part
        DispatchQueue.main.async { self.onResize?() }
    }
}

/// A leg on the map: faded, and over it the part behind the train.
private final class LegLine {
    let ahead: MKPolyline
    let done: MKPolyline
    let isReal: Bool
    /// Not on the map yet.
    private let isPending: Bool
    /// In map points.
    let length: Double
    private let ends: [Double]

    var overlays: [MKPolyline] { isPending ? [] : [ahead, done] }

    init(_ leg: TrackLeg) {
        ahead = MKPolyline(coordinates: leg.coordinates, count: leg.coordinates.count)
        done = MKPolyline(coordinates: leg.coordinates, count: leg.coordinates.count)
        isReal = leg.isReal
        isPending = leg.isPending
        ends = Self.ends(of: leg)
        let points = leg.coordinates.map(MKMapPoint.init)
        length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    func matches(_ leg: TrackLeg) -> Bool { isReal == leg.isReal && isPending == leg.isPending && ends == Self.ends(of: leg) }

    /// Where a leg starts and ends, enough to tell it from another.
    private static func ends(of leg: TrackLeg) -> [Double] {
        [leg.coordinates.first, leg.coordinates.last].compactMap { $0 }.flatMap { [$0.latitude, $0.longitude] }
    }
}

private extension CGRect {
    init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}
