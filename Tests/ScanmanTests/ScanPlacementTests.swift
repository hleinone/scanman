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

/// Following the preview block by block: a rendered image moves the scan through its area.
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

    private func reading(_ passage: ScrollSync.Passage) -> ScrollSync.Reading {
        .init(position: .init(page: 1, fraction: 0.5), snippet: "", line: 1.0 / 3, passage: passage)
    }

    func testScrollingPastAnImageGoesEvenlyThroughItsArea() {
        let passage = { (through: Double) in
            ScrollSync.Passage(from: .init(figure: "ab12cd"),
                               to: .init(snippet: "Toinen kappale kuvan alla kertoo lisää.", fraction: 0.6), through: through)
        }
        let ys = stride(from: 0.0, through: 1.0, by: 0.1).map {
            ScrollSync.scanY(following: reading(passage($0)), figures: [photo], lines: lines)
        }
        XCTAssertEqual(ys.first ?? 0, 0.2, accuracy: 0.0001, "the image's top")
        XCTAssertEqual(ys.last ?? 0, 0.7, accuracy: 0.0001, "the next text's line")
        let steps = zip(ys.dropFirst(), ys).map { $0 - $1 }
        for step in steps { XCTAssertEqual(step, 0.05, accuracy: 0.0001, "evenly") }
    }

    func testTextBeforeAnImageGoesOnToTheImage() {
        let passage = ScrollSync.Passage(from: .init(snippet: "Ensimmäinen kappale alkaa tästä ja jatkuu.", fraction: 0),
                                         to: .init(figure: "ab12cd"), through: 0.5)
        XCTAssertEqual(ScrollSync.scanY(following: reading(passage), figures: [photo], lines: lines), 0.15, accuracy: 0.0001)
    }

    func testThePagesLastBlockGoesOnToTheEndOfItsText() {
        let text = ScrollSync.Passage(from: .init(snippet: "Sivun viimeinen rivi on tässä kohdassa.", fraction: 0.9),
                                      to: nil, through: 1)
        XCTAssertEqual(ScrollSync.scanY(following: reading(text), figures: [photo], lines: lines), 0.88, accuracy: 0.0001)
        let image = ScrollSync.Passage(from: .init(figure: "ab12cd"), to: nil, through: 0.5)
        XCTAssertEqual(ScrollSync.scanY(following: reading(image), figures: [photo], lines: lines), 0.4, accuracy: 0.0001)
    }

    func testAnImageTagInTheMarkdownGoesThroughTheImagesArea() {
        let tag = ScrollSync.Reading(position: .init(page: 1, fraction: 0.5), snippet: "![Kuva](figure:ab12cd)",
                                     line: 1.0 / 3, figure: "ab12cd", figurePassed: 0.25)
        XCTAssertEqual(ScrollSync.scanY(following: tag, figures: [photo], lines: lines), 0.3, accuracy: 0.0001)
    }
}
