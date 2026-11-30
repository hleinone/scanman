import XCTest
@testable import Scanman

final class FigureSelectionTests: XCTestCase {
    func testSelectingShowsItsPage() {
        var s = FigureSelection()
        XCTAssertNil(s.figure)
        XCTAssertEqual(s.shownPage(following: 3), 3)
        s.select("64cyhv", page: 7)
        XCTAssertEqual(s.figure, "64cyhv")
        XCTAssertEqual(s.shownPage(following: 6), 7, "the scan shows the selected image's page")
    }

    func testClickingElsewhereOrEscapeClears() {
        var s = FigureSelection()
        s.select("64cyhv", page: 7)
        s.select(nil, page: nil)
        XCTAssertEqual(s, FigureSelection())
        s.select("64cyhv", page: 7)
        s.clear()
        XCTAssertEqual(s, FigureSelection())
        // An id without a page (no such image) is no selection either.
        s.select("zzzzzz", page: nil)
        XCTAssertEqual(s, FigureSelection())
    }

    func testSwitchingModesClears() {
        var s = FigureSelection()
        s.select("4gksqk", page: 6)
        s.modeSwitched()
        XCTAssertEqual(s, FigureSelection())
    }

    func testScrollFollowToAnotherPageClearsWithinThePageKeeps() {
        var s = FigureSelection()
        s.select("64cyhv", page: 7)
        s.scanFollowed(toPage: 7)
        XCTAssertEqual(s.figure, "64cyhv")
        s.scanFollowed(toPage: 6)
        XCTAssertEqual(s, FigureSelection())
        XCTAssertEqual(s.shownPage(following: 6), 6, "no image selected that the scan doesn't show")
    }

    func testSelectingAnotherImageMovesTheSelection() {
        var s = FigureSelection()
        s.select("4gksqk", page: 6)
        s.select("64cyhv", page: 7)
        XCTAssertEqual(s.figure, "64cyhv")
        XCTAssertEqual(s.page, 7)
    }

    // MARK: Bringing an area into view without zooming

    func testPanRevealsWithoutZooming() {
        let visible = CGRect(x: 0, y: 100, width: 400, height: 300)
        // Already in view: nothing.
        XCTAssertNil(ScrollSync.panRevealing(CGRect(x: 50, y: 150, width: 100, height: 100), visible: visible))
        // Below: just enough to show its bottom.
        XCTAssertEqual(ScrollSync.panRevealing(CGRect(x: 50, y: 500, width: 100, height: 100), visible: visible, margin: 10),
                       CGPoint(x: 0, y: 310))
        // Above: its top at the top.
        XCTAssertEqual(ScrollSync.panRevealing(CGRect(x: 50, y: 20, width: 100, height: 100), visible: visible, margin: 10),
                       CGPoint(x: 0, y: 10))
        // Taller than the view: from its top, the view's size unchanged.
        XCTAssertEqual(ScrollSync.panRevealing(CGRect(x: 50, y: 600, width: 100, height: 500), visible: visible, margin: 10),
                       CGPoint(x: 0, y: 590))
    }
}

@MainActor
final class TextScrollSyncSelectionTests: XCTestCase {
    private func reading(page: Int) -> ScrollSync.Reading {
        .init(position: .init(page: page, fraction: 0.5), snippet: "", line: 1.0 / 3)
    }

    func testTheScanFollowingToAnotherPageClearsTheSelection() async throws {
        let sync = TextScrollSync()
        sync.select("64cyhv", page: 7)
        XCTAssertEqual(sync.shownPage, 7)
        // Scrolling within page 7 keeps it.
        sync.textScrolled(to: reading(page: 7))
        XCTAssertEqual(sync.selection.figure, "64cyhv")
        // Scrolling on to page 6: once the scan follows there, the selection is gone.
        sync.textScrolled(to: reading(page: 6))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(sync.selection.figure)
        XCTAssertEqual(sync.shownPage, 6)
    }

    func testSelectingAndClearingAndSwitchingModes() {
        let sync = TextScrollSync()
        sync.select("4gksqk", page: 6)
        XCTAssertEqual(sync.page, 6)
        sync.select(nil, page: nil)
        XCTAssertNil(sync.selection.figure)
        XCTAssertEqual(sync.shownPage, 6, "the scan stays on the page")
        sync.select("4gksqk", page: 6)
        sync.modeSwitched()
        XCTAssertNil(sync.selection.figure)
    }
}
