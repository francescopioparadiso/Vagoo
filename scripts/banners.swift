// The App Store's header and search results pictures: a journey crossing a soft rail map, its stops with time and
// platform and the train under way, as on the app's own map. The title and the train are inside Apple's safe area,
// the rest may be cropped.
// Usage: swift scripts/banners.swift [safe]   ("safe" draws the safe area too, to check it)
//        swift scripts/banners.swift social 2026-12-29   (the search results picture with the icon and the name in place
//        of the title, for LinkedIn, and upright for Instagram, in Images/Socials/<day>)
import AppKit
import SwiftUI

let paper = Color(red: 244 / 255, green: 244 / 255, blue: 248 / 255)
let pink = Color(red: 0.97, green: 0.83, blue: 0.85), green = Color(red: 0.80, green: 0.92, blue: 0.85)
let violet = Color(red: 0.86, green: 0.84, blue: 0.96), sand = Color(red: 0.98, green: 0.90, blue: 0.78)

func plain(_ size: CGFloat) -> Font { .custom("SFProDisplay-Regular", fixedSize: size) }
func accent(_ size: CGFloat) -> Font { .custom("NewYorkLarge-SemiboldItalic", fixedSize: size) }

// A line of the map: from a point, one curve after the other (control, control, end).
func track(_ start: (CGFloat, CGFloat), _ curves: [((CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat))]) -> Path {
    func point(_ p: (CGFloat, CGFloat)) -> CGPoint { CGPoint(x: p.0, y: p.1) }
    return Path { path in
        path.move(to: point(start))
        for curve in curves { path.addCurve(to: point(curve.2), control1: point(curve.0), control2: point(curve.1)) }
    }
}

// A stop at a place along its line (0 to 1), its label beside it.
struct Stop {
    let at: CGFloat, name: String, time: String, platform: String
    var delayed = false
    let label: CGSize
}

struct StopLabel: View {
    let stop: Stop

    var body: some View {
        HStack(spacing: 30) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stop.name).font(.system(size: 58, weight: .semibold)).foregroundStyle(.black)
                Text(stop.time).font(.system(size: 50, weight: .medium)).foregroundStyle(stop.delayed ? .red : .green)
            }
            Text(stop.platform).font(.system(size: 58, weight: .semibold)).foregroundStyle(.black)
                .frame(width: 112, height: 112).background(.yellow.opacity(0.5), in: .circle)
        }
        .padding(.leading, 52).padding(.trailing, 30).frame(height: 172)
        .background(.white, in: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 36, y: 18)
        .fixedSize()
    }
}

struct Picture: View {
    let size: CGSize, safe: CGRect
    let lines: [(path: Path, color: Color)]
    let route: Path, stops: [Stop]
    let title: AnyView, titleY: CGFloat, zoom: CGFloat

    /// The train is where the route passes under the title's middle.
    var train: CGFloat { stride(from: 0, to: 1, by: 0.001).first { point($0).x >= safe.midX } ?? 0.5 }

    func point(_ at: CGFloat) -> CGPoint { route.trimmedPath(from: 0, to: at).currentPoint ?? .zero }

    var body: some View {
        let train = train
        return ZStack {
            paper
            ForEach(lines.indices, id: \.self) { i in
                lines[i].path.stroke(lines[i].color, style: StrokeStyle(lineWidth: 34, lineCap: .round))
            }
            // the way still to go lighter than the way done, over a rim that lifts it from the map
            route.stroke(paper, style: StrokeStyle(lineWidth: 78, lineCap: .round))
            route.stroke(Color(red: 0.62, green: 0.81, blue: 1), style: StrokeStyle(lineWidth: 40, lineCap: .round))
            route.trimmedPath(from: 0, to: train).stroke(.blue, style: StrokeStyle(lineWidth: 40, lineCap: .round))

            ForEach(stops.indices, id: \.self) { i in
                let stop = stops[i], place = point(stop.at)
                mark(isDone: stop.at < train).scaleEffect(zoom).position(place)
                StopLabel(stop: stop).scaleEffect(zoom).position(x: place.x + stop.label.width, y: place.y + stop.label.height)
            }

            HStack(spacing: 34) {
                Image(systemName: "tram.fill").font(.system(size: 92, weight: .semibold))
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("250").font(.system(size: 112, weight: .bold))
                    Text("km/h").font(.system(size: 64, weight: .medium)).opacity(0.8)
                }
            }
            .foregroundStyle(.white).padding(.horizontal, 76).frame(height: 206).background(.blue, in: .capsule)
            .overlay { Capsule().strokeBorder(.white, lineWidth: 10) }
            .shadow(color: .blue.opacity(0.35), radius: 50, y: 24)
            .fixedSize().scaleEffect(zoom).position(point(train))

            title.foregroundStyle(.black).position(x: safe.midX, y: titleY)
            if CommandLine.arguments.contains("safe") {
                Rectangle().stroke(.red, lineWidth: 6).frame(width: safe.width, height: safe.height).position(x: safe.midX, y: safe.midY)
            }
        }
        .frame(width: size.width, height: size.height).clipped()
        .environment(\.colorScheme, .light)
    }

    func mark(isDone: Bool) -> some View {
        ZStack {
            Circle().fill(isDone ? .blue : .white)
            if isDone {
                Circle().strokeBorder(.white, lineWidth: 9)
                Image(systemName: "checkmark").font(.system(size: 50, weight: .bold)).foregroundStyle(.white)
            } else {
                Circle().strokeBorder(.blue, style: StrokeStyle(lineWidth: 11, dash: [22, 15]))
            }
        }
        .frame(width: 116, height: 116)
    }
}

// The light icon, as Icon Composer draws it, over the name.
@MainActor func brand(_ side: CGFloat) throws -> AnyView {
    let file = NSTemporaryDirectory() + "vagoo-icon.png"
    let composer = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
    let tool = try Process.run(URL(filePath: composer), arguments: [
        "Vagoo/AppIcon.icon", "--export-image", "--output-file", file, "--platform", "iOS", "--rendition", "Default",
        "--width", "1024", "--height", "1024", "--scale", "1"])
    tool.waitUntilExit()
    return AnyView(VStack(spacing: side * 0.06) {
        Image(nsImage: NSImage(contentsOfFile: file)!).resizable().frame(width: side, height: side)
            .shadow(color: .black.opacity(0.14), radius: side * 0.1, y: side * 0.05)
        Text("Vagoo").font(plain(side * 0.6))
    }.fixedSize())
}

// Saved without transparency: App Store Connect refuses it.
@MainActor func save(_ view: some View, _ size: CGSize, _ path: String, scale: CGFloat = 1) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    let size = CGSize(width: size.width * scale, height: size.height * scale)
    let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(renderer.cgImage!, in: CGRect(origin: .zero, size: size))
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: path))
    print("Saved \(path)")
}

let header = CGSize(width: 3840, height: 1646), search = CGSize(width: 3840, height: 2560)
let suffix = CommandLine.arguments.contains("safe") ? " safe" : ""
let folder = CommandLine.arguments.contains("safe") ? NSTemporaryDirectory() : "Images/Banners/"
try MainActor.assumeIsolated {
    func searchPicture(_ title: AnyView, titleY: CGFloat = 1120) -> Picture { Picture(
        size: search, safe: CGRect(x: 836, y: 765, width: 2168, height: 1030),
        lines: [
            (track((-80, 1240), [((420, 1240), (520, 900), (620, 600)), ((740, 240), (1000, 100), (1300, -80))]), pink),
            (track((-80, 1560), [((400, 1500), (700, 2160), (1300, 2180)), ((1900, 2200), (2100, 2300), (2300, 2640))]), green),
            (track((1500, -80), [((1900, 1240), (3000, -160), (3920, 1160))]), violet),
            (track((2300, 2640), [((2700, 2000), (3300, 2300), (3920, 1840))]), sand),
        ],
        route: track((-80, 2320), [((520, 2300), (520, 1650), (1140, 1650)), ((1600, 1650), (2240, 1650), (2700, 1650)), ((3400, 1650), (3100, 420), (3920, 380))]),
        stops: [
            Stop(at: 0.075, name: "Torino", time: "08:00", platform: "12", label: CGSize(width: 230, height: 190)),
            Stop(at: 0.2, name: "Milano", time: "08:50", platform: "9", label: CGSize(width: -260, height: -190)),
            Stop(at: 0.73, name: "Bologna", time: "10:02", platform: "17", label: CGSize(width: 340, height: 170)),
            Stop(at: 0.9, name: "Roma", time: "12:10", platform: "4", delayed: true, label: CGSize(width: -330, height: -110)),
        ],
        title: title, titleY: titleY, zoom: 1.25) }

    if let day = CommandLine.arguments.drop(while: { $0 != "social" }).dropFirst().first {
        let folder = "Images/Socials/\(day)/", upright = CGSize(width: 2160, height: 2700)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try save(searchPicture(brand(440), titleY: 1040), search, folder + "linkedin.png")
        try save(Picture(
            size: upright, safe: CGRect(x: 240, y: 700, width: 1680, height: 1300),
            lines: [
                (track((-80, 1180), [((380, 1160), (420, 820), (560, 560)), ((700, 260), (900, 120), (1040, -80))]), pink),
                (track((-80, 1560), [((420, 1560), (560, 2240), (1060, 2260)), ((1500, 2280), (1560, 2480), (1660, 2780))]), green),
                (track((1160, -80), [((1300, 760), (1800, 100), (2240, 900))]), violet),
                (track((1300, 2780), [((1500, 2200), (1900, 2380), (2240, 2060))]), sand),
            ],
            route: track((-80, 2480), [((380, 2460), (260, 1760), (740, 1760)), ((900, 1760), (1260, 1760), (1460, 1760)), ((2000, 1760), (1660, 560), (2240, 480))]),
            stops: [
                Stop(at: 0.1, name: "Torino", time: "08:00", platform: "12", label: CGSize(width: 330, height: 90)),
                Stop(at: 0.265, name: "Milano", time: "08:50", platform: "9", label: CGSize(width: -170, height: -200)),
                Stop(at: 0.625, name: "Bologna", time: "10:02", platform: "17", label: CGSize(width: 110, height: 230)),
                Stop(at: 0.92, name: "Roma", time: "12:10", platform: "4", delayed: true, label: CGSize(width: -300, height: -60)),
            ],
            title: brand(480), titleY: 1040, zoom: 1.15), upright, folder + "instagram.png", scale: 0.5)
        exit(0)
    }

    try save(Picture(
        size: header, safe: CGRect(x: 1097, y: 493, width: 1646, height: 661),
        lines: [
            (track((-80, 560), [((420, 560), (560, 420), (760, 160)), ((860, 30), (980, -40), (1100, -80))]), pink),
            (track((-80, 940), [((500, 900), (700, 1300), (1200, 1400)), ((1700, 1500), (2300, 1500), (2700, 1740))]), green),
            (track((1500, -80), [((2000, 760), (3000, -120), (3920, 760))]), violet),
            (track((2500, 1740), [((2800, 1300), (3300, 1500), (3920, 1180))]), sand),
        ],
        route: track((-80, 1460), [((520, 1440), (620, 1010), (1240, 1010)), ((1700, 1010), (2140, 1010), (2600, 1010)), ((3260, 1010), (3240, 330), (3920, 300))]),
        stops: [
            Stop(at: 0.09, name: "Torino", time: "08:00", platform: "12", label: CGSize(width: -60, height: -190)),
            Stop(at: 0.235, name: "Milano", time: "08:50", platform: "9", label: CGSize(width: -190, height: -170)),
            Stop(at: 0.775, name: "Bologna", time: "10:02", platform: "17", label: CGSize(width: 250, height: 160)),
            Stop(at: 0.92, name: "Roma", time: "12:10", platform: "4", delayed: true, label: CGSize(width: -80, height: -190)),
        ],
        title: AnyView(HStack(alignment: .firstTextBaseline, spacing: 44) { Text("Treni").font(plain(176)); Text("in tempo reale").font(accent(176)) }.fixedSize()),
        titleY: 660, zoom: 1), header, folder + "header\(suffix).png")
    try save(searchPicture(AnyView(VStack(spacing: 0) { Text("Treni").font(plain(290)); Text("in tempo reale").font(accent(290)) }.fixedSize())),
             search, folder + "search_results\(suffix).png")
}
