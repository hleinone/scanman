import AppKit
import WebKit

// Renders the app icon SVG to icon_<size>.png (16…1024 px) with WebKit, which supports the
// SVG filters and gradients the icon uses. Rendered once at 2048 px, then scaled down.
// Usage: render-icon <svg> <output folder>   (run by scripts/make-icon.sh)

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write(Data("usage: render-icon <svg> <output folder>\n".utf8))
    exit(2)
}
let svg = try String(contentsOfFile: args[1], encoding: .utf8)
let outDir = URL(fileURLWithPath: args[2])
let master: CGFloat = 2048

final class Renderer: NSObject, WKNavigationDelegate {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: master, height: master))
    var done = false

    func start() {
        // Transparent page, so everything outside the rounded square stays transparent.
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        let html = """
        <html><head><style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}
        svg{display:block;width:\(Int(master))px;height:\(Int(master))px}</style></head><body>\(svg)</body></html>
        """
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let config = WKSnapshotConfiguration()
        config.rect = NSRect(x: 0, y: 0, width: master, height: master)
        config.snapshotWidth = NSNumber(value: Double(master))
        config.afterScreenUpdates = true
        webView.takeSnapshot(with: config) { image, error in
            guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                FileHandle.standardError.write(Data("snapshot failed: \(String(describing: error))\n".utf8))
                exit(1)
            }
            for size in [16, 32, 64, 128, 256, 512, 1024] {
                let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
                let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
                try! rep.representation(using: .png, properties: [:])!
                    .write(to: outDir.appendingPathComponent("icon_\(size).png"))
            }
            self.done = true
        }
    }
}

_ = NSApplication.shared
let renderer = Renderer()
renderer.start()
while !renderer.done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
