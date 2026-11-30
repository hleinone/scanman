import XCTest
@testable import Scanman

final class FigureTests: XCTestCase {
    // MARK: Model

    func testOldManifestPagesHaveNoFigures() throws {
        let json = #"{"id": "6F1C0E52-6E2D-4D61-9F38-0D4D5B7B4B11", "fileName": "a.png", "addedAt": 0, "imageVersion": 0}"#
        let page = try JSONDecoder().decode(Page.self, from: Data(json.utf8))
        XCTAssertNil(page.figures)
        XCTAssertEqual(page.figureList, [])
    }

    func testFiguresRoundTrip() throws {
        var page = Page(fileName: "a.png")
        page.figures = [Figure(id: "ab23cd", rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4), source: .ai, caption: "Kartta")]
        let decoded = try JSONDecoder().decode(Page.self, from: JSONEncoder().encode(page))
        XCTAssertEqual(decoded.figures, page.figures)
    }

    func testNewIDsAreShortAndUnique() {
        var used: Set<String> = []
        for _ in 0..<200 {
            let id = Figure.newID(avoiding: used)
            XCTAssertEqual(id.count, 6)
            XCTAssertFalse(used.contains(id))
            used.insert(id)
        }
    }

    func testRotationKeepsTheAreaOnThePicture() {
        // A box in the top-left quarter; a quarter turn clockwise puts it top-right.
        let f = Figure(id: "a", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.3), source: .user)
        let cw = f.rotated(clockwise: true).rect
        XCTAssertEqual(cw.minX, 0.6, accuracy: 1e-9)
        XCTAssertEqual(cw.minY, 0.1, accuracy: 1e-9)
        XCTAssertEqual(cw.width, 0.3, accuracy: 1e-9)
        XCTAssertEqual(cw.height, 0.2, accuracy: 1e-9)
        // And back.
        let back = f.rotated(clockwise: true).rotated(clockwise: false).rect
        XCTAssertEqual(back.minX, 0.1, accuracy: 1e-9)
        XCTAssertEqual(back.minY, 0.1, accuracy: 1e-9)
    }

    // MARK: Detection

    /// A white page with a grey "photo" block and, optionally, lines of text.
    private func page(photo: CGRect?) -> [UInt8] {
        let w = 300, h = 400
        var pixels = [UInt8](repeating: 240, count: w * h)
        if let photo {
            for y in Int(photo.minY)..<Int(photo.maxY) {
                for x in Int(photo.minX)..<Int(photo.maxX) { pixels[y * w + x] = UInt8(60 + (x * 7 + y * 3) % 90) }
            }
        }
        return pixels
    }

    func testFindsAPhotoBlock() {
        // Photo at x 60...240, y 200...330 (top-first pixel rows).
        let regions = FigureDetection.inkRegions(pixels: page(photo: CGRect(x: 60, y: 200, width: 180, height: 130)),
                                                 width: 300, height: 400, textBoxes: [])
        let suggestions = FigureDetection.suggestions(candidates: regions, lines: [])
        XCTAssertEqual(suggestions.count, 1)
        let r = suggestions[0]
        XCTAssertEqual(r.minX, 0.2, accuracy: 0.03)
        XCTAssertEqual(r.minY, 0.5, accuracy: 0.03)
        XCTAssertEqual(r.width, 0.6, accuracy: 0.04)
        XCTAssertEqual(r.height, 0.325, accuracy: 0.04)
    }

    func testBlankPageAndTextHaveNoSuggestions() {
        XCTAssertEqual(FigureDetection.inkRegions(pixels: page(photo: nil), width: 300, height: 400, textBoxes: []), [])
        // A region full of prose lines isn't a picture, however Vision rates it.
        let prose = (0..<8).map { i in
            (box: CGRect(x: 0.1, y: 0.2 + Double(i) * 0.05, width: 0.8, height: 0.02),
             text: "Aino matkusti Tampereelle ja sieltä Turkuun syksyllä")
        }
        XCTAssertEqual(FigureDetection.suggestions(candidates: [CGRect(x: 0.05, y: 0.15, width: 0.9, height: 0.5)], lines: prose), [])
        // A table: many short lines.
        let table = (0..<30).map { i in (box: CGRect(x: 0.1, y: 0.1 + Double(i) * 0.02, width: 0.1, height: 0.01), text: "opettaja") }
        XCTAssertEqual(FigureDetection.suggestions(candidates: [CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.7)], lines: table), [])
        // A form with a few short entries still counts as a picture.
        let form = (0..<4).map { i in (box: CGRect(x: 0.3, y: 0.5 + Double(i) * 0.05, width: 0.1, height: 0.02), text: "1.2.1960") }
        XCTAssertEqual(FigureDetection.suggestions(candidates: [CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.35)], lines: form).count, 1)
    }

    func testCaptionAcrossTheEdgeIsTrimmedOffButFormTextStays() {
        // A picture from y 0.30 to 0.70 (origin bottom-left) whose ink ran into its caption,
        // a line from 0.28 to 0.32 across the bottom edge; and a form line wholly inside.
        let caption = (box: CGRect(x: 0.1, y: 0.28, width: 0.8, height: 0.04), text: "Kuva vanhasta koulurakennuksesta")
        let form = (box: CGRect(x: 0.3, y: 0.5, width: 0.2, height: 0.03), text: "No 9")
        let r = FigureDetection.trimmed(CGRect(x: 0.1, y: 0.30, width: 0.8, height: 0.40), lines: [caption, form])
        XCTAssertEqual(r.minY, 0.32, accuracy: 1e-9)
        XCTAssertEqual(r.maxY, 0.70, accuracy: 1e-9)
    }

    func testWideCaptionJustInsideTheEdgeIsTrimmedOff() {
        // The caption lies just inside the bottom edge; a narrow form line lies along it too.
        let caption = (box: CGRect(x: 0.15, y: 0.305, width: 0.6, height: 0.02), text: "Kuva vanhasta koulurakennuksesta")
        let signature = (box: CGRect(x: 0.2, y: 0.33, width: 0.1, height: 0.03), text: "prani dii")
        let photo = FigureDetection.trimmed(CGRect(x: 0.1, y: 0.30, width: 0.8, height: 0.40), lines: [caption])
        XCTAssertEqual(photo.minY, 0.325, accuracy: 1e-9)
        let card = FigureDetection.trimmed(CGRect(x: 0.1, y: 0.30, width: 0.8, height: 0.40), lines: [signature])
        XCTAssertEqual(card.minY, 0.30, accuracy: 1e-9)
    }

    func testTooSmallOrTooLargeIsNoSuggestion() {
        XCTAssertEqual(FigureDetection.suggestions(candidates: [CGRect(x: 0.1, y: 0.1, width: 0.05, height: 0.05)], lines: []), [])
        XCTAssertEqual(FigureDetection.suggestions(candidates: [CGRect(x: 0, y: 0, width: 0.95, height: 0.95)], lines: []), [])
    }

    // MARK: Into the set

    func testDetectedAreasAreAddedExceptExistingAndDismissedOnes() {
        let kept = Figure(id: "user01", rect: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.3), source: .user)
        let old = Figure(id: "old001", rect: CGRect(x: 0.5, y: 0.6, width: 0.3, height: 0.3), source: .vision)
        let dismissed = Figure(id: "gone01", rect: CGRect(x: 0.1, y: 0.45, width: 0.3, height: 0.1), source: .vision)
        var ids: Set<String> = ["user01", "old001", "gone01"]
        let figures = DocumentSet.figures([kept, old], withDetected: [
            CGRect(x: 0.11, y: 0.1, width: 0.4, height: 0.3),   // the kept one again
            CGRect(x: 0.5, y: 0.61, width: 0.3, height: 0.3),   // the earlier detected one again
            CGRect(x: 0.1, y: 0.46, width: 0.3, height: 0.1),   // the one the user removed
            CGRect(x: 0.6, y: 0.1, width: 0.3, height: 0.2),    // new
        ], dismissed: [dismissed], ids: &ids)
        XCTAssertEqual(figures.count, 3)
        XCTAssertEqual(Array(figures.prefix(2)), [kept, old])
        XCTAssertEqual(figures[2].source, .vision)
        XCTAssertFalse(["user01", "old001", "gone01"].contains(figures[2].id))
    }

    func testAITranscriptionLinksPlaceholdersToFigures() {
        var page = Page(fileName: "a.png")
        page.editedText = "Teksti\n![Vanha](figure:keepme)"
        page.figures = [
            Figure(id: "keepme", rect: CGRect(x: 0, y: 0, width: 0.2, height: 0.2), source: .ai),
            Figure(id: "dropme", rect: CGRect(x: 0.5, y: 0, width: 0.2, height: 0.2), source: .ai),
            Figure(id: "sugges", rect: CGRect(x: 0.1, y: 0.5, width: 0.4, height: 0.3), source: .vision),
            Figure(id: "user01", rect: CGRect(x: 0.6, y: 0.6, width: 0.3, height: 0.3), source: .user),
        ]
        let transcription = ClaudeTranscriber.Transcription(
            text: "# Kirje\n![Valokuva talosta](figure:1)\nHyvä Matti,\n![Ei laatikkoa](figure:7)",
            figures: [.init(number: 1, description: "Valokuva talosta", rect: CGRect(x: 0.1, y: 0.5, width: 0.4, height: 0.3))])
        var ids = Set(page.figureList.map(\.id))
        let result = DocumentSet.applying(transcription, to: page, keeping: "", ids: &ids)
        let lines = result.text.components(separatedBy: "\n")
        let newID = Markdown.figureID(inLine: lines[1])
        XCTAssertNotNil(newID)
        XCTAssertNotEqual(newID, "1")
        XCTAssertEqual(lines[1], "![Valokuva talosta](figure:\(newID!))")
        // A number without a box stays as it was (and is dropped on export).
        XCTAssertEqual(lines[3], "![Ei laatikkoa](figure:7)")
        let byID = Dictionary(uniqueKeysWithValues: result.figures.map { ($0.id, $0) })
        XCTAssertEqual(byID[newID!]?.source, .ai)
        XCTAssertEqual(byID[newID!]?.caption, "Valokuva talosta")
        XCTAssertNotNil(byID["keepme"], "still used in the page's text")
        XCTAssertNil(byID["dropme"])
        XCTAssertNil(byID["sugges"], "the AI figure covers the same area")
        XCTAssertNotNil(byID["user01"])
    }
}
