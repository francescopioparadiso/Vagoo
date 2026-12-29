// The App Store's header and search results pictures, and the banner of the LinkedIn page: a journey crossing a soft
// rail map, its stops with time and platform and the train under way, as on the app's own map. The title and the train are inside Apple's safe area,
// the rest may be cropped.
// Usage: swift scripts/banners.swift [safe]   ("safe" draws the safe area too, to check it)
//        swift scripts/banners.swift social 2026-12-29   (the search results picture with the icon and the name in place
//        of the title, for LinkedIn, and upright for an Instagram story, in Images/Socials/<day>)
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
    /// The size of the train: smaller, and the title stands out.
    var trainSize: CGFloat = 1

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
            .fixedSize().scaleEffect(zoom * trainSize).position(point(train))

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
        Text("Vagoo").font(.custom("SFProDisplay-Bold", fixedSize: side * 0.6))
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

let header = CGSize(width: 3840, height: 1646), search = CGSize(width: 3840, height: 2560), page = CGSize(width: 3840, height: 650)
let suffix = CommandLine.arguments.contains("safe") ? " safe" : ""
let folder = CommandLine.arguments.contains("safe") ? NSTemporaryDirectory() : "Images/Banners/"
try MainActor.assumeIsolated {
    if let day = CommandLine.arguments.drop(while: { $0 != "social" }).dropFirst().first {
        let folder = "Images/Socials/\(day)/", story = CGSize(width: 2160, height: 3840)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        // the icon and the name right in the middle, the journey running under them
        try save(Picture(
            size: search, safe: CGRect(x: 836, y: 765, width: 2168, height: 1030),
            lines: [
                (track((-80, 1240), [((420, 1240), (520, 900), (620, 600)), ((740, 240), (1000, 100), (1300, -80))]), pink),
                (track((-80, 1640), [((300, 1640), (420, 2060), (640, 2240)), ((800, 2380), (900, 2480), (960, 2640))]), green),
                (track((1700, -80), [((2100, 900), (3000, -160), (3920, 1160))]), violet),
                (track((2500, 2640), [((2800, 2200), (3300, 2420), (3920, 1960))]), sand),
            ],
            route: track((-80, 2440), [((420, 2430), (560, 2080), (1140, 2080)), ((1600, 2080), (2000, 2080), (2400, 2080)), ((3140, 2080), (2900, 620), (3920, 580))]),
            stops: [
                Stop(at: 0.1, name: "Torino", time: "08:00", platform: "12", label: CGSize(width: -20, height: -210)),
                Stop(at: 0.25, name: "Milano", time: "08:50", platform: "9", label: CGSize(width: 0, height: 210)),
                Stop(at: 0.745, name: "Bologna", time: "10:02", platform: "17", label: CGSize(width: 340, height: 90)),
                Stop(at: 0.893, name: "Roma", time: "12:10", platform: "4", delayed: true, label: CGSize(width: -320, height: -80)),
            ],
            title: brand(490), titleY: 1280, zoom: 1.15, trainSize: 0.75), search, folder + "linkedin.png")
        // the story: Instagram's own controls cover the top 250 and the bottom 340 of its 1920 points
        try save(Picture(
            size: story, safe: CGRect(x: 240, y: 500, width: 1680, height: 2660),
            lines: [
                (track((-80, 1560), [((380, 1540), (420, 1100), (560, 760)), ((700, 380), (900, 180), (1040, -80))]), pink),
                (track((-80, 2200), [((260, 2200), (420, 2960), (760, 3240)), ((960, 3420), (1060, 3640), (1120, 3920))]), green),
                (track((1160, -80), [((1300, 1060), (1800, 260), (2240, 1260))]), violet),
                (track((1360, 3920), [((1560, 3380), (1900, 3620), (2240, 3160))]), sand),
            ],
            route: track((-80, 3140), [((300, 3130), (300, 2740), (740, 2740)), ((900, 2740), (1200, 2740), (1360, 2740)), ((1580, 2740), (1610, 2420), (1670, 2120)), ((1750, 1720), (1740, 920), (2240, 820))]),
            stops: [
                Stop(at: 0.105, name: "Torino", time: "08:00", platform: "12", label: CGSize(width: 310, height: 90)),
                Stop(at: 0.6, name: "Bologna", time: "10:02", platform: "17", label: CGSize(width: 215, height: 200)),
                Stop(at: 0.9, name: "Roma", time: "12:10", platform: "4", delayed: true, label: CGSize(width: -290, height: -50)),
            ],
            title: brand(490), titleY: 1920, zoom: 1.02, trainSize: 0.8), story, folder + "instagram.png", scale: 0.5)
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
    try save(Picture(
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
        title: AnyView(VStack(spacing: 0) { Text("Treni").font(plain(290)); Text("in tempo reale").font(accent(290)) }.fixedSize()),
        titleY: 1120, zoom: 1.25), search, folder + "search_results\(suffix).png")
    // LinkedIn's page banner, very wide: no stops on the left, where the page's logo covers it
    try save(Picture(
        size: page, safe: CGRect(x: 1097, y: 60, width: 1646, height: 530),
        lines: [
            (track((-80, 300), [((300, 300), (460, 240), (640, 80)), ((700, 20), (760, -40), (820, -80))]), pink),
            (track((-80, 400), [((500, 380), (800, 600), (1300, 730))]), green),
            (track((2300, -80), [((2700, 260), (3200, -60), (3920, 420))]), violet),
            (track((2500, 730), [((2800, 520), (3300, 660), (3920, 480))]), sand),
        ],
        route: track((-80, 610), [((520, 600), (700, 465), (1240, 465)), ((1700, 465), (2140, 465), (2560, 465)), ((3160, 465), (3200, 130), (3920, 110))]),
        stops: [
            Stop(at: 0.76, name: "Bologna", time: "10:02", platform: "17", label: CGSize(width: 235, height: 95)),
            Stop(at: 0.92, name: "Roma", time: "12:10", platform: "4", delayed: true, label: CGSize(width: 40, height: 150)),
        ],
        title: AnyView(HStack(alignment: .firstTextBaseline, spacing: 40) { Text("Treni").font(plain(160)); Text("in tempo reale").font(accent(160)) }.fixedSize()),
        titleY: 210, zoom: 0.8), page, folder + "linkedin\(suffix).png")
}
