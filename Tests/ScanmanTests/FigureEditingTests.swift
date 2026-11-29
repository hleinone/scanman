import XCTest
@testable import Scanman

final class FigureEditingTests: XCTestCase {
    // MARK: Geometry

    private let rect = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.2)
    private let grab = CGSize(width: 0.01, height: 0.01)

    func testPartsOfAnArea() {
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.4, y: 0.4), of: rect, grab: grab), .body)
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.2, y: 0.4), of: rect, grab: grab), .left)
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.605, y: 0.4), of: rect, grab: grab), .right)
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.4, y: 0.5), of: rect, grab: grab), .bottom)
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.2, y: 0.3), of: rect, grab: grab), [.left, .top])
        XCTAssertNil(FigureEditing.part(at: CGPoint(x: 0.1, y: 0.1), of: rect, grab: grab))
    }

    func testMovingStaysOnThePage() {
        let moved = FigureEditing.dragged(rect, edges: .body, by: CGVector(dx: 0.1, dy: -0.05))
        XCTAssertEqual(moved.minX, 0.3, accuracy: 1e-9)
        XCTAssertEqual(moved.minY, 0.25, accuracy: 1e-9)
        XCTAssertEqual(moved.size, rect.size)
        let pushed = FigureEditing.dragged(rect, edges: .body, by: CGVector(dx: 0.9, dy: -0.9))
        XCTAssertEqual(pushed.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(pushed.minY, 0, accuracy: 1e-9)
        XCTAssertEqual(pushed.size, rect.size)
    }

    func testResizingKeepsAMinimumSizeAndThePage() {
        let wider = FigureEditing.dragged(rect, edges: .right, by: CGVector(dx: 0.1, dy: 0.3))
        XCTAssertEqual(wider.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(wider.height, rect.height, accuracy: 1e-9)
        let collapsed = FigureEditing.dragged(rect, edges: [.left, .top], by: CGVector(dx: 0.9, dy: 0.9))
        XCTAssertEqual(collapsed.width, FigureEditing.minSize, accuracy: 1e-9)
        XCTAssertEqual(collapsed.height, FigureEditing.minSize, accuracy: 1e-9)
        XCTAssertEqual(collapsed.maxX, rect.maxX, accuracy: 1e-9)
        let clamped = FigureEditing.dragged(rect, edges: .bottom, by: CGVector(dx: 0, dy: 2))
        XCTAssertEqual(clamped.maxY, 1, accuracy: 1e-9)
    }

    func testDrawingAnArea() {
        let r = FigureEditing.rect(from: CGPoint(x: 0.7, y: 0.9), to: CGPoint(x: 0.2, y: 1.3))
        // Clamped to the page.
        XCTAssertEqual(r.minX, 0.2, accuracy: 1e-9)
        XCTAssertEqual(r.minY, 0.9, accuracy: 1e-9)
        XCTAssertEqual(r.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(r.height, 0.1, accuracy: 1e-9)
        XCTAssertFalse(FigureEditing.isBigEnough(CGRect(x: 0, y: 0, width: 0.005, height: 0.3)))
        XCTAssertTrue(FigureEditing.isBigEnough(r))
    }

    // MARK: Placeholders in the text

    func testPlaceholderGoesBeforeTheFirstLineBelowTheArea() {
        // Ten evenly spaced lines from y 0.1 to 0.9 (top-left), as Vision boxes (bottom-left).
        let lines = (0..<10).map { "rivi \($0)" }
        let ocr = (0..<10).map { i -> (text: String, box: CGRect) in
            let top = 0.1 + Double(i) * 0.08
            return (lines[i], CGRect(x: 0.1, y: 1 - top - 0.03, width: 0.8, height: 0.03))
        }
        // An area starting just above line 4 goes before it.
        XCTAssertEqual(Gaps.insertionIndex(forTop: 0.41, textLines: lines, ocrLines: ocr, rows: []), 4)
        XCTAssertEqual(Gaps.insertionIndex(forTop: 0.02, textLines: lines, ocrLines: ocr, rows: []), 0)
        XCTAssertEqual(Gaps.insertionIndex(forTop: 0.97, textLines: lines, ocrLines: ocr, rows: []), 10)
        XCTAssertEqual(Gaps.insertionIndex(forTop: 0.5, textLines: [], ocrLines: [], rows: []), 0)
        // Image lines aren't rows of writing.
        XCTAssertEqual(Gaps.writtenLines(["a", "![Kuva](figure:x)", "", "b"]), [0, 3])
    }

    func testPlaceholderUsesRecognizedLinesOnPicturePages() {
        // A photo page: photo 1 at 0.05...0.40, caption 1 (two lines) at 0.43 and 0.46,
        // photo 2 at 0.55...0.90, caption 2 at 0.92. Even spacing would put photo 2's
        // line inside caption 1.
        let lines = ["Ensimmäisen kuvan teksti alkaa tästä", "ja jatkuu toisella rivillä.", "Toisen kuvan teksti."]
        let tops: [CGFloat] = [0.43, 0.46, 0.92]
        let ocr = zip(lines, tops).map { (text: $0.0, box: CGRect(x: 0.1, y: 1 - $0.1 - 0.02, width: 0.8, height: 0.02)) }
        XCTAssertEqual(Gaps.insertionIndex(forTop: 0.05, textLines: lines, ocrLines: ocr, rows: []), 0)
        XCTAssertEqual(Gaps.insertionIndex(forTop: 0.55, textLines: lines, ocrLines: ocr, rows: []), 2)
    }

    func testRemovingPlaceholders() {
        let text = "a\n![Kuva](figure:x1)\nb\n![Toinen](figure:y2)"
        XCTAssertEqual(DocumentSet.removingPlaceholders(of: "x1", from: text), "a\nb\n![Toinen](figure:y2)")
        XCTAssertTrue(DocumentSet.lines(text, referTo: "y2"))
        XCTAssertFalse(DocumentSet.lines(text, referTo: "zz"))
        XCTAssertEqual(DocumentSet.inserting("X", at: 1, into: ["a", "b"]), "a\nX\nb")
        XCTAssertEqual(DocumentSet.inserting("X", at: 9, into: ["a"]), "a\nX")
    }

    // MARK: In a set

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeSet(text: String, figures: [Figure] = [], document: String? = nil) throws -> (DocumentSet, UUID) {
        var page = Page(fileName: "p.png")
        try Data().write(to: folder.appendingPathComponent("pages/p.png"))
        let lines = text.components(separatedBy: "\n")
        page.ocrLines = lines.enumerated().map { i, line in
            let top = 0.1 + Double(i) * 0.08
            return TextLine(text: line, box: CGRect(x: 0.1, y: 1 - top - 0.03, width: 0.8, height: 0.03), confidence: 1)
        }
        page.figures = figures
        var manifest = SetManifest(name: "Testi")
        manifest.pages = [page]
        if let document { manifest.document = JoinedDocument(text: document, fingerprint: "") }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        return (set, set.pages[0].id)
    }

    func testAddingAnAreaPutsItsPlaceholderIntoThePageText() throws {
        let (set, pageID) = try makeSet(text: (0..<6).map { "rivi \($0)" }.joined(separator: "\n"))
        // Between lines 2 (0.26...0.29) and 3 (0.34...0.37), so no line is inside it.
        let id = try XCTUnwrap(set.addFigure(CGRect(x: 0.2, y: 0.295, width: 0.5, height: 0.04), page: pageID))
        let page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.figureList.map(\.source), [.user])
        XCTAssertNil(page.editedText, "still the automatic text")
        let lines = page.finalText.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 7)
        XCTAssertEqual(Markdown.figureID(inLine: lines[3]), id, page.finalText)
        XCTAssertEqual(lines[2], "rivi 2")
        // Saved.
        XCTAssertEqual(try DocumentSet.open(folder: folder).page(pageID)?.figureList.map(\.id), [id])
    }

    func testTextInsideAnAreaLeavesTheAutomaticTextAndComesBack() throws {
        // Lines 0...5 at tops 0.10, 0.18, ... 0.50; a picture over lines 2 and 3.
        let (set, pageID) = try makeSet(text: ["Otsikko", "Kuvateksti alla", "JÄSENKORTTI", "Omistajan nimi", "Kuvan selitys.", "Loppu"]
            .joined(separator: "\n"))
        // A suggestion changes nothing.
        let suggestion = Figure(id: "sug001", rect: CGRect(x: 0.05, y: 0.25, width: 0.9, height: 0.14), source: .vision)
        set.restore(DocumentSet.FigureSnapshot(figures: [suggestion], editedText: nil, aiText: nil, document: nil), page: pageID)
        XCTAssertTrue(set.page(pageID)!.finalText.contains("JÄSENKORTTI"))
        // Kept, its text goes and the placeholder takes its place; captions stay.
        set.keepFigure("sug001", page: pageID)
        let page = try XCTUnwrap(set.page(pageID))
        XCTAssertNil(page.editedText)
        XCTAssertEqual(page.finalText.components(separatedBy: "\n"),
                       ["Otsikko", "Kuvateksti alla", "![Image](figure:sug001)", "Kuvan selitys.", "Loppu"]
                        .map { $0.replacingOccurrences(of: "Image", with: String(localized: "Image")) })
        // Moved off the text, the lines come back; removed, the placeholder goes too.
        set.updateFigure("sug001", rect: CGRect(x: 0.05, y: 0.75, width: 0.9, height: 0.2), page: pageID)
        XCTAssertTrue(set.page(pageID)!.finalText.contains("JÄSENKORTTI"))
        set.removeFigure("sug001", page: pageID)
        XCTAssertEqual(set.page(pageID)!.finalText,
                       "Otsikko\nKuvateksti alla\nJÄSENKORTTI\nOmistajan nimi\nKuvan selitys.\nLoppu")
    }

    func testHandEditedTextLosesOnlyExactInAreaLines() throws {
        let (set, pageID) = try makeSet(text: ["Otsikko", "Kuvateksti", "JÄSENKORTTI", "Omistajan nimi", "Loppu"].joined(separator: "\n"))
        // The user corrected "Omistajan nimi" and added a line.
        set.setEditedText("Otsikko\nKuvateksti\nJÄSENKORTTI\nOmistajan nimi: Eino\nLoppu\nOma lisäys", for: pageID)
        let id = try XCTUnwrap(set.addFigure(CGRect(x: 0.05, y: 0.25, width: 0.9, height: 0.14), page: pageID))
        let lines = set.page(pageID)!.finalText.components(separatedBy: "\n")
        XCTAssertFalse(lines.contains("JÄSENKORTTI"), "exactly the OCR line: removed")
        XCTAssertTrue(lines.contains("Omistajan nimi: Eino"), "edited by hand: kept")
        XCTAssertTrue(lines.contains("Oma lisäys"))
        XCTAssertEqual(lines.filter { Markdown.figureID(inLine: $0) == id }.count, 1)
        // Removing the area puts nothing back.
        set.removeFigure(id, page: pageID)
        XCTAssertFalse(set.page(pageID)!.finalText.contains("JÄSENKORTTI"))
    }

    func testKeepingASuggestionAddsItsPlaceholderAndMovingKeepsIt() throws {
        let suggestion = Figure(id: "sug001", rect: CGRect(x: 0.1, y: 0.05, width: 0.3, height: 0.1), source: .vision)
        let (set, pageID) = try makeSet(text: "rivi 0\nrivi 1", figures: [suggestion])
        XCTAssertFalse(DocumentSet.lines(set.page(pageID)!.finalText, referTo: "sug001"))
        set.updateFigure("sug001", rect: CGRect(x: 0.1, y: 0.05, width: 0.4, height: 0.1), page: pageID)
        var page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.figureList.first?.source, .user)
        XCTAssertEqual(page.finalText.components(separatedBy: "\n").first.flatMap(Markdown.figureID(inLine:)), "sug001")
        // Moving again doesn't add a second placeholder.
        set.updateFigure("sug001", rect: CGRect(x: 0.5, y: 0.5, width: 0.4, height: 0.1), page: pageID)
        page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.finalText.components(separatedBy: "\n").filter { Markdown.figureID(inLine: $0) == "sug001" }.count, 1)
    }

    func testRemovingAnAreaRemovesItsPlaceholdersEverywhereAndUndoRestores() throws {
        let figure = Figure(id: "fig001", rect: CGRect(x: 0.1, y: 0.3, width: 0.3, height: 0.2), source: .ai)
        let (set, pageID) = try makeSet(text: "rivi 0\nrivi 1", figures: [figure],
                                        document: "Kappale.\n\n![Kuva](figure:fig001)\n\nToinen.")
        set.setEditedText("rivi 0\n![Kuva](figure:fig001)\nrivi 1", for: pageID)
        let before = try XCTUnwrap(set.figureSnapshot(pageID))
        set.removeFigure("fig001", page: pageID)
        XCTAssertEqual(set.page(pageID)?.figureList, [])
        XCTAssertEqual(set.page(pageID)?.finalText, "rivi 0\nrivi 1")
        XCTAssertEqual(set.document?.text, "Kappale.\n\n\nToinen.")
        set.restore(before, page: pageID)
        XCTAssertEqual(set.page(pageID)?.figureList, [figure])
        XCTAssertEqual(set.page(pageID)?.finalText, "rivi 0\n![Kuva](figure:fig001)\nrivi 1")
        XCTAssertEqual(set.document?.text, "Kappale.\n\n![Kuva](figure:fig001)\n\nToinen.")
    }
}
