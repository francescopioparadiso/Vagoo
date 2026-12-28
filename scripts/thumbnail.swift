// Turns a screenshot into an App Store picture: a two-line title over the device's bezel holding the
// screenshot. The wide one, the opened iPhone Duo, has the title on one line.
//
// thumbnail <device> <screenshot.png> <out.png> "<line 1>" "<line 2>"
//   device: "iPhone Pro" (an iPhone 18 Pro), "iPhone Duo/Open", or "LinkedIn" (a 4:5 post with an opened Duo)
//   lines:  SF Pro; a part between *stars* is New York semibold italic
import AppKit

let args = CommandLine.arguments
guard args.count == 6 else {
    print("usage: thumbnail <device> <screenshot.png> <out.png> \"<line 1>\" \"<line 2>\"")
    exit(1)
}
let device = args[1]
let canvas: CGSize, bezelName: String
switch device {
case "iPhone Pro": canvas = CGSize(width: 1206, height: 2622); bezelName = "iPhone 18 Pro - Silver"
case "iPhone Duo/Open": canvas = CGSize(width: 2853, height: 2007); bezelName = "iPhone Duo Open - Star White"
case "LinkedIn": canvas = CGSize(width: 1080, height: 1350); bezelName = "iPhone Duo Open - Night Sky"
default: print("unknown device \(device)"); exit(1)
}
let isWide = canvas.width > canvas.height
// BEZELS: the folder of bezels
let bezelPath = (ProcessInfo.processInfo.environment["BEZELS"] ?? ".") + "/\(bezelName).png"

// MARK: - Layout
// Measured on the first 1242 × 2688 original, then scaled to the canvas.

// The landscape phone leaves the top of a post to the title, larger there.
let post: (scale: CGFloat, line1: CGFloat, phone: CGRect)? = device == "LinkedIn"
    ? (0.728, 198, CGRect(x: 87, y: 406, width: 906, height: 893)) : nil
let s = post?.scale ?? (isWide ? 1.1 : min(canvas.width / 1242, canvas.height / 2688))
let background = NSColor(srgbRed: 244 / 255, green: 244 / 255, blue: 248 / 255, alpha: 1)
let line1Baseline = post?.line1 ?? (isWide ? 270 : 272 * s), line2Baseline = line1Baseline + 185 * s
let capHeight = 115 * s   // SF Pro capitals
let xHeight = 73 * s      // New York italic lowercase
// The device's frame fits in this box, centred.
let phoneBox = post?.phone ?? (isWide ? CGRect(x: 174, y: 400, width: canvas.width - 2 * 174, height: canvas.height - 400 - 110)
    : CGRect(x: 174 * s, y: 691 * s, width: canvas.width - 2 * 174 * s, height: (2586 - 691) * s))

// MARK: - Images as plain RGBA, rows from the top

struct Pixels {
    let width: Int, height: Int
    let rep: NSBitmapImageRep
    var data: UnsafeMutablePointer<UInt8> { rep.bitmapData! }
    var rowBytes: Int { rep.bytesPerRow }

    init(width: Int, height: Int, alpha: Bool = true) {
        self.width = width; self.height = height
        rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: alpha ? 4 : 3, hasAlpha: alpha, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32
        )!
    }

    /// Draws into it, in an upright (not flipped) context.
    func draw(_ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    func alpha(_ x: Int, _ y: Int) -> UInt8 { data[y * rowBytes + x * 4 + 3] }
}

func load(_ path: String) -> NSImage {
    guard let image = NSImage(contentsOfFile: path) else { print("cannot read \(path)"); exit(1) }
    return image
}

// MARK: - Device: the screenshot in the bezel's opening, the bezel over it; and the frame's outer edge in it

func framed(_ screenshot: NSImage) -> (device: Pixels, frame: CGRect) {
    let bezelImage = load(bezelPath)
    let bezelRep = bezelImage.representations.first!
    let bezel = Pixels(width: bezelRep.pixelsWide, height: bezelRep.pixelsHigh)
    bezel.draw { bezelImage.draw(in: NSRect(x: 0, y: 0, width: bezel.width, height: bezel.height)) }

    // The opening: every see-through pixel joined to the middle of the bezel
    var inHole = [Bool](repeating: false, count: bezel.width * bezel.height)
    var stack = [bezel.height / 2 * bezel.width + bezel.width / 2]
    var holeMin = (x: bezel.width, y: bezel.height), holeMax = (x: 0, y: 0)
    while let index = stack.popLast() {
        if inHole[index] { continue }
        let x = index % bezel.width, y = index / bezel.width
        if bezel.alpha(x, y) > 127 { continue }
        inHole[index] = true
        holeMin = (min(holeMin.x, x), min(holeMin.y, y)); holeMax = (max(holeMax.x, x), max(holeMax.y, y))
        if x > 0 { stack.append(index - 1) }
        if x < bezel.width - 1 { stack.append(index + 1) }
        if y > 0 { stack.append(index - bezel.width) }
        if y < bezel.height - 1 { stack.append(index + bezel.width) }
    }
    let hole = CGRect(x: holeMin.x, y: holeMin.y, width: holeMax.x - holeMin.x + 1, height: holeMax.y - holeMin.y + 1)

    // The frame's outer edge, along the middle row and column
    let midRow = bezel.height / 2, midColumn = bezel.width / 2
    let outerLeft = (0..<bezel.width).first { bezel.alpha($0, midRow) > 127 }!
    let outerRight = (0..<bezel.width).reversed().first { bezel.alpha($0, midRow) > 127 }!
    let outerTop = (0..<bezel.height).first { bezel.alpha(midColumn, $0) > 127 }!
    let outerBottom = (0..<bezel.height).reversed().first { bezel.alpha(midColumn, $0) > 127 }!

    // Screenshot stretched over the opening, cut to its shape, bezel on top
    let phone = Pixels(width: bezel.width, height: bezel.height)
    phone.draw {
        // upright context: y from the bottom
        screenshot.draw(in: NSRect(x: hole.minX, y: CGFloat(bezel.height) - hole.maxY,
                                   width: hole.width, height: hole.height))
    }
    for y in 0..<phone.height {
        for x in 0..<phone.width where !inHole[y * phone.width + x] {
            let i = y * phone.rowBytes + x * 4
            phone.data[i] = 0; phone.data[i + 1] = 0; phone.data[i + 2] = 0; phone.data[i + 3] = 0
        }
    }
    phone.draw { bezelImage.draw(in: NSRect(x: 0, y: 0, width: bezel.width, height: bezel.height)) }
    return (phone, CGRect(x: outerLeft, y: outerTop, width: outerRight - outerLeft + 1, height: outerBottom - outerTop + 1))
}

// MARK: - Canvas

let screenshot = load(args[2])
// The App Store takes no alpha channel.
let out = Pixels(width: Int(canvas.width), height: Int(canvas.height), alpha: false)
out.draw {
    background.setFill()
    NSRect(origin: .zero, size: canvas).fill()

    // flipped from here, so y grows downwards like the measurements
    let cg = NSGraphicsContext.current!.cgContext
    cg.translateBy(x: 0, y: canvas.height)
    cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    NSGraphicsContext.current?.imageInterpolation = .high

    // Title: SF Pro sized by its capitals, New York italic by its lowercase
    let sans = NSFont(name: "SFProDisplay-Regular", size: 100)!
    let serif = NSFont(name: "NewYorkLarge-SemiboldItalic", size: 100)!
    let sansFont = NSFont(name: "SFProDisplay-Regular", size: capHeight / (sans.capHeight / 100))!
    let serifFont = NSFont(name: "NewYorkLarge-SemiboldItalic", size: xHeight / (serif.xHeight / 100))!

    func drawLine(_ markup: String, baseline: CGFloat) {
        let line = NSMutableAttributedString()
        for (index, part) in markup.components(separatedBy: "*").enumerated() where !part.isEmpty {
            line.append(NSAttributedString(string: part, attributes: [
                .font: index % 2 == 1 ? serifFont : sansFont,
                .foregroundColor: NSColor.black
            ]))
        }
        let ink = line.boundingRect(with: .zero, options: [.usesDeviceMetrics])
        let ascender = max(sansFont.ascender, serifFont.ascender)
        // a flipped context draws a line from the top of its box
        line.draw(at: NSPoint(x: canvas.width / 2 - ink.midX, y: baseline - ascender))
    }
    if isWide {
        drawLine(args[4] + " " + args[5], baseline: line1Baseline)
    } else {
        drawLine(args[4], baseline: line1Baseline)
        drawLine(args[5], baseline: line2Baseline)
    }
    let (phone, frame) = framed(screenshot)
    let scale = min(phoneBox.width / frame.width, phoneBox.height / frame.height)
    // An iPhone shorter than its box sits in the middle of the space below the title.
    let isShorter = device == "iPhone Pro" && frame.height * scale < phoneBox.height - 1
    let top = isShorter ? (line2Baseline + 40 * s + canvas.height - frame.height * scale) / 2 : phoneBox.minY
    let rect = NSRect(x: phoneBox.midX - frame.midX * scale, y: top - frame.minY * scale,
                      width: CGFloat(phone.width) * scale, height: CGFloat(phone.height) * scale)
    phone.rep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

try! out.rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
print("Saved \(args[3])")
