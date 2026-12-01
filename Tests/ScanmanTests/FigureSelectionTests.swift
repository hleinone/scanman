import XCTest
import AppKit
@testable import Scanman

final class FigureSelectionTests: XCTestCase {
    func testSelectingShowsItsPage() {
        var s = FigureSelection()
        XCTAssertNil(s.figure)
        XCTAssertEqual(s.shownPage(following: 3), 3)
        s.select("ef56gh", page: 7)
        XCTAssertEqual(s.figure, "ef56gh")
        XCTAssertEqual(s.shownPage(following: 6), 7, "the scan shows the selected image's page")
    }

    func testClickingElsewhereOrEscapeClears() {
        var s = FigureSelection()
        s.select("ef56gh", page: 7)
        s.select(nil, page: nil)
        XCTAssertEqual(s, FigureSelection())
        s.select("ef56gh", page: 7)
        s.clear()
        XCTAssertEqual(s, FigureSelection())
        // An id without a page (no such image) is no selection either.
        s.select("zzzzzz", page: nil)
        XCTAssertEqual(s, FigureSelection())
    }

    func testClickingTextClears() {
        var s = FigureSelection()
        s.select("ab12cd", page: 6)
        s.textClicked()
        XCTAssertEqual(s, FigureSelection())
    }

    func testSwitchingModesClears() {
        var s = FigureSelection()
        s.select("ab12cd", page: 6)
        s.modeSwitched()
        XCTAssertEqual(s, FigureSelection())
    }

    func testScrollFollowToAnotherPageClearsWithinThePageKeeps() {
        var s = FigureSelection()
        s.select("ef56gh", page: 7)
        s.scanFollowed(toPage: 7)
        XCTAssertEqual(s.figure, "ef56gh")
        s.scanFollowed(toPage: 6)
        XCTAssertEqual(s, FigureSelection())
        XCTAssertEqual(s.shownPage(following: 6), 6, "no image selected that the scan doesn't show")
    }

    func testSelectingAnotherImageMovesTheSelection() {
        var s = FigureSelection()
        s.select("ab12cd", page: 6)
        s.select("ef56gh", page: 7)
        XCTAssertEqual(s.figure, "ef56gh")
        XCTAssertEqual(s.page, 7)
    }

    // MARK: Bringing an area into view without zooming

    func testPanRevealsWithoutZooming() {
        let visible = CGRect(x: 0, y: 100, width: 400, height: 300)
        // Already in view: nothing.
        XCTAssertNil(ZoomableImageView.panRevealing(CGRect(x: 50, y: 150, width: 100, height: 100), visible: visible))
        // Below: just enough to show its bottom.
        XCTAssertEqual(ZoomableImageView.panRevealing(CGRect(x: 50, y: 500, width: 100, height: 100), visible: visible, margin: 10),
                       CGPoint(x: 0, y: 310))
        // Above: its top at the top.
        XCTAssertEqual(ZoomableImageView.panRevealing(CGRect(x: 50, y: 20, width: 100, height: 100), visible: visible, margin: 10),
                       CGPoint(x: 0, y: 10))
        // Taller than the view: from its top, the view's size unchanged.
        XCTAssertEqual(ZoomableImageView.panRevealing(CGRect(x: 50, y: 600, width: 100, height: 500), visible: visible, margin: 10),
                       CGPoint(x: 0, y: 590))
    }
}

@MainActor
final class DocumentViewSyncSelectionTests: XCTestCase {
    private func reading(page: Int) -> ScrollSync.FollowPoint {
        .init(position: .init(page: page, fraction: 0.5), line: 1.0 / 3)
    }

    func testTheScanFollowingToAnotherPageClearsTheSelection() async throws {
        let clock = ManualClock()
        let sync = DocumentViewSync(clock: clock)
        sync.select("ef56gh", page: 7)
        XCTAssertEqual(sync.shownPage, 7)
        // Scrolling within page 7 keeps it.
        sync.textScrolled(to: reading(page: 7))
        XCTAssertEqual(sync.selection.figure, "ef56gh")
        // Scrolling on to page 6: once the scan follows there, the selection is gone.
        sync.textScrolled(to: reading(page: 6))
        await clock.advance(by: .milliseconds(300))
        XCTAssertNil(sync.selection.figure)
        XCTAssertEqual(sync.shownPage, 6)
    }

    /// Clicking an image whose page the scan doesn't show: a follow still waiting from the
    /// scrolling before must not take the scan back and clear the selection.
    func testASelectionCancelsAFollowStillWaiting() async throws {
        let clock = ManualClock()
        let sync = DocumentViewSync(clock: clock)
        sync.textScrolled(to: reading(page: 5))   // waits to switch pages
        sync.select("ef56gh", page: 7)
        await clock.advance(by: .milliseconds(300))
        XCTAssertEqual(sync.selection.figure, "ef56gh")
        XCTAssertEqual(sync.shownPage, 7)
    }

    /// Clicking text: the scan goes to its page at once, aligned there, and a selected image
    /// is let go.
    func testClickingTextGoesToItsPageAndClearsTheSelection() {
        let sync = DocumentViewSync()
        sync.select("ef56gh", page: 7)
        sync.textClicked(.init(position: .init(page: 4, fraction: 0.3), line: 0.6))
        XCTAssertNil(sync.selection.figure)
        XCTAssertEqual(sync.shownPage, 4)
        XCTAssertEqual(sync.target?.page, 4)
        XCTAssertEqual(sync.target?.line, 0.6)
    }

    /// What the app scrolls (bringing a selected image into view) isn't the user's scrolling.
    func testTheAppsOwnScrollingIsNotTheUsers() throws {
        let scroll = SyncScrollView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0))
        scroll.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: cg)))
        XCTAssertTrue(scroll.isUserScrolling)
        var inside: Bool?
        scroll.scrollProgrammatically { inside = scroll.isUserScrolling }
        XCTAssertEqual(inside, false)
        XCTAssertTrue(scroll.isUserScrolling)
    }

    func testSelectingAndClearingAndSwitchingModes() {
        let sync = DocumentViewSync()
        sync.select("ab12cd", page: 6)
        XCTAssertEqual(sync.page, 6)
        sync.select(nil, page: nil)
        XCTAssertNil(sync.selection.figure)
        XCTAssertEqual(sync.shownPage, 6, "the scan stays on the page")
        sync.select("ab12cd", page: 6)
        sync.modeSwitched()
        XCTAssertNil(sync.selection.figure)
    }
}
