import XCTest
import AppKit
import SwiftUI
@testable import Scanman

/// Drives the page view's image-area editing with synthesized mouse and key events.
@MainActor
final class ImageAreaEditingViewTests: XCTestCase {
    private var window: NSWindow!
    private var page: ZoomableImageView.PageView!
    private var cancelled: [String] = []
    private var changed: [(String, Quad)] = []
    private var removed: [String] = []

    private func pageImage() -> CGImage {
        let ctx = CGContext(data: nil, width: 1000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
        return ctx.makeImage()!
    }

    private func host(figures: [Figure]) throws {
        var fit = ZoomableImageView.FitMode.page
        let view = ZoomableImageView(
            image: pageImage(), focus: nil, focusToken: 0, command: .init(kind: .none, token: 0),
            preferredFit: Binding(get: { fit }, set: { fit = $0 }),
            figures: figures,
            onFigureChanged: { [unowned self] in changed.append(($0, $1)) },
            onFigureRemoved: { [unowned self] in removed.append($0) },
            onDrawCancelled: { [unowned self] in cancelled.append($0) })
        let hosting = NSHostingView(rootView: view.frame(width: 500, height: 500))
        hosting.frame = CGRect(x: 0, y: 0, width: 500, height: 500)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = hosting
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        func find(_ v: NSView) -> ZoomableImageView.PageView? {
            (v as? ZoomableImageView.PageView) ?? v.subviews.lazy.compactMap(find).first
        }
        page = try XCTUnwrap(find(hosting))
    }

    /// A mouse event at a normalized page point (origin top-left).
    private func event(_ type: NSEvent.EventType, at p: CGPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        let local = CGPoint(x: p.x * page.bounds.width, y: p.y * page.bounds.height)
        let inWindow = page.convert(local, to: nil)
        return NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: flags, timestamp: 0,
                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                  clickCount: clicks, pressure: 1)!
    }

    private func drag(from a: CGPoint, to b: CGPoint, flags: NSEvent.ModifierFlags = []) {
        page.mouseDown(with: event(.leftMouseDown, at: a, flags: flags))
        page.mouseDragged(with: event(.leftMouseDragged, at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), flags: flags))
        page.mouseDragged(with: event(.leftMouseDragged, at: b, flags: flags))
        page.mouseUp(with: event(.leftMouseUp, at: b, flags: flags))
    }

    private func key(_ code: UInt16) {
        page.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: "",
                                            charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
    }

    private func click(_ p: CGPoint) {
        page.mouseDown(with: event(.leftMouseDown, at: p))
        page.mouseUp(with: event(.leftMouseUp, at: p))
    }

    private let first = Figure(id: "f1", rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.3), source: .user)
    private let second = Figure(id: "f2", rect: CGRect(x: 0.2, y: 0.6, width: 0.4, height: 0.2), source: .user)

    /// Nothing selected: drags only move the page; nothing is drawn, moved or changed.
    func testWithNothingSelectedDragsMoveThePage() throws {
        try host(figures: [first])
        drag(from: CGPoint(x: 0.4, y: 0.3), to: CGPoint(x: 0.6, y: 0.6))
        drag(from: CGPoint(x: 0.8, y: 0.8), to: CGPoint(x: 0.9, y: 0.9))
        XCTAssertTrue(changed.isEmpty)
        XCTAssertNil(page.selectedID)
        XCTAssertFalse(page.acceptsFirstResponder)
    }

    /// Clicking an area selects it (editing starts); clicking another selects that one;
    /// clicking outside lets it go (editing ends).
    func testClickingSelectsAndClickingOutsideDeselects() throws {
        try host(figures: [first, second])
        var selections: [String?] = []
        page.onSelect = { selections.append($0) }
        click(CGPoint(x: 0.4, y: 0.35))
        XCTAssertEqual(page.selectedID, "f1")
        XCTAssertTrue(page.acceptsFirstResponder)
        click(CGPoint(x: 0.4, y: 0.7))
        XCTAssertEqual(page.selectedID, "f2")
        click(CGPoint(x: 0.9, y: 0.95))
        XCTAssertNil(page.selectedID)
        XCTAssertEqual(selections, ["f1", "f2", nil])
    }

    /// The selected area's corners and edges change it; dragging inside it moves the page,
    /// not the area; Delete removes it, Escape lets it go.
    func testTheSelectedAreasHandles() throws {
        try host(figures: [first])
        click(CGPoint(x: 0.4, y: 0.35))
        // Inside: pans, the area stays.
        drag(from: CGPoint(x: 0.4, y: 0.35), to: CGPoint(x: 0.5, y: 0.45))
        XCTAssertTrue(changed.isEmpty)
        XCTAssertEqual(page.selectedID, "f1", "a drag isn't a click: still selected")
        // The right edge moves that side.
        drag(from: CGPoint(x: 0.6, y: 0.35), to: CGPoint(x: 0.7, y: 0.35))
        let resized = try XCTUnwrap(changed.last)
        XCTAssertEqual(resized.1.boundingBox.minX, 0.2, accuracy: 0.01)
        XCTAssertEqual(resized.1.boundingBox.width, 0.5, accuracy: 0.01)
        // A corner moves alone; one that would fold the shape is refused.
        drag(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.65, y: 0.55))
        let skewed = try XCTUnwrap(changed.last).1
        XCTAssertEqual(skewed.bottomRight.x, 0.65, accuracy: 0.01)
        XCTAssertEqual(skewed.topRight.x, 0.6, accuracy: 0.01)
        let count = changed.count
        drag(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.1, y: 0.1))
        XCTAssertEqual(changed.count, count)
        key(53)
        XCTAssertNil(page.selectedID)
        click(CGPoint(x: 0.4, y: 0.35))
        key(51)
        XCTAssertEqual(removed, ["f1"])
        XCTAssertNil(page.selectedID)
    }

    /// Selected from the text (its tag has the cursor): editable at once, without a round trip.
    func testSelectedFromTheText() throws {
        try host(figures: [first, second])
        var selections: [String?] = []
        page.onSelect = { selections.append($0) }
        page.activeID = "f1"
        XCTAssertEqual(page.selectedID, "f1")
        XCTAssertTrue(selections.isEmpty)
        drag(from: CGPoint(x: 0.6, y: 0.35), to: CGPoint(x: 0.7, y: 0.35))
        XCTAssertEqual(changed.last?.0, "f1")
        page.activeID = nil
        XCTAssertNil(page.selectedID)
    }

    /// Crosshair mode (Lisää kuva, or a tag without an area): a drag draws the area, even over
    /// another; a click without a drag, or Escape, gives it up.
    func testDrawingATagsArea() throws {
        try host(figures: [first])
        var drawn: [(String, CGRect)] = []
        page.onDrawn = { drawn.append(($0, $1)) }
        page.drawID = "new001"
        XCTAssertTrue(page.acceptsFirstResponder)
        drag(from: CGPoint(x: 0.3, y: 0.3), to: CGPoint(x: 0.7, y: 0.9))
        XCTAssertEqual(drawn.first?.0, "new001")
        XCTAssertEqual(drawn.first?.1.minX ?? 0, 0.3, accuracy: 0.01)
        XCTAssertEqual(drawn.first?.1.maxY ?? 0, 0.9, accuracy: 0.01)
        XCTAssertTrue(changed.isEmpty)
        XCTAssertTrue(cancelled.isEmpty)
        // Once it arrives with that id, it's the selected one.
        page.activeID = "new001"
        page.drawID = nil
        page.figures = [first, Figure(id: "new001", rect: drawn[0].1, source: .user)]
        XCTAssertEqual(page.selectedID, "new001")
        // A click without a drag gives drawing up; so does Escape.
        page.drawID = "new002"
        click(CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(cancelled, ["new002"])
        key(53)
        XCTAssertEqual(cancelled, ["new002", "new002"])
        XCTAssertEqual(drawn.count, 1)
    }

    func testActiveAreaIsScrolledIntoView() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.7, y: 0.8, width: 0.2, height: 0.1), source: .user)
        try host(figures: [figure])
        let scroll = try XCTUnwrap(page.enclosingScrollView)
        scroll.magnification = 4
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        let zoom = scroll.magnification
        page.activeID = "f1"
        let visible = scroll.contentView.bounds
        let area = CGRect(x: 0.7 * page.bounds.width, y: 0.8 * page.bounds.height,
                          width: 0.2 * page.bounds.width, height: 0.1 * page.bounds.height)
        // Moved to, never zoomed: the zoom (and so the fit mode) stays; an area bigger than
        // the view shows from its top-left corner.
        XCTAssertEqual(scroll.magnification, zoom, accuracy: 0.0001)
        XCTAssertTrue(visible.contains(CGPoint(x: area.minX + 1, y: area.minY + 1)), "\(visible) should show the start of \(area)")
        XCTAssertTrue(visible.intersects(area))
    }
}
