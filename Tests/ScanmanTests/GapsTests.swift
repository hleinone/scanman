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

    func testCropRectGrowsByALineAndStaysOnThePage() {
        let box = CGRect(x: 0.1, y: 0.5, width: 0.6, height: 0.04)
        let crop = Gaps.cropRect(around: box)
        XCTAssertEqual(crop.minY, 0.46, accuracy: 1e-9)
        XCTAssertEqual(crop.maxY, 0.58, accuracy: 1e-9)
        XCTAssertEqual(crop.minX, 0.07, accuracy: 1e-9)
        XCTAssertEqual(crop.maxX, 0.73, accuracy: 1e-9)
        let edge = Gaps.cropRect(around: CGRect(x: 0, y: 0.97, width: 1, height: 0.03))
        XCTAssertEqual(edge, edge.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
        XCTAssertLessThanOrEqual(edge.maxY, 1)
    }

    func testHighlightFollowsTheGapsPositionInTheLine() {
        let box = CGRect(x: 0, y: 0.5, width: 1, height: 0.04)
        let start = Gaps.highlight(in: box, gap: Gaps.Gap(number: 0, lineIndex: 0, line: "[?] loppu tässä", column: 0))
        let end = Gaps.highlight(in: box, gap: Gaps.Gap(number: 0, lineIndex: 0, line: "alku tässä [?]", column: 11))
        XCTAssertEqual(start.minX, 0, accuracy: 1e-9)
        XCTAssertLessThan(start.maxX, 0.5)
        XCTAssertGreaterThan(end.minX, 0.5)
        XCTAssertEqual(end.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(start.minY, box.minY)
        XCTAssertEqual(start.height, box.height)
    }

    func testLocateUsesTheMatchedLineOrFallsBackToAnEstimate() {
        let ocr: [(text: String, box: CGRect)] = [
            ("Hyvä Matti,", CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.03)),
            ("kiitos pitkästä kirjeestä ja kuvista.", CGRect(x: 0.1, y: 0.7, width: 0.7, height: 0.03)),
        ]
        let gaps = Gaps.find(in: text)
        let lines = Gaps.lines(of: text)
        let found = Gaps.locate(gaps[0], textLines: lines, ocrLines: ocr)
        XCTAssertFalse(found.isApproximate)
        XCTAssertTrue(found.crop.contains(found.highlight))
        XCTAssertEqual(found.highlight.minY, 0.7, accuracy: 1e-9)

        // The last line isn't on the scan's recognized text: it's estimated one line spacing
        // below the second line, which was found.
        let guessedLines = ["Hyvä Matti,", "kiitos [?] kirjeestä ja [?].", "zzzz [?] qqqq"]
        let guessed = Gaps.locate(Gaps.Gap(number: 0, lineIndex: 2, line: "zzzz [?] qqqq", column: 5), textLines: guessedLines, ocrLines: ocr)
        XCTAssertTrue(guessed.isApproximate)
        XCTAssertEqual(guessed.highlight.midY, 0.615, accuracy: 1e-6)
        XCTAssertTrue(guessed.crop.contains(guessed.highlight))

        // Between two found lines: halfway.
        let between = ["Hyvä Matti,", "zzzz [?] qqqq", "kiitos pitkästä kirjeestä ja kuvista."]
        let mid = Gaps.locate(Gaps.Gap(number: 0, lineIndex: 1, line: "zzzz [?] qqqq", column: 5), textLines: between, ocrLines: ocr)
        XCTAssertEqual(mid.highlight.midY, 0.765, accuracy: 1e-6)
    }
}
