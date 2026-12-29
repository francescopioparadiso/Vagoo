import MapKit

/// An invisible stop, kept in view, that tells where the map has just drawn its place. The map
/// announces a movement a frame or two before it draws it: what follows the announcement runs ahead.
class MapAnchor: MKAnnotationView, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    var onMove: (() -> Void)?
    /// On screen; `nil` until the map places it.
    private(set) var place: CGPoint?
    private var watch: NSKeyValueObservation?

    init() {
        super.init(annotation: nil, reuseIdentifier: nil)
        annotation = self
        displayPriority = .required
        collisionMode = .none
        zPriority = .min
        isEnabled = false
        isUserInteractionEnabled = false
        watch = layer.observe(\.position) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.moved() }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func moved() {
        let position = layer.position
        place = superview != nil && position.x.isFinite && position.y.isFinite ? position : nil
        onMove?()
    }
}

/// The line of a journey, over the map and under its stops: every leg faded, and over it the
/// part behind the train. Two anchors tell where the map is; only what is in view is drawn, as
/// close to a station a long journey is too large for any layer.
final class RouteLineView: MapAnchor {
    private struct Leg {
        let points: [MKMapPoint]
        /// How far along the leg every point is, in map points.
        let distances: [Double]
        let box: MKMapRect
        let isReal: Bool
        let ahead = CAShapeLayer(), done = CAShapeLayer()

        init(_ leg: TrackLeg) {
            points = leg.coordinates.map(MKMapPoint.init)
            distances = zip(points, points.dropFirst()).reduce(into: [0]) { $0.append($0[$0.count - 1] + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y)) }
            box = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize())) }
            isReal = leg.isReal
        }
    }

    /// The other end of the ruler that measures the zoom.
    let other = MapAnchor()
    private var legs: [Leg] = []
    private var ends: [Double] = []
    private var isCancelled = false
    private var radii: [CGFloat] = []
    private var progress = 0.0

    override init() {
        super.init()
        onMove = { [weak self] in self?.setNeedsLayout() }
        other.onMove = onMove
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: RouteLineView, _) in view.colour() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - What it shows

    func show(_ legs: [TrackLeg], isCancelled: Bool) {
        // where every leg starts and ends, enough to tell a line from another
        let ends = legs.flatMap { [$0.coordinates.first, $0.coordinates.last] }.compactMap { $0 }.flatMap { [$0.latitude, $0.longitude] }
        guard ends != self.ends || isCancelled != self.isCancelled else { return }
        self.ends = ends
        self.isCancelled = isCancelled
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        self.legs = legs.map { Leg($0) }
        for leg in self.legs {
            for line in [leg.ahead, leg.done] {
                line.fillColor = nil
                line.lineCap = .round
                line.lineJoin = .round
                line.lineWidth = leg.isReal ? 4 : 2
                if !leg.isReal { line.lineDashPattern = [4, 6] }
                layer.addSublayer(line)
            }
        }
        colour()
        setNeedsLayout()
    }

    /// `radii`: of the circles of the stops, which the line stays out of. `progress`: how many legs
    /// are behind the train.
    func show(radii: [CGFloat], progress: Double) {
        guard radii != self.radii || progress != self.progress else { return }
        self.radii = radii
        self.progress = progress
        setNeedsLayout()
    }

    private func colour() {
        let color = (isCancelled ? UIColor.systemRed : .systemBlue).resolvedColor(with: traitCollection)
        for leg in legs {
            leg.ahead.strokeColor = color.withAlphaComponent(0.4).cgColor
            leg.done.strokeColor = color.cgColor
        }
    }

    // MARK: - Where it is

    /// Brings back the anchors once they are off the screen, or too close to measure by.
    func keepAnchors(on map: MKMapView) {
        guard map.bounds.width > 0 else { return }
        let room = map.bounds.insetBy(dx: -200, dy: -200)
        if let a = place, let b = other.place, room.contains(a), room.contains(b), hypot(a.x - b.x, a.y - b.y) > 100 { return }
        for (anchor, share) in [(self as MapAnchor, 0.25), (other, 0.75)] {
            let point = CGPoint(x: map.bounds.width * share, y: map.bounds.height * share)
            anchor.coordinate = map.convert(point, toCoordinateFrom: map)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let a = place, let b = other.place, let screen = superview?.bounds else { return }
        let from = MKMapPoint(coordinate), to = MKMapPoint(other.coordinate)
        // the points on screen a map point takes
        let scale = hypot(b.x - a.x, b.y - a.y) / hypot(to.x - from.x, to.y - from.y)
        guard scale.isFinite, scale > 0 else { return }
        let margin = 20.0
        let view = MKMapRect(x: from.x - (a.x + margin) / scale, y: from.y - (a.y + margin) / scale,
                             width: (screen.width + margin * 2) / scale, height: (screen.height + margin * 2) / scale)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, leg) in legs.enumerated() {
            guard radii.indices.contains(i + 1), let length = leg.distances.last, leg.box.insetBy(dx: -1, dy: -1).intersects(view) else {
                leg.ahead.path = nil
                leg.done.path = nil
                continue
            }
            // a leg shorter than its circles keeps some of its line
            let start = min(radii[i] / scale, length * 0.35), end = length - min(radii[i + 1] / scale, length * 0.35)
            let done = min(length * min(max(progress - Double(i), 0), 1), end)
            draw(leg, on: leg.ahead, from: start, to: end, in: view, at: scale, around: from)
            draw(leg, on: leg.done, from: start, to: done, in: view, at: scale, around: from)
        }
        CATransaction.commit()
    }

    /// Draws the part of a leg between two distances along it, where it is in view.
    private func draw(_ leg: Leg, on line: CAShapeLayer, from start: Double, to end: Double, in view: MKMapRect, at scale: Double, around origin: MKMapPoint) {
        guard end > start else {
            line.path = nil
            return
        }
        let path = CGMutablePath()
        var pen: CGPoint?
        for i in 1..<leg.points.count {
            let before = leg.distances[i - 1], length = leg.distances[i] - before
            guard length > 0, before < end, before + length > start,
                  let seen = Self.part(of: leg.points[i - 1], leg.points[i], in: view) else {
                if length > 0 { pen = nil }
                continue
            }
            let first = max(seen.lowerBound, (start - before) / length), last = min(seen.upperBound, (end - before) / length)
            guard first < last else {
                pen = nil
                continue
            }
            func point(_ share: Double) -> CGPoint {
                let p = leg.points[i - 1], q = leg.points[i]
                return CGPoint(x: (p.x + (q.x - p.x) * share - origin.x) * scale, y: (p.y + (q.y - p.y) * share - origin.y) * scale)
            }
            let next = point(last)
            if let pen, last == 1, i < leg.points.count - 1, hypot(next.x - pen.x, next.y - pen.y) < 1 { continue }
            if pen == nil || first > 0 {
                path.move(to: point(first))
                // the dashes stay in place while the line comes into view
                if !leg.isReal { line.lineDashPhase = ((before + length * first) * scale).truncatingRemainder(dividingBy: 10) }
            }
            path.addLine(to: next)
            pen = last == 1 ? next : nil
        }
        line.path = path
    }

    /// The part of a segment inside a rectangle, from 0 to 1.
    private static func part(of a: MKMapPoint, _ b: MKMapPoint, in box: MKMapRect) -> ClosedRange<Double>? {
        var first = 0.0, last = 1.0
        for (start, step, least, most) in [(a.x, b.x - a.x, box.minX, box.maxX), (a.y, b.y - a.y, box.minY, box.maxY)] {
            if step == 0 {
                guard start >= least, start <= most else { return nil }
                continue
            }
            let enter = (least - start) / step, exit = (most - start) / step
            first = max(first, min(enter, exit))
            last = min(last, max(enter, exit))
        }
        return first < last ? first...last : nil
    }
}
