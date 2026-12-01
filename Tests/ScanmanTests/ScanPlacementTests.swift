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

/// The scan following the text smoothly: as the reading line moves through the text, the place
/// on the scan moves on steadily, never back, from one line to the next.
final class ScanFollowSmoothnessTests: XCTestCase {
    private let paragraph = "Kylän koulu aloitti toimintansa syksyllä uudessa rakennuksessa, jonka kyläläiset "
        + "olivat rakentaneet talkoilla kesän aikana. Ensimmäisenä vuonna oppilaita oli kaksikymmentä, "
        + "ja opettajana toimi naapurikylästä muuttanut nuori opettaja, joka asui koulun yläkerrassa."

    /// The paragraph wrapped at `width` characters, as lines.
    private func wrapped(_ text: String, width: Int) -> [String] {
        var lines: [String] = [], line = ""
        for word in text.split(separator: " ") {
            if !line.isEmpty, line.count + 1 + word.count > width { lines.append(line); line = "" }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    /// The scan's lines: the paragraph wrapped narrower than the text view does, top-down.
    private var scanLines: [TextLine] {
        wrapped(paragraph, width: 45).enumerated().map { index, text in
            TextLine(text: text, box: CGRect(x: 0.1, y: 1 - (0.2 + Double(index) * 0.05) - 0.03, width: 0.8, height: 0.03),
                     confidence: 1)
        }
    }

    func testThePlaceOnTheScanMovesOnSteadilyThroughTheLines() {
        // The text view wraps the paragraph wider; read through it line by line, a few
        // characters at a time, as scrolling moves the reading line down each line.
        let viewLines = wrapped(paragraph, width: 70)
        var offset = 0
        var ys: [Double] = []
        for line in viewLines {
            let rest = String(paragraph.dropFirst(offset))
            for step in 0..<10 {
                let advance = Double(line.count + 1) * Double(step) / 10
                let fraction = (Double(offset) + advance) / Double(paragraph.count)
                ys.append(ScrollSync.scanY(snippet: rest, advance: advance, fraction: fraction, lines: scanLines))
            }
            offset += line.count + 1
        }
        let steps = zip(ys.dropFirst(), ys).map { $0 - $1 }
        XCTAssertTrue(steps.allSatisfy { $0 >= -0.0001 }, "never back: \(steps)")
        // No jumps: at most a little more than a line's share at a time (lines are 0.05 apart).
        XCTAssertLessThan(steps.max() ?? 0, 0.03)
        XCTAssertEqual(ys.first ?? 0, 0.2, accuracy: 0.0001)
        XCTAssertGreaterThan(ys.last ?? 0, 0.2 + 0.05 * Double(scanLines.count - 2))
    }

    func testTheScanDoesntMoveAgainstTheScrolling() {
        // Targets found while scrolling down: one a little behind stays put.
        var last: CGFloat?
        var offsets: [CGFloat] = []
        for target: CGFloat in [100, 120, 115, 140, 90, 160] {
            let y = ScanFollow.offset(target: target, last: last, forward: true)
            offsets.append(y)
            last = y
        }
        XCTAssertEqual(offsets, [100, 120, 120, 140, 140, 160])
        // Scrolling up, the other way round; the way not known, as it comes.
        XCTAssertEqual(ScanFollow.offset(target: 130, last: 120, forward: false), 120)
        XCTAssertEqual(ScanFollow.offset(target: 110, last: 120, forward: false), 110)
        XCTAssertEqual(ScanFollow.offset(target: 130, last: 120, forward: nil), 130)
        XCTAssertEqual(ScanFollow.offset(target: 130, last: nil, forward: false), 130)
    }

    func testEasingGetsThereWithinAHundredMilliseconds() {
        var y: CGFloat = 0
        var t = 0.0
        while y != 100, t < 1 {
            y = ScanFollow.eased(from: y, to: 100, dt: 1.0 / 120)
            t += 1.0 / 120
        }
        XCTAssertEqual(y, 100)
        XCTAssertLessThan(t, 0.25)
        // Within 5 % by 100 ms, and never past it.
        var z: CGFloat = 0
        for _ in 0..<12 { z = ScanFollow.eased(from: z, to: 100, dt: 1.0 / 120); XCTAssertLessThanOrEqual(z, 100) }
        XCTAssertGreaterThan(z, 95)
    }

    @MainActor
    func testScrollingKeepsItsWayAndSkipsUpdatesWithNothingNew() {
        let sync = TextScrollSync()
        func reading(_ fraction: Double, advance: Double = 0) -> ScrollSync.Reading {
            .init(position: .init(page: 1, fraction: fraction), snippet: "Rivi", line: 1.0 / 3, advance: advance)
        }
        sync.textScrolled(to: reading(0.2))
        sync.textScrolled(to: reading(0.3))
        XCTAssertEqual(sync.target?.forward, true)
        // The same place in the stored text (a line not on the scan): still going down.
        sync.textScrolled(to: reading(0.3, advance: 2))
        XCTAssertEqual(sync.target?.forward, true)
        let token = sync.target?.token
        sync.textScrolled(to: reading(0.3, advance: 2))
        XCTAssertEqual(sync.target?.token, token, "nothing new: no update")
        sync.textScrolled(to: reading(0.25))
        XCTAssertEqual(sync.target?.forward, false)
    }
}

/// Following the text block by block along its page (`ScrollSync.PageMap`): a rendered image
/// moves the scan through its area; a short image tag is spread over the text around it.
final class ScanFollowBlockTests: XCTestCase {
    private func line(_ text: String, top: Double) -> TextLine {
        TextLine(text: text, box: CGRect(x: 0.1, y: 1 - top - 0.03, width: 0.8, height: 0.03), confidence: 1)
    }

    private var lines: [TextLine] {
        [line("Ensimmäinen kappale alkaa tästä ja jatkuu.", top: 0.1),
         line("Toinen kappale kuvan alla kertoo lisää.", top: 0.7),
         line("Sivun viimeinen rivi on tässä kohdassa.", top: 0.85)]
    }

    private let photo = Figure(id: "ab12cd", quad: Quad(rect: CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.4)), source: .user)

    /// A page as the preview shows it: a paragraph, a tall image, two more paragraphs.
    private func map(at y: Double, imageHeight: Double = 400) -> ScrollSync.PageMap {
        ScrollSync.PageMap(knots: [
            .init(y: 0, anchor: .pageTop),
            .init(y: 40, anchor: .init(snippet: "Ensimmäinen kappale alkaa tästä ja jatkuu.", fraction: 0)),
            .init(y: 100, anchor: .init(figure: "ab12cd")),
            .init(y: 100 + imageHeight, anchor: .init(snippet: "Toinen kappale kuvan alla kertoo lisää.", fraction: 0.6)),
            .init(y: 200 + imageHeight, anchor: .init(snippet: "Sivun viimeinen rivi on tässä kohdassa.", fraction: 0.9)),
            .init(y: 300 + imageHeight, anchor: .pageBottom),
        ], y: y)
    }

    private func scanY(_ map: ScrollSync.PageMap) -> Double {
        ScrollSync.scanY(following: .init(position: .init(page: 1, fraction: 0.5), snippet: "", line: 1.0 / 3, map: map),
                         figures: [photo], lines: lines)
    }

    func testScrollingPastAnImageGoesEvenlyThroughItsArea() {
        let ys = stride(from: 100.0, through: 500, by: 40).map { scanY(map(at: $0)) }
        XCTAssertEqual(ys.first ?? 0, 0.2, accuracy: 0.0001, "the image's top")
        XCTAssertEqual(ys.last ?? 0, 0.7, accuracy: 0.0001, "the next text's line")
        for step in zip(ys.dropFirst(), ys).map({ $0 - $1 }) { XCTAssertEqual(step, 0.05, accuracy: 0.0001, "evenly") }
    }

    func testTextBeforeAnImageGoesOnToTheImage() {
        XCTAssertEqual(scanY(map(at: 70)), 0.15, accuracy: 0.0001)
    }

    func testThePageGoesFromItsTopToItsBottom() {
        XCTAssertEqual(scanY(map(at: 0)), 0)
        XCTAssertEqual(scanY(map(at: 700)), 1)
        XCTAssertEqual(scanY(map(at: 650)), 0.925, accuracy: 0.0001)
    }

    func testAShortImageTagIsSpreadOverTheTextAroundIt() {
        // The Markdown: the image is one 10 pt tag line, covering 0.2 to 0.7 of the scan.
        let ys = stride(from: 0.0, through: 310, by: 2).map { scanY(map(at: $0, imageHeight: 10)) }
        let steps = zip(ys.dropFirst(), ys).map { $0 - $1 }
        XCTAssertTrue(steps.allSatisfy { $0 >= -1e-9 }, "never back")
        // Average speed over the page: 1 per 310 pt; at most 3.5 times that, here per 2 pt.
        XCTAssertLessThanOrEqual(steps.max() ?? 0, 3.5 * 2 / 310 + 1e-9)
        XCTAssertEqual(ys.first ?? -1, 0)
        XCTAssertEqual(ys.last ?? -1, 1, accuracy: 1e-9)
    }

    func testAnImageTagWithoutAMapGoesThroughTheImagesArea() {
        let tag = ScrollSync.Reading(position: .init(page: 1, fraction: 0.5), snippet: "![Kuva](figure:ab12cd)",
                                     line: 1.0 / 3, figure: "ab12cd", figurePassed: 0.25)
        XCTAssertEqual(ScrollSync.scanY(following: tag, figures: [photo], lines: lines), 0.3, accuracy: 0.0001)
    }
}

/// The scan's speed limit along a page (`ScrollSync.rateLimited`).
final class RateLimitedMapTests: XCTestCase {
    func testASteepPartIsSpreadToItsNeighboursKeepingTheEnds() {
        let xs: [Double] = [0, 100, 200, 210, 300, 400]
        let ys: [Double] = [0, 0.1, 0.2, 0.7, 0.8, 1]
        let out = ScrollSync.rateLimited(xs: xs, ys: ys, cap: 3)
        XCTAssertEqual(out.first, 0)
        XCTAssertEqual(out.last ?? 0, 1, accuracy: 1e-12)
        let limit = 3 * 1.0 / 400
        for i in 0..<(xs.count - 1) {
            let slope = (out[i + 1] - out[i]) / (xs[i + 1] - xs[i])
            XCTAssertGreaterThanOrEqual(slope, -1e-12, "increasing")
            XCTAssertLessThanOrEqual(slope, limit + 1e-12, "within the cap")
        }
        // The steep part takes all it may; its neighbours take the rest.
        XCTAssertEqual(out[3] - out[2], 10 * limit, accuracy: 1e-12)
        XCTAssertGreaterThan(out[2] - out[1], 0.1)
        XCTAssertGreaterThan(out[4] - out[3] - 0, 0)
    }

    func testAnEvenMapStaysAsItIs() {
        let xs: [Double] = [0, 50, 100, 300]
        let ys: [Double] = [0, 0.2, 0.3, 1]
        XCTAssertEqual(ScrollSync.rateLimited(xs: xs, ys: ys, cap: 3.5), ys)
    }

    func testAPartWithNoHeightGetsNone() {
        let out = ScrollSync.rateLimited(xs: [0, 100, 100, 200], ys: [0, 0.3, 0.6, 1], cap: 3)
        XCTAssertEqual(out[2], out[1], accuracy: 1e-12)
        XCTAssertEqual(out.last ?? 0, 1, accuracy: 1e-12)
    }
}

/// Going on from page to page along the page maps.
@MainActor
final class PageMapPageTests: XCTestCase {
    private func map(page: Int, y: Double) -> ScrollSync.PageMap {
        .init(knots: [.init(y: 100, anchor: .pageTop), .init(y: 130, anchor: .init(figure: "ab12cd")),
                      .init(y: 190, anchor: .pageBottom)], y: y, page: page)
    }

    func testTheReadingIsOnItsMapsPage() {
        // By its characters on page 9's marker line, by the blocks still page 8's end.
        let reading = ScrollSync.Reading(position: .init(page: 9, fraction: 0), snippet: "", line: 1.0 / 3)
        let followed = reading.following(map(page: 8, y: 189))
        XCTAssertEqual(followed.position, .init(page: 8, fraction: 1))
        XCTAssertEqual(reading.following(map(page: 9, y: 101)).position, reading.position)
    }

    func testReachingThePagesEdgeGoesOnAtOnce() {
        XCTAssertTrue(TextScrollSync.reachedEdge(of: map(page: 8, y: 180), toward: 1))
        XCTAssertFalse(TextScrollSync.reachedEdge(of: map(page: 8, y: 150), toward: 1))
        XCTAssertTrue(TextScrollSync.reachedEdge(of: map(page: 8, y: 110), toward: -1))
        XCTAssertFalse(TextScrollSync.reachedEdge(of: map(page: 8, y: 180), toward: -1))
        XCTAssertFalse(TextScrollSync.reachedEdge(of: map(page: 8, y: 189), toward: 2), "not when skipping pages")
    }

    func testFollowingToThePagesEdgeShowsTheNextPageWithoutWaiting() {
        let sync = TextScrollSync()
        sync.cursorMoved(toPage: 8)
        let base = ScrollSync.Reading(position: .init(page: 8, fraction: 0.99), snippet: "", line: 1.0 / 3)
        sync.textScrolled(to: base.following(map(page: 8, y: 185)))
        sync.textScrolled(to: ScrollSync.Reading(position: .init(page: 9, fraction: 0), snippet: "", line: 1.0 / 3)
            .following(map(page: 9, y: 101)))
        XCTAssertEqual(sync.page, 9)
    }
}
