import SwiftUI
import MapKit

final class StopAnnotation: NSObject, MKAnnotation {
    var stop: MapStop
    var coordinate: CLLocationCoordinate2D { stop.coordinate }

    init(stop: MapStop) { self.stop = stop }
}

/// A stop's circle, with its name beside it on a glass capsule, where the map finds room.
/// What they show are pictures, drawn once: dozens of live views would be laid out again at
/// every movement of the map.
final class StopAnnotationView: MKAnnotationView {
    private var stop: MapStop?
    private var isSmall = false
    private let marker = UIImageView()
    private let name = UIVisualEffectView()
    private let nameText = UIImageView()
    var nameSize: CGSize { nameText.image?.size ?? .zero }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame.size = CGSize(width: 32, height: 32)
        displayPriority = .required
        collisionMode = .none
        marker.frame = bounds
        addSubview(marker)
        name.cornerConfiguration = .capsule()
        name.isUserInteractionEnabled = false
        name.contentView.addSubview(nameText)
        addSubview(name)
        name.isHidden = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        // light or dark, and the size of the text
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) { (view: StopAnnotationView, _) in
            view.draw()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ stop: MapStop) {
        guard stop != self.stop else { return }
        self.stop = stop
        accessibilityLabel = [stop.name, stop.time, stop.hasTrain ? String(localized: "At the station") : nil].compactMap { $0 }.joined(separator: ", ")
        draw()
    }

    func setSmall(_ isSmall: Bool) {
        guard isSmall != self.isSmall else { return }
        self.isSmall = isSmall
        drawMarker()
    }

    private func draw() {
        guard let stop else { return }
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = stop.hasTrain ? .systemBlue : nil
        name.effect = glass
        nameText.image = picture(of: StopName(stop: stop), for: traitCollection)
        nameText.frame.size = nameSize
        name.frame.size = nameSize
        drawMarker()
    }

    private func drawMarker() {
        guard let stop else { return }
        marker.image = picture(of: StopMarker(symbol: stop.symbol, color: stop.color, isSmall: isSmall), for: traitCollection)
        // over the line, under the others
        zPriority = isSmall ? MKAnnotationViewZPriority(rawValue: 100) : .defaultUnselected
    }

    /// From the middle of the circle; `nil` when there is no room for it.
    func placeName(at spot: CGPoint?) {
        name.isHidden = spot == nil
        guard let spot else { return }
        name.frame = CGRect(origin: CGPoint(x: bounds.midX + spot.x, y: bounds.midY + spot.y), size: nameSize)
    }

    // the name can be tapped too
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || (!name.isHidden && name.frame.contains(point))
    }
}

/// The train itself, with its speed.
final class TrainAnnotationView: MKAnnotationView {
    private var speed: Int?
    /// Without the room left for the shadow.
    var capsuleSize: CGSize { bounds.insetBy(dx: TrainMarker.margin, dy: TrainMarker.margin).size }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        displayPriority = .required
        collisionMode = .none
        zPriority = .max
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Train position")
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: TrainAnnotationView, _) in
            view.draw()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(speed: Int) {
        guard speed != self.speed else { return }
        self.speed = speed
        draw()
    }

    private func draw() {
        guard let speed else { return }
        image = picture(of: TrainMarker(speed: speed), for: traitCollection)
        accessibilityValue = speed > 0 ? "\(speed) " + String(localized: "kph") : nil
    }
}

/// A SwiftUI view as an image, in the look the map has.
private func picture(of content: some View, for traits: UITraitCollection) -> UIImage? {
    let renderer = ImageRenderer(content: content
        .environment(\.colorScheme, traits.userInterfaceStyle == .dark ? .dark : .light)
        .environment(\.dynamicTypeSize, DynamicTypeSize(traits.preferredContentSizeCategory) ?? .large))
    renderer.scale = max(traits.displayScale, 2)
    return renderer.uiImage
}

// MARK: - Looks

/// Not reached yet, a see-through circle; after that it looks like the train, white on a
/// colour with a white edge, which reads on any map. Just a dot where the stops crowd.
private struct StopMarker: View {
    let symbol: String
    let color: Color
    let isSmall: Bool

    var body: some View {
        Group {
            if isSmall {
                Image(systemName: symbol == "circle.dashed" ? "circle" : "circle.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
            } else if symbol == "circle.dashed" {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(color)
            } else {
                Image(systemName: symbol)
                    .resizable()
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, color)
                    .frame(width: 22, height: 22)
                    .padding(2)
                    .background(.white, in: .circle)
                    .shadow(color: .black.opacity(0.25), radius: 2)
            }
        }
        .frame(width: 32, height: 32)
    }
}

/// The name with the time under it, and the platform: what is on the glass capsule.
private struct StopName: View {
    private static let inset: CGFloat = 4
    let stop: MapStop
    private var color: Color { stop.isCancelled ? .red : stop.hasTrain ? .white : .primary }
    /// As wide as it is tall, so its round ends are concentric with the capsule's.
    @ScaledMetric(relativeTo: .caption) private var platformSize = 30

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(stop.name)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(color)
                if let time = stop.time {
                    Text(time)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(stop.isCancelled || stop.hasTrain ? color : Color.secondary)
                }
            }
            .strikethrough(stop.isCancelled)
            .padding(.vertical, 2)
            if let platform = stop.platform {
                Text(platform)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(stop.hasTrain ? Color.black : Color.primary)
                    .padding(.horizontal, 6)
                    .frame(minWidth: platformSize, maxHeight: .infinity)
                    .background(Color.yellow.opacity(stop.hasTrain ? 1 : 0.5), in: .capsule)
            }
        }
        .fontDesign(appFontDesign)
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, 12)
        .padding(.trailing, stop.platform == nil ? 12 : Self.inset)
        .padding(.vertical, Self.inset)
    }
}

/// The train on the line, with its speed on the right while it moves.
private struct TrainMarker: View {
    static let margin: CGFloat = 8
    let speed: Int

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "tram.fill")
                .font(.footnote)
            if speed > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(speed, format: .number)
                        .font(.footnote)
                        .fontWeight(.bold)
                        .monospacedDigit()
                    Text("kph")
                        .font(.caption2)
                        .opacity(0.8)
                }
            }
        }
        .fontDesign(appFontDesign)
        .foregroundStyle(.white)
        .fixedSize()
        .padding(.horizontal, speed > 0 ? 10 : 0)
        // on its own, the train is in a circle
        .frame(minWidth: 28, minHeight: 28)
        .background(.blue, in: .capsule)
        .overlay { Capsule().strokeBorder(.white, lineWidth: 2) }
        .shadow(color: .black.opacity(0.25), radius: 3)
        // room for the shadow, which the picture would cut
        .padding(Self.margin)
    }
}
