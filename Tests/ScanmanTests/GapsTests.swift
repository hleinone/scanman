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

    // MARK: Mapping lines to rows

    /// Ten evenly spaced rows, top first.
    private let rows: [CGRect] = (0..<10).map { i in
        CGRect(x: 0.1, y: 0.9 - CGFloat(i) * 0.08 - 0.03, width: 0.8, height: 0.03)
    }

    func testAnchoredLineIsExact() {
        let textLines = ["Otsikko", "kiitos pitkästä kirjeestä", "rivi kolme [?]"]
        let ocr: [(text: String, box: CGRect)] = [("kiitos pitkasta kirjeesta", rows[4])]
        let r = Gaps.rowIndex(for: 1, textLines: textLines, ocrLines: ocr, rows: rows)
        XCTAssertEqual(r.index, 4)
        XCTAssertTrue(r.exact)
        // The line after an anchor goes to the next row.
        XCTAssertEqual(Gaps.rowIndex(for: 2, textLines: textLines, ocrLines: ocr, rows: rows).index, 5)
        XCTAssertFalse(Gaps.rowIndex(for: 2, textLines: textLines, ocrLines: ocr, rows: rows).exact)
        // The line before it goes to the row before.
        XCTAssertEqual(Gaps.rowIndex(for: 0, textLines: textLines, ocrLines: ocr, rows: rows).index, 3)
    }

    func testInterpolatesBetweenAnchorsAndSkipsBlankLines() {
        let textLines = ["alku rivi tässä", "", "[?] toinen", "kolmas [?]", "loppu rivi tässä"]
        let ocr: [(text: String, box: CGRect)] = [("alku rivi tassa", rows[1]), ("loppu rivi tassa", rows[7])]
        // Written lines: 0, 2, 3, 4 → anchors at written positions 0 (row 1) and 3 (row 7).
        XCTAssertEqual(Gaps.rowIndex(for: 2, textLines: textLines, ocrLines: ocr, rows: rows).index, 3)
        XCTAssertEqual(Gaps.rowIndex(for: 3, textLines: textLines, ocrLines: ocr, rows: rows).index, 5)
    }

    func testWithoutAnchorsLinesSpreadOverTheRows() {
        let textLines = (0..<5).map { "rivi \($0) [?]" }
        XCTAssertEqual(Gaps.rowIndex(for: 0, textLines: textLines, ocrLines: [], rows: rows).index, 0)
        XCTAssertEqual(Gaps.rowIndex(for: 2, textLines: textLines, ocrLines: [], rows: rows).index, 4)
        XCTAssertEqual(Gaps.rowIndex(for: 4, textLines: textLines, ocrLines: [], rows: rows).index, 8)
    }

    // MARK: Correcting the row by hand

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
