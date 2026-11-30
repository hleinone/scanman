import XCTest
import AppKit
import SwiftUI
@testable import Scanman

/// Drives the page view's image-area editing with synthesized mouse and key events.
@MainActor
final class ImageAreaEditingViewTests: XCTestCase {
    private var window: NSWindow!
    private var page: ZoomableImageView.PageView!
    private var added: [CGRect] = []
    private var changed: [(String, Quad)] = []
    private var removed: [String] = []

    private func pageImage() -> CGImage {
        let ctx = CGContext(data: nil, width: 1000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
        return ctx.makeImage()!
    }

    private func host(figures: [Figure], editing: Bool) throws {
        var fit = ZoomableImageView.FitMode.page
        let view = ZoomableImageView(
            image: pageImage(), focus: nil, focusToken: 0, command: .init(kind: .none, token: 0),
            preferredFit: Binding(get: { fit }, set: { fit = $0 }),
            figures: figures, editingFigures: editing,
            onFigureAdded: { [unowned self] in added.append($0) },
            onFigureChanged: { [unowned self] in changed.append(($0, $1)) },
            onFigureRemoved: { [unowned self] in removed.append($0) })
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

    func testDrawingANewArea() throws {
        try host(figures: [], editing: true)
        drag(from: CGPoint(x: 0.2, y: 0.3), to: CGPoint(x: 0.6, y: 0.5))
        let rect = try XCTUnwrap(added.first)
        XCTAssertEqual(rect.minX, 0.2, accuracy: 0.01)
        XCTAssertEqual(rect.minY, 0.3, accuracy: 0.01)
        XCTAssertEqual(rect.width, 0.4, accuracy: 0.01)
        XCTAssertEqual(rect.height, 0.2, accuracy: 0.01)
        // A click isn't an area.
        drag(from: CGPoint(x: 0.8, y: 0.8), to: CGPoint(x: 0.801, y: 0.801))
        XCTAssertEqual(added.count, 1)
    }

    func testMovingResizingAndRemoving() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.3), source: .user)
        try host(figures: [figure], editing: true)
        // Drag the inside: moves.
        drag(from: CGPoint(x: 0.4, y: 0.35), to: CGPoint(x: 0.5, y: 0.45))
        let moved = try XCTUnwrap(changed.last)
        XCTAssertEqual(moved.0, "f1")
        XCTAssertEqual(moved.1.boundingBox.minX, 0.3, accuracy: 0.01)
        XCTAssertEqual(moved.1.boundingBox.minY, 0.3, accuracy: 0.01)
        XCTAssertEqual(moved.1.boundingBox.width, 0.4, accuracy: 0.001)
        // Drag the right edge: moves that side.
        drag(from: CGPoint(x: 0.6, y: 0.35), to: CGPoint(x: 0.7, y: 0.35))
        let resized = try XCTUnwrap(changed.last)
        XCTAssertEqual(resized.1.boundingBox.minX, 0.2, accuracy: 0.01)
        XCTAssertEqual(resized.1.boundingBox.width, 0.5, accuracy: 0.01)
        // Drag the bottom-right corner: only that corner moves, the shape becomes a skewed quad.
        drag(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.65, y: 0.55))
        let skewed = try XCTUnwrap(changed.last).1
        XCTAssertEqual(skewed.bottomRight.x, 0.65, accuracy: 0.01)
        XCTAssertEqual(skewed.bottomRight.y, 0.55, accuracy: 0.01)
        XCTAssertEqual(skewed.topRight.x, 0.6, accuracy: 0.01)
        XCTAssertEqual(skewed.bottomLeft.y, 0.5, accuracy: 0.01)
        // A corner dragged across the shape would fold it: refused, so nothing changes.
        let count = changed.count
        drag(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.1, y: 0.1))
        XCTAssertEqual(changed.count, count)
        // The area is selected now: Delete removes it.
        XCTAssertEqual(page.selectedID, "f1")
        key(51)
        XCTAssertEqual(removed, ["f1"])
        XCTAssertNil(page.selectedID)
    }

    func testEscDeselectsAndOptionDragDoesntEdit() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.3), source: .user)
        try host(figures: [figure], editing: true)
        page.mouseDown(with: event(.leftMouseDown, at: CGPoint(x: 0.4, y: 0.3)))
        page.mouseUp(with: event(.leftMouseUp, at: CGPoint(x: 0.4, y: 0.3)))
        XCTAssertEqual(page.selectedID, "f1")
        key(53)
        XCTAssertNil(page.selectedID)
        drag(from: CGPoint(x: 0.4, y: 0.3), to: CGPoint(x: 0.6, y: 0.6), flags: .option)
        XCTAssertTrue(changed.isEmpty)
        XCTAssertTrue(added.isEmpty)
    }

    func testNotEditingDragDoesntTouchAreas() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.3), source: .user)
        try host(figures: [figure], editing: false)
        drag(from: CGPoint(x: 0.4, y: 0.3), to: CGPoint(x: 0.6, y: 0.6))
        drag(from: CGPoint(x: 0.8, y: 0.8), to: CGPoint(x: 0.9, y: 0.9))
        XCTAssertTrue(changed.isEmpty)
        XCTAssertTrue(added.isEmpty)
        XCTAssertFalse(page.acceptsFirstResponder)
    }

    func testActiveAreaIsEditableWithoutEditingOrFocus() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.3), source: .user)
        let other = Figure(id: "f2", rect: CGRect(x: 0.2, y: 0.6, width: 0.4, height: 0.2), source: .user)
        try host(figures: [figure, other], editing: false)
        var selections: [String?] = []
        page.onSelect = { selections.append($0) }
        page.activeID = "f1"
        XCTAssertEqual(page.selectedID, "f1")
        // The text already knows: no round trip.
        XCTAssertTrue(selections.isEmpty)
        drag(from: CGPoint(x: 0.4, y: 0.35), to: CGPoint(x: 0.5, y: 0.45))
        XCTAssertEqual(changed.last?.0, "f1")
        XCTAssertFalse(page.acceptsFirstResponder)
        XCTAssertFalse(window.firstResponder === page)
        // Other areas still only pan.
        let count = changed.count
        drag(from: CGPoint(x: 0.4, y: 0.7), to: CGPoint(x: 0.5, y: 0.75))
        XCTAssertEqual(changed.count, count)
        // The cursor leaving the tag deselects.
        page.activeID = nil
        XCTAssertNil(page.selectedID)
    }

    func testDrawingATagsArea() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.3), source: .user)
        try host(figures: [figure], editing: false)
        var drawn: [(String, CGRect)] = []
        page.onDrawn = { drawn.append(($0, $1)) }
        page.drawID = "new001"
        // Even over an existing area, the drag draws the new one.
        drag(from: CGPoint(x: 0.3, y: 0.3), to: CGPoint(x: 0.7, y: 0.9))
        XCTAssertEqual(drawn.first?.0, "new001")
        XCTAssertEqual(drawn.first?.1.minX ?? 0, 0.3, accuracy: 0.01)
        XCTAssertEqual(drawn.first?.1.maxY ?? 0, 0.9, accuracy: 0.01)
        XCTAssertTrue(added.isEmpty)
        XCTAssertTrue(changed.isEmpty)
        // Once it arrives with that id while its tag has the cursor, it's the selected one.
        page.activeID = "new001"
        page.drawID = nil
        page.figures = [figure, Figure(id: "new001", rect: drawn[0].1, source: .user)]
        XCTAssertEqual(page.selectedID, "new001")
    }

    func testActiveAreaIsScrolledIntoView() throws {
        let figure = Figure(id: "f1", rect: CGRect(x: 0.7, y: 0.8, width: 0.2, height: 0.1), source: .user)
        try host(figures: [figure], editing: false)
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
