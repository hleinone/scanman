import XCTest
import AppKit
import SwiftUI
@testable import Scanman

/// The page view's zoom keeps to the chosen fit, however the view gets its size.
final class ZoomableImageViewTests: XCTestCase {
    private func pageImage() -> CGImage {
        let ctx = CGContext(data: nil, width: 1400, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1400, height: 2000))
        return ctx.makeImage()!
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(scrollView(in:)).first
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }

    /// Hosts the view at `start` size, then resizes it to each of `sizes` and checks the zoom.
    @MainActor private func check(_ mode: ZoomableImageView.FitMode, start: CGSize, sizes: [CGSize]) throws {
        let image = pageImage()
        var preferred = mode
        let binding = Binding(get: { preferred }, set: { preferred = $0 })
        let host = NSHostingView(rootView: ZoomableImageView(
            image: image, focus: nil, focusToken: 0, command: .init(kind: .none, token: 0), preferredFit: binding))
        host.frame = CGRect(origin: .zero, size: start)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 1000),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSView()
        window.contentView!.addSubview(host)
        settle()
        for size in sizes {
            host.frame = CGRect(origin: .zero, size: size)
            settle()
            let scroll = try XCTUnwrap(scrollView(in: host))
            let area = scroll.contentSize
            let expected = mode == .width ? area.width / 1400
                : min(area.width / 1400, area.height / 2000)
            XCTAssertEqual(scroll.magnification, expected, accuracy: 0.001, "\(mode) from \(start) at \(size)")
        }
    }

    @MainActor func testFitsWhenFirstLaidOutWithoutASize() throws {
        // SwiftUI may lay the view out at zero size first; it used to stay at 100% then.
        try check(.page, start: .zero, sizes: [CGSize(width: 500, height: 400)])
        try check(.width, start: .zero, sizes: [CGSize(width: 500, height: 400)])
    }

    @MainActor func testKeepsTheFitWhenResized() throws {
        let sizes = [CGSize(width: 700, height: 900), CGSize(width: 400, height: 300), CGSize(width: 600, height: 500)]
        try check(.page, start: CGSize(width: 300, height: 200), sizes: sizes)
        try check(.width, start: CGSize(width: 300, height: 200), sizes: sizes)
    }
}
