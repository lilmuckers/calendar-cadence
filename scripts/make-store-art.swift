// App Store creative assets (iOS 27+): the Universal asset (header and search results) and the
// product page header, from a Simulator screenshot of the desk display.
//
// Usage:
//   swift scripts/make-store-art.swift <desk-landscape.png> [output-dir]
//
// Take the screenshot in the iPhone 18 Pro Max Simulator, landscape, launched with
//   -previewDesk hero -previewClock 10:25
// (xcrun simctl io <device> screenshot desk.png). It must be 2868 × 1320.
//
// Specs (App Store Connect → Creative assets): PNG, no alpha.
//   Universal  5244 × 2950 (16:9), art safe area 1402 × 962
//   Header     3840 × 1646 (21:9), art safe area 1646 × 661, centred
// The phone (the one thing that matters) sits inside the safe area; the burst and rings around it
// are the "auxiliary art" that may be cropped. No text: the App Store shows the name beside it.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count > 1, let shot = NSImage(contentsOfFile: args[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write("usage: swift scripts/make-store-art.swift <desk-landscape.png> [output-dir]\n".data(using: .utf8)!)
    exit(1)
}
let outDir = URL(fileURLWithPath: args.count > 2 ? args[2] : "docs/app-store/art", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

struct Asset {
    var name: String
    var width: Int
    var height: Int
    /// Where the phone goes (CoreGraphics coordinates, origin bottom-left): inside the art safe area.
    var phone: CGRect
}

/// The phone, `height` tall, centred on `center`.
func phoneRect(center: CGPoint, height: CGFloat) -> CGRect {
    let bezel = height * 0.045
    let screenH = height - 2 * bezel
    let screenW = screenH * CGFloat(shot.width) / CGFloat(shot.height)
    let w = screenW + 2 * bezel
    return CGRect(x: center.x - w / 2, y: center.y - height / 2, width: w, height: height)
}

// Universal: the safe area is 1402 wide, centred. Apple's y offset (660) isn't centred, so keep the
// phone inside both readings (660–1622 and centred 994–1956, top-left origin): 994–1622, 628 tall.
// In bottom-left coordinates that band is 1328–1956; its centre is 1642.
let universal = Asset(name: "universal-5244x2950", width: 5244, height: 2950,
                      phone: phoneRect(center: CGPoint(x: 2622, y: 2950 - 1308), height: 620))
// Header: safe area 1646 × 661, centred.
let header = Asset(name: "header-3840x1646", width: 3840, height: 1646,
                   phone: phoneRect(center: CGPoint(x: 1920, y: 823), height: 640))

func render(_ a: Asset) throws {
    let w = CGFloat(a.width), h = CGFloat(a.height)
    // RGB with no alpha channel: the App Store rejects transparency.
    guard let ctx = CGContext(data: nil, width: a.width, height: a.height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("no context") }
    let center = CGPoint(x: a.phone.midX, y: a.phone.midY)
    let reach = hypot(max(center.x, w - center.x), max(center.y, h - center.y))

    // Background: the icon's pink → orange → yellow, corner to corner.
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [rgb(0xFF5E8A), rgb(0xFF9A3C), rgb(0xFFD23F)] as CFArray,
                              locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])

    // Burst rays from behind the phone, as on the icon.
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.setFillColor(rgb(0xFFFFFF, 0.09))
    let rays = 24
    for i in 0..<rays where i % 2 == 0 {
        let a0 = CGFloat(i) / CGFloat(rays) * 2 * .pi, a1 = CGFloat(i + 1) / CGFloat(rays) * 2 * .pi
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: cos(a0) * reach * 1.1, y: sin(a0) * reach * 1.1))
        ctx.addLine(to: CGPoint(x: cos(a1) * reach * 1.1, y: sin(a1) * reach * 1.1))
        ctx.closePath()
    }
    ctx.fillPath()
    ctx.restoreGState()

    // Rings spreading out from the phone: the countdown ticking towards the meeting.
    let unit = a.phone.height
    for (i, alpha) in [0.30, 0.22, 0.15, 0.10, 0.06].enumerated() {
        let r = unit * (0.95 + CGFloat(i) * 0.42)
        ctx.setStrokeColor(rgb(0xFFFFFF, alpha))
        ctx.setLineWidth(unit * 0.012)
        ctx.strokeEllipse(in: CGRect(x: center.x - r * 1.35, y: center.y - r, width: r * 2.7, height: r * 2))
    }

    // Warm glow behind the phone.
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [rgb(0xFFFFFF, 0.45), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: unit * 1.4, options: [])

    // The phone: shadow, black bezel, then the screenshot with its rounded corners.
    let body = a.phone
    let bezel = body.height * 0.045
    let bodyPath = CGPath(roundedRect: body, cornerWidth: body.height * 0.16, cornerHeight: body.height * 0.16, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -unit * 0.06), blur: unit * 0.16, color: rgb(0x5A1030, 0.55))
    ctx.addPath(bodyPath)
    ctx.setFillColor(rgb(0x0B0B10))
    ctx.fillPath()
    ctx.restoreGState()
    // A thin metal edge.
    ctx.addPath(bodyPath)
    ctx.setStrokeColor(rgb(0x5C5C66))
    ctx.setLineWidth(body.height * 0.008)
    ctx.strokePath()

    let screen = body.insetBy(dx: bezel, dy: bezel)
    let screenRadius = screen.height * 0.13
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: screenRadius, cornerHeight: screenRadius, transform: nil))
    ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(shot, in: screen)
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { fatalError("no image") }
    let url = outDir.appendingPathComponent(a.name + ".png")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { fatalError("no destination") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("couldn't write \(url.path)") }
    print("Wrote \(url.path)")
}

guard shot.width == 2868, shot.height == 1320 else {
    FileHandle.standardError.write("expected a 2868 × 1320 landscape screenshot, got \(shot.width) × \(shot.height)\n".data(using: .utf8)!)
    exit(1)
}
try render(universal)
try render(header)
