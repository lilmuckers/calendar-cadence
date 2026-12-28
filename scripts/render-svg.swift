// Renders an SVG to a transparent PNG with WebKit.
//   swift scripts/render-svg.swift in.svg out.png SIZE [--opaque]
// --opaque: no alpha channel (an iPhone app icon must have none).
import AppKit
import WebKit

let opaque = CommandLine.arguments.contains("--opaque")
let args = CommandLine.arguments.filter { $0 != "--opaque" }
guard args.count == 4, let size = Double(args[3]) else {
    FileHandle.standardError.write("usage: render-svg.swift in.svg out.png SIZE [--opaque]\n".data(using: .utf8)!)
    exit(2)
}
let svg = try String(contentsOfFile: args[1], encoding: .utf8)
let html = """
<html><head><style>html,body{margin:0;background:transparent;overflow:hidden}
svg{width:\(Int(size))px;height:\(Int(size))px;display:block}</style></head><body>\(svg)</body></html>
"""

final class Renderer: NSObject, WKNavigationDelegate {
    let web: WKWebView
    let out: String
    let size: Double
    init(size: Double, out: String) {
        self.size = size
        self.out = out
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        web.setValue(false, forKey: "drawsBackground")
        super.init()
        web.navigationDelegate = self
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let cfg = WKSnapshotConfiguration()
            cfg.rect = NSRect(x: 0, y: 0, width: self.size, height: self.size)
            // snapshotWidth is in points; the bitmap comes out at the screen's backing scale.
            cfg.snapshotWidth = NSNumber(value: self.size / (NSScreen.main?.backingScaleFactor ?? 1))
            webView.takeSnapshot(with: cfg) { img, err in
                guard let img, var cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    print("snapshot failed: \(String(describing: err))"); exit(1)
                }
                if opaque, let flat = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                    flat.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                    cg = flat.makeImage()!
                }
                let rep = NSBitmapImageRep(cgImage: cg)
                rep.size = NSSize(width: self.size, height: self.size)
                try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: self.out))
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared
let r = Renderer(size: size, out: args[2])
r.web.loadHTMLString(html, baseURL: nil)
app.run()
