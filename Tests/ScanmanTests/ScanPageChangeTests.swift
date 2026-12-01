import XCTest
import AppKit
import SwiftUI
@testable import Scanman

/// The scan going to another page while it follows the text: placed at once at the new page's
/// top (going forward) or bottom (going back), at the same zoom, then eased to the place the
/// text is at, never by way of the page's middle.
@MainActor
final class ScanPageChangeTests: XCTestCase {
    private func image(width: Int = 1000, height: Int = 2000) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.setFillColor(gray: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// Shows page `number` in a fresh scan view (as a page change does), following the text
    /// to `follow`, and returns the scroll offsets seen over the next 400 ms, and the view.
    private func showPage(_ number: Int, follow: ZoomableImageView.Follow, memory: ScanPlacementMemory,
                          window: NSWindow) -> (offsets: [CGFloat], scroll: NSScrollView) {
        let view = ZoomableImageView(image: image(), focus: nil, focusToken: 0,
                                     command: .init(kind: .none, token: 0), preferredFit: .constant(.width),
                                     follow: follow, placement: memory, pageNumber: number)
        let host = NSHostingView(rootView: view.frame(width: 400, height: 300))
        host.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        window.contentView = host
        var offsets: [CGFloat] = []
        var scroll: NSScrollView?
        let end = Date().addingTimeInterval(0.4)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 120))
            scroll = scroll ?? Self.find(NSScrollView.self, in: host)
            if let scroll, scroll.magnification > 0 { offsets.append(scroll.contentView.bounds.minY) }
        }
        return (offsets, scroll!)
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        (view as? T) ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    func testGoingToTheNextPageStartsAtItsTopAndEasesDownNeverPastTheText() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        let memory = ScanPlacementMemory()
        // Page 3 followed to its end.
        let before = showPage(3, follow: .init(y: 0.95, at: 1.0 / 3, token: 1), memory: memory, window: window)
        let bottom = try XCTUnwrap(before.offsets.last)
        XCTAssertGreaterThan(bottom, 1000)
        // Page 4: the text is a fifth of the way down it.
        let after = showPage(4, follow: .init(y: 0.2, at: 1.0 / 3, forward: true, token: 2), memory: memory, window: window)
        let target = 0.2 * 2000 - 300 / after.scroll.magnification / 3
        XCTAssertEqual(after.offsets.first ?? -1, 0, accuracy: 1, "starts at the top")
        XCTAssertEqual(after.offsets.last ?? -1, target, accuracy: 1.5, "ends where the text is (to the pixel)")
        // On the way: only down, never past the text, so never the middle of the page.
        XCTAssertTrue(zip(after.offsets.dropFirst(), after.offsets).allSatisfy { $0 >= $1 - 1.5 })
        XCTAssertTrue(after.offsets.allSatisfy { $0 <= target + 1.5 })
        XCTAssertEqual(after.scroll.magnification, 0.4, accuracy: 0.001, "fit width kept")
    }

    func testGoingBackStartsAtTheBottomOfThePageBefore() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        let memory = ScanPlacementMemory()
        _ = showPage(5, follow: .init(y: 0.05, at: 1.0 / 3, token: 1), memory: memory, window: window)
        let after = showPage(4, follow: .init(y: 0.5, at: 1.0 / 3, forward: false, token: 2), memory: memory, window: window)
        let bottom = 2000 - 300 / after.scroll.magnification
        let target = 0.5 * 2000 - 300 / after.scroll.magnification / 3
        XCTAssertEqual(after.offsets.first ?? -1, bottom, accuracy: 1, "starts at the bottom")
        XCTAssertEqual(after.offsets.last ?? -1, target, accuracy: 1.5)
        XCTAssertTrue(zip(after.offsets.dropFirst(), after.offsets).allSatisfy { $0 <= $1 + 1.5 }, "only up")
        XCTAssertTrue(after.offsets.allSatisfy { $0 >= target - 1.5 })
    }
}
