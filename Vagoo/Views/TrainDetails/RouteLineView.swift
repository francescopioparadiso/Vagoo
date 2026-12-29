import MapKit

/// The line of a journey, over the map and under its stops: every leg faded, and over it the
/// part behind the train. The map keeps its middle in place; only a zoom draws it again.
final class RouteLineView: MKAnnotationView, MKAnnotation {
    private final class Leg {
        /// In map points, from the corner of the whole line.
        let path = CGMutablePath()
        let length: Double
        let ahead = CAShapeLayer(), done = CAShapeLayer()

        init(_ points: [MKMapPoint], from corner: MKMapPoint) {
            path.addLines(between: points.map { CGPoint(x: $0.x - corner.x, y: $0.y - corner.y) })
            length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        }
    }

    // read by the map wherever it likes
    nonisolated let coordinate: CLLocationCoordinate2D
    private let box: MKMapRect
    private let legs: [Leg]
    private let ends: [Double]
    private let isCancelled: Bool
    private var scale: CGFloat = 0

    init(_ legs: [TrackLeg], isCancelled: Bool) {
        let points = legs.map { $0.coordinates.map(MKMapPoint.init) }
        let box = points.joined().reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize())) }
        self.box = box
        self.legs = points.map { Leg($0, from: box.origin) }
        self.isCancelled = isCancelled
        ends = Self.ends(of: legs)
        coordinate = MKMapPoint(x: box.midX, y: box.midY).coordinate
        super.init(annotation: nil, reuseIdentifier: nil)
        annotation = self
        displayPriority = .required
        collisionMode = .none
        zPriority = .min
        isEnabled = false
        isUserInteractionEnabled = false
        for (leg, track) in zip(self.legs, legs) {
            for line in [leg.ahead, leg.done] {
                line.fillColor = nil
                line.lineCap = .round
                line.lineJoin = .round
                line.lineWidth = track.isReal ? 4 : 2
                if !track.isReal { line.lineDashPattern = [4, 6] }
                layer.addSublayer(line)
            }
        }
        colour()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: RouteLineView, _) in view.colour() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Whether it is already the line of these legs.
    func shows(_ legs: [TrackLeg], isCancelled: Bool) -> Bool {
        isCancelled == self.isCancelled && ends == Self.ends(of: legs)
    }

    /// Where every leg starts and ends, enough to tell a line from another.
    private static func ends(of legs: [TrackLeg]) -> [Double] {
        legs.flatMap { [$0.coordinates.first, $0.coordinates.last] }.compactMap { $0 }.flatMap { [$0.latitude, $0.longitude] }
    }

    private func colour() {
        let color = (isCancelled ? UIColor.systemRed : .systemBlue).resolvedColor(with: traitCollection)
        for leg in legs {
            leg.ahead.strokeColor = color.withAlphaComponent(0.4).cgColor
            leg.done.strokeColor = color.cgColor
        }
    }

    /// `scale`: the points on screen a map point takes. `radii`: of the circles of the stops, which
    /// the line stays out of. `progress`: how many legs are behind the train.
    func draw(at scale: CGFloat, radii: [CGFloat], progress: Double) {
        guard scale > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if scale != self.scale {
            self.scale = scale
            bounds.size = CGSize(width: box.width * scale, height: box.height * scale)
            var zoom = CGAffineTransform(scaleX: scale, y: scale)
            for leg in legs {
                let path = leg.path.copy(using: &zoom)
                leg.ahead.path = path
                leg.done.path = path
            }
        }
        for (i, leg) in legs.enumerated() where radii.indices.contains(i + 1) {
            let length = max(leg.length * scale, 1)
            // a leg shorter than its circles keeps some of its line
            let start = min(radii[i] / length, 0.35), end = 1 - min(radii[i + 1] / length, 0.35)
            let done = min(max(progress - Double(i), 0), 1)
            leg.ahead.strokeStart = start
            leg.ahead.strokeEnd = end
            leg.done.strokeStart = start
            leg.done.strokeEnd = max(min(done, end), start)
            // a line of no length would still leave its round end
            leg.done.isHidden = done <= start
        }
        CATransaction.commit()
    }
}
