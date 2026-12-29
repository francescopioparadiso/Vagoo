import MapKit

/// Takes the colours out of the map: a gray blended by saturation, between the map and what is
/// on it. Only a stop or the like is let in there, so this comes in as an invisible one, and
/// puts the gray right over the map, under all the rest: the blur behind the bars is gray too.
final class GrayView: MKAnnotationView, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    private let gray = UIView()

    init() {
        super.init(annotation: nil, reuseIdentifier: nil)
        annotation = self
        displayPriority = .required
        collisionMode = .none
        isEnabled = false
        isUserInteractionEnabled = false
        gray.backgroundColor = .gray
        gray.isUserInteractionEnabled = false
        gray.layer.compositingFilter = "saturationBlendMode"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        // with nothing under it to blend with, it would hide the map: better in colour
        guard gray.superview == nil, let holder = superview, let all = holder.superview, let map = all.subviews.first, map !== holder else { return }
        all.insertSubview(gray, aboveSubview: map)
    }

    /// Covers the map, however large, and waits in the middle of it to be let in.
    func cover(_ map: MKMapView) {
        if gray.frame != map.bounds { gray.frame = map.bounds }
        if gray.superview == nil { coordinate = map.centerCoordinate }
    }
}
