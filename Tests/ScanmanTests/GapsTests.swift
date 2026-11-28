import XCTest
@testable import Scanman

final class GapsTests: XCTestCase {
    let text = "Hyvä Matti,\nkiitos [?] kirjeestä ja [?].\nTerveisin [?]"

    func testFindsGapsWithLineAndColumn() {
        let gaps = Gaps.find(in: text)
        XCTAssertEqual(gaps.count, 3)
        XCTAssertEqual(Gaps.count(in: text), 3)
        XCTAssertEqual(gaps.map(\.lineIndex), [1, 1, 2])
        XCTAssertEqual(gaps.map(\.column), [7, 24, 10])
        XCTAssertEqual(gaps.map(\.number), [0, 1, 2])
        XCTAssertEqual(gaps[0].line, "kiitos [?] kirjeestä ja [?].")
    }

    func testFillReplacesInOrderAndKeepsBlankAnswers() {
        XCTAssertEqual(Gaps.fill(text, with: ["pitkästä", " ", "Liisa"]),
                       "Hyvä Matti,\nkiitos pitkästä kirjeestä ja [?].\nTerveisin Liisa")
        XCTAssertEqual(Gaps.fill(text, with: []), text)
        XCTAssertEqual(Gaps.fill("no gaps", with: ["x"]), "no gaps")
    }

    func testNormalizeAndSimilarity() {
        XCTAssertEqual(Gaps.normalize("Kiitos [?] kirjeestä, ja"), "kiitos kirjeestä ja")
        XCTAssertEqual(Gaps.similarity("Abc", "abc!"), 1)
        XCTAssertEqual(Gaps.similarity("", "abc"), 0)
        XCTAssertGreaterThan(Gaps.similarity("kiitos [?] kirjeestä", "kiitos pitkästä kirjeestä"), 0.6)
    }

    func testBestMatchPicksTheSimilarLineOrNone() {
        let ocr = ["Hyvä Matti,", "kiitos pitkasta kirjeesta ja kuvista.", "Terveisin Liisa"]
        XCTAssertEqual(Gaps.bestMatch(for: "kiitos [?] kirjeestä ja [?].", among: ocr), 1)
        XCTAssertEqual(Gaps.bestMatch(for: "Terveisin [?]", among: ocr), 2)
        XCTAssertNil(Gaps.bestMatch(for: "täysin eri rivi tässä", among: ocr))
    }

    // MARK: Editing

    func testNextAndPreviousGap() {
        let gaps = Gaps.find(in: text)
        let first = Gaps.position(of: gaps[0])
        XCTAssertEqual(Gaps.gap(after: first, in: text), gaps[1])
        XCTAssertNil(Gaps.gap(before: first, in: text))
        XCTAssertEqual(Gaps.gap(before: Gaps.position(of: gaps[2]), in: text), gaps[1])
        // After the first gap is filled, "next" from its old position is still the second one.
        let filled = Gaps.fill(text, with: ["pitkästä"])
        XCTAssertEqual(Gaps.gap(after: first, in: filled)?.column, 29)
    }

    func testContextRangeAndReplace() {
        XCTAssertEqual(Gaps.contextRange(around: 0, lineCount: 3), 0..<2)
        XCTAssertEqual(Gaps.contextRange(around: 1, lineCount: 3), 0..<3)
        XCTAssertEqual(Gaps.contextRange(around: 2, lineCount: 3), 1..<3)
        let lines = Gaps.lines(of: text)
        let (edited, range) = Gaps.replace(1..<3, of: lines, with: "kiitos pitkästä kirjeestä ja [?].\nTerveisin\nLiisa")
        XCTAssertEqual(edited, ["Hyvä Matti,", "kiitos pitkästä kirjeestä ja [?].", "Terveisin", "Liisa"])
        XCTAssertEqual(range, 1..<4)
    }

    func testSelectionPointsAtTheMarker() {
        let lines = ["Ääkköset ensin", "kiitos [?] kirjeestä"]
        let gap = Gaps.find(in: lines.joined(separator: "\n"))[0]
        let range = Gaps.selection(of: gap, lines: lines, contextStart: 0)!
        let context = lines.joined(separator: "\n") as NSString
        XCTAssertEqual(context.substring(with: range), "[?]")
        XCTAssertEqual(Gaps.selection(of: gap, lines: lines, contextStart: 1), NSRange(location: 7, length: 3))
    }

    // MARK: Rows in the image

    /// White page with dark bars at the given pixel rows and columns.
    private func page(width: Int = 400, height: Int = 600, bars: [(ClosedRange<Int>, ClosedRange<Int>)], border: Bool = false) -> [UInt8] {
        var pixels = [UInt8](repeating: 245, count: width * height)
        for (ys, xs) in bars {
            for y in ys { for x in xs where (x + y) % 3 != 0 { pixels[y * width + x] = 20 } }
        }
        if border {
            for y in 0..<height { for x in 0..<4 { pixels[y * width + x] = 0; pixels[y * width + width - 1 - x] = 0 } }
        }
        return pixels
    }

    func testDetectsRowsTopFirstWithTheirInkExtent() {
        let pixels = page(bars: [(100...119, 40...360), (160...179, 40...300), (220...239, 80...360)], border: true)
        let rows = Gaps.detectRows(pixels: pixels, width: 400, height: 600)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].midY, 1 - 110.0 / 600, accuracy: 0.01)
        XCTAssertEqual(rows[2].midY, 1 - 230.0 / 600, accuracy: 0.01)
        XCTAssertEqual(rows[1].minX, 40.0 / 400, accuracy: 0.02)
        XCTAssertEqual(rows[1].maxX, 301.0 / 400, accuracy: 0.02)
        XCTAssertEqual(rows[2].minX, 80.0 / 400, accuracy: 0.02)
    }

    func testMergesFragmentsSplitsTouchingRowsAndDropsSpecks() {
        let pixels = page(bars: [
            (100...119, 40...360),
            (122...123, 100...110),          // dots just under the first row: same row
            (160...179, 40...360), (180...199, 40...360), // two rows touching: one tall band
            (240...259, 40...360),
            (400...400, 200...203),          // speck
        ])
        let rows = Gaps.detectRows(pixels: pixels, width: 400, height: 600)
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[1].midY, 1 - 170.0 / 600, accuracy: 0.015)
        XCTAssertEqual(rows[2].midY, 1 - 190.0 / 600, accuracy: 0.015)
    }

    func testBlankPageHasNoRows() {
        XCTAssertEqual(Gaps.detectRows(pixels: page(bars: []), width: 400, height: 600), [])
    }

    // MARK: Mapping lines to the page

    /// Ten evenly spaced lines of writing, top first: centre y of line k.
    private func lineCenter(_ k: Int) -> CGFloat { 0.875 - CGFloat(k) * 0.08 }
    private func lineRow(_ k: Int) -> CGRect {
        CGRect(x: 0.1, y: lineCenter(k) - 0.025, width: 0.8, height: 0.05)
    }
    private let tenLines = (0..<10).map { "rivi numero \($0) tässä [?]" }

    func testLinesFollowTheSpacingDespiteMergedAndSplitRows() {
        // Row detection merged lines 3 and 4 into one band and split line 7 in two.
        let merged = lineRow(3).union(lineRow(4))
        let split = [CGRect(x: 0.1, y: lineCenter(7), width: 0.8, height: 0.025),
                     CGRect(x: 0.1, y: lineCenter(7) - 0.025, width: 0.8, height: 0.025)]
        let rows = [0, 1, 2].map(lineRow) + [merged] + [5, 6].map(lineRow) + split + [8, 9].map(lineRow)
        for k in 0..<10 {
            let gap = Gaps.find(in: tenLines.joined(separator: "\n"))[k]
            let location = Gaps.locate(gap, textLines: tenLines, ocrLines: [], rows: rows)
            XCTAssertEqual(location.row.midY, lineCenter(k), accuracy: 0.02, "line \(k)")
            XCTAssertTrue(location.isApproximate)
        }
    }

    func testBlankLinesDontCount() {
        let textLines = ["alku [?]", "", "toinen [?]", "", "", "kolmas [?]"]
        let rows = [0, 1, 2].map(lineRow)
        let gaps = Gaps.find(in: textLines.joined(separator: "\n"))
        for (k, gap) in gaps.enumerated() {
            let location = Gaps.locate(gap, textLines: textLines, ocrLines: [], rows: rows)
            XCTAssertEqual(location.row.midY, lineCenter(k), accuracy: 0.01)
        }
    }

    func testAnchorsCorrectUnevenSpacing() {
        // Lines 0–4 written tightly in the top part, 5–9 more widely spaced below.
        let centers: [CGFloat] = [0.90, 0.85, 0.80, 0.75, 0.70, 0.59, 0.48, 0.37, 0.26, 0.15]
        let rows = centers.map { CGRect(x: 0.1, y: $0 - 0.0175, width: 0.8, height: 0.035) }
        let textLines = (0..<10).map { $0 == 4 ? "viides rivi on tämä tässä" : "rivi \($0) [?]" }
        let ocr: [(text: String, box: CGRect)] = [("viides rivi on tama tassa", rows[4])]
        let gaps = Gaps.find(in: textLines.joined(separator: "\n"))
        for gap in gaps {
            let k = gap.lineIndex
            let location = Gaps.locate(gap, textLines: textLines, ocrLines: ocr, rows: rows)
            // On the right line: closer to it than half the local line spacing.
            XCTAssertEqual(location.row.midY, centers[k], accuracy: k < 5 ? 0.024 : 0.054, "line \(k)")
        }
        // Without the anchor, the even spacing lands on the wrong line among the tight ones.
        let plain = Gaps.locate(gaps[2], textLines: textLines, ocrLines: [], rows: rows)
        XCTAssertGreaterThan(abs(plain.row.midY - centers[2]), 0.025)
    }

    func testAnchorWithImplausibleSpacingIsIgnored() {
        let rows = (0..<10).map(lineRow)
        let textLines = (0..<10).map { $0 == 1 ? "toinen rivi on tämä tässä" : "rivi \($0) [?]" }
        // Line 1 "matched" to a box near the bottom of the page: far off the spacing.
        let ocr: [(text: String, box: CGRect)] = [("toinen rivi on tama tassa", lineRow(8))]
        let layout = Gaps.layout(textLines: textLines, ocrLines: ocr, extent: rows)!
        XCTAssertTrue(layout.anchors.isEmpty)
    }

    func testShortLineIsNotStretchedWithoutInk() {
        // No ink rows and no recognized lines near the estimate: a gap at the end of a short
        // line lands about where its characters reach on a typical line, not at the far right.
        let textLines = ["tämä on tavallisen pitkä rivi tekstiä", "lyhyt [?]", "tämä on tavallisen pitkä rivi tekstiä"]
        let ocr: [(text: String, box: CGRect)] = [
            ("xxxxxxxxxxxxxxxxxxxxxxxxxxx", CGRect(x: 0.1, y: 0.8, width: 0.8, height: 0.05)),
            ("yyyyyyyyyyyyyyyyyyyyyyyyyyy", CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.05)),
        ]
        let gap = Gaps.find(in: textLines.joined(separator: "\n"))[0]
        let location = Gaps.locate(gap, textLines: textLines, ocrLines: ocr, rows: [])
        XCTAssertLessThan(location.focus.x, 0.45)
        XCTAssertEqual(location.row.midY, 0.675, accuracy: 0.01)
    }

    // MARK: Correcting the row by hand

    /// Ten evenly spaced rows, top first.
    private let rows: [CGRect] = (0..<10).map { i in
        CGRect(x: 0.1, y: 0.9 - CGFloat(i) * 0.08 - 0.03, width: 0.8, height: 0.03)
    }

    func testNeighbourRowStepsOneLine() {
        XCTAssertEqual(Gaps.neighbourRow(of: rows[4], step: -1, in: rows), rows[3])
        XCTAssertEqual(Gaps.neighbourRow(of: rows[4], step: 1, in: rows), rows[5])
        XCTAssertNil(Gaps.neighbourRow(of: rows[0], step: -1, in: rows))
        XCTAssertNil(Gaps.neighbourRow(of: rows[9], step: 1, in: rows))
        // Order of the input doesn't matter.
        XCTAssertEqual(Gaps.neighbourRow(of: rows[4], step: -1, in: rows.reversed()), rows[3])
    }

    func testNeighbourRowFromABandThatIsNotADetectedRow() {
        // A band almost on row 4 (e.g. a recognized line's box) still counts as row 4.
        let nearlyFour = rows[4].offsetBy(dx: 0, dy: 0.005)
        XCTAssertEqual(Gaps.neighbourRow(of: nearlyFour, step: 1, in: rows), rows[5])
        XCTAssertEqual(Gaps.neighbourRow(of: nearlyFour, step: -1, in: rows), rows[3])
        // A band between rows 4 and 5 goes to whichever is in that direction.
        let between = CGRect(x: 0.1, y: (rows[4].midY + rows[5].midY) / 2, width: 0.8, height: 0.001)
        XCTAssertEqual(Gaps.neighbourRow(of: between, step: -1, in: rows), rows[4])
        XCTAssertEqual(Gaps.neighbourRow(of: between, step: 1, in: rows), rows[5])
        XCTAssertNil(Gaps.neighbourRow(of: rows[4], step: 1, in: []))
    }

    func testClickPicksTheRowThereOrABandAroundIt() {
        XCTAssertEqual(Gaps.row(at: rows[6].midY + 0.01, in: rows), rows[6])
        // Below the last row: a typical-size band around the click.
        let band = Gaps.row(at: 0.05, in: rows)
        XCTAssertEqual(band.midY, 0.05, accuracy: 1e-9)
        XCTAssertEqual(band.height, rows[0].height, accuracy: 1e-9)
        XCTAssertEqual(Gaps.row(at: 0.5, in: []).midY, 0.5, accuracy: 1e-9)
    }

    func testFocusFollowsTheGapAlongTheRow() {
        let row = CGRect(x: 0.2, y: 0.5, width: 0.6, height: 0.03)
        let start = Gaps.focus(in: row, gap: Gaps.Gap(number: 0, lineIndex: 0, line: "[?] loppu tässä", column: 0))
        let end = Gaps.focus(in: row, gap: Gaps.Gap(number: 0, lineIndex: 0, line: "alku tässä [?]", column: 11))
        XCTAssertLessThan(start.x, 0.35)
        XCTAssertGreaterThan(end.x, 0.7)
        XCTAssertEqual(start.y, row.midY, accuracy: 1e-9)
    }

    func testLocateFallsBackToRecognizedLinesWithoutRows() {
        let ocr: [(text: String, box: CGRect)] = [
            ("Hyvä Matti,", CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.03)),
            ("kiitos pitkästä kirjeestä ja kuvista.", CGRect(x: 0.1, y: 0.7, width: 0.7, height: 0.03)),
        ]
        let gap = Gaps.find(in: text)[0]
        let location = Gaps.locate(gap, textLines: Gaps.lines(of: text), ocrLines: ocr, rows: [])
        XCTAssertFalse(location.isApproximate)
        XCTAssertEqual(location.row, ocr[1].box)
        let blank = Gaps.locate(gap, textLines: Gaps.lines(of: text), ocrLines: [], rows: [])
        XCTAssertTrue(blank.isApproximate)
    }
}
