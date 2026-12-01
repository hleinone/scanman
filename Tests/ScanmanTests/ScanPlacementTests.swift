import XCTest
@testable import Scanman

final class ScanPlacementTests: XCTestCase {
    private let page = CGSize(width: 1000, height: 1400)
    private let view = CGSize(width: 500, height: 400)

    private func placement(_ fit: ZoomableImageView.FitMode, zoom: Double = 1, left: Double = 0, top: Double = 0.3,
                           page: Int = 3) -> ScanPlacement {
        ScanPlacement(fit: fit, zoom: zoom, left: left, top: top, page: page)
    }

    func testGoingForwardShowsTheTopOfTheNextPageAtTheSameZoomAndLeftEdge() {
        let place = placement(.none, zoom: 2, left: 0.25).entering(page: 4, pageSize: page, viewSize: view)
        XCTAssertEqual(place.magnification, 1, accuracy: 0.0001)   // 2 × fit width (0.5)
        XCTAssertEqual(place.origin.x, 250, accuracy: 0.0001)
        XCTAssertEqual(place.origin.y, 0, accuracy: 0.0001)
    }

    func testGoingBackShowsTheBottomOfThePreviousPage() {
        let place = placement(.none, zoom: 2, left: 0.25).entering(page: 2, pageSize: page, viewSize: view)
        XCTAssertEqual(place.magnification, 1, accuracy: 0.0001)
        XCTAssertEqual(place.origin.x, 250, accuracy: 0.0001)
        XCTAssertEqual(place.origin.y, 1000, accuracy: 0.0001)   // 1400 − 400 visible
    }

    func testTheSamePageStaysWhereItWas() {
        let place = placement(.none, zoom: 2, left: 0.25, top: 0.3).entering(page: 3, pageSize: page, viewSize: view)
        XCTAssertEqual(place.origin.y, 420, accuracy: 0.0001)
    }

    func testFitWidthFitsTheNewPagesWidthWhateverItsShape() {
        let wide = CGSize(width: 2000, height: 1400)
        let place = placement(.width, left: 0).entering(page: 4, pageSize: wide, viewSize: view)
        XCTAssertEqual(place.magnification, 0.25, accuracy: 0.0001)
        XCTAssertEqual(place.origin, .zero)
        let back = placement(.width).entering(page: 2, pageSize: wide, viewSize: view)
        XCTAssertEqual(back.origin.y, 0, accuracy: 0.0001)   // the whole height shows
        XCTAssertEqual(placement(.width).entering(page: 2, pageSize: page, viewSize: view).origin.y, 600, accuracy: 0.0001)
    }

    func testFitPageFitsTheWholePage() {
        let place = placement(.page).entering(page: 4, pageSize: page, viewSize: view)
        XCTAssertEqual(place.magnification, 400.0 / 1400, accuracy: 0.0001)
    }

    func testTheLeftEdgeAndZoomStayWithinThePage() {
        let place = placement(.none, zoom: 100, left: 0.9).entering(page: 4, pageSize: page, viewSize: view)
        XCTAssertEqual(place.magnification, 400.0 / 1400 * ZoomableImageView.maxZoom, accuracy: 0.0001)
        XCTAssertEqual(place.origin.x, 1000 - 500 / place.magnification, accuracy: 0.0001)
    }

    func testCurrentPlacementRoundTrips() {
        let current = ScanPlacement.current(fit: .none, magnification: 1, visible: CGRect(x: 250, y: 420, width: 500, height: 400),
                                            pageSize: page, viewWidth: 500, page: 3)
        XCTAssertEqual(current, placement(.none, zoom: 2, left: 0.25, top: 0.3))
    }

    // MARK: Following the text across a page boundary

    func testTheSnippetEndsWithItsParagraph() {
        let text = "Sivun viimeinen kappale.\n\u{E000}4\nSeuraavan sivun alku." as NSString
        XCTAssertEqual(ScrollSync.snippet(in: text, at: 6), "viimeinen kappale.")
        XCTAssertEqual(ScrollSync.snippet(in: "lyhyt" as NSString, at: 0), "lyhyt")
    }

    func testAShortMatchFarFromTheFractionDoesntCount() {
        func line(_ text: String, top: Double) -> TextLine {
            TextLine(text: text, box: CGRect(x: 0.1, y: 1 - top - 0.03, width: 0.8, height: 0.03), confidence: 1)
        }
        var lines = (0..<10).map { line(String(repeating: "x", count: 30), top: 0.05 + Double($0) * 0.09) }
        lines.insert(line("Kylän koulu aloitti", top: 0.3), at: 3)
        // 16 letters only ("kylänkoulualoitt…" is 17): found near the fraction, not far from it.
        let far = ScrollSync.scanY(snippet: "Kylän koulu aloitti", fraction: 0.95, lines: lines)
        XCTAssertGreaterThan(far, 0.6)
        // Near the fraction, it counts.
        XCTAssertEqual(ScrollSync.scanY(snippet: "Kylän koulu aloitti", fraction: 0.3, lines: lines), 0.3, accuracy: 0.0001)
    }

    @MainActor
    func testSteadyScrollingStillGoesToTheNextPage() async throws {
        let sync = TextScrollSync()
        func reading(_ page: Int, _ fraction: Double) -> ScrollSync.Reading {
            .init(position: .init(page: page, fraction: fraction), snippet: "", line: 1.0 / 3)
        }
        sync.textScrolled(to: reading(1, 0.9))
        XCTAssertEqual(sync.page, 1)
        // On page 2, a scroll every 50 ms: the scan doesn't wait for the scrolling to stop.
        for step in 0..<12 {
            sync.textScrolled(to: reading(2, Double(step) / 100))
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(sync.page, 2)
    }
}
