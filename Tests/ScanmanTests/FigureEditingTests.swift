import XCTest
@testable import Scanman

final class FigureEditingTests: XCTestCase {
    // MARK: Geometry

    private let rect = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.2)
    private var quad: Quad { Quad(rect: rect) }
    private let grab = CGSize(width: 0.01, height: 0.01)

    func testPartsOfAnArea() {
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.4, y: 0.4), of: quad, grab: grab), .body)
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.2, y: 0.4), of: quad, grab: grab), .edge(3))
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.605, y: 0.4), of: quad, grab: grab), .edge(1))
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.4, y: 0.5), of: quad, grab: grab), .edge(2))
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.2, y: 0.3), of: quad, grab: grab), .corner(0))
        XCTAssertEqual(FigureEditing.part(at: CGPoint(x: 0.6, y: 0.5), of: quad, grab: grab), .corner(2))
        XCTAssertNil(FigureEditing.part(at: CGPoint(x: 0.1, y: 0.1), of: quad, grab: grab))
    }

    func testHitTestingUsesTheShapeNotItsBox() {
        // A slanted area: the box's top-left corner is outside it.
        let slanted = Quad(topLeft: CGPoint(x: 0.3, y: 0.2), topRight: CGPoint(x: 0.7, y: 0.25),
                           bottomRight: CGPoint(x: 0.6, y: 0.6), bottomLeft: CGPoint(x: 0.2, y: 0.55))
        XCTAssertTrue(slanted.contains(CGPoint(x: 0.45, y: 0.4)))
        XCTAssertFalse(slanted.contains(CGPoint(x: 0.21, y: 0.22)))
        XCTAssertNil(FigureEditing.part(at: CGPoint(x: 0.21, y: 0.22), of: slanted, grab: grab))
    }

    func testMovingStaysOnThePage() throws {
        let moved = try XCTUnwrap(FigureEditing.dragged(quad, part: .body, by: CGVector(dx: 0.1, dy: -0.05))).boundingBox
        XCTAssertEqual(moved.minX, 0.3, accuracy: 1e-9)
        XCTAssertEqual(moved.minY, 0.25, accuracy: 1e-9)
        XCTAssertEqual(moved.size.width, rect.width, accuracy: 1e-9)
        let pushed = try XCTUnwrap(FigureEditing.dragged(quad, part: .body, by: CGVector(dx: 0.9, dy: -0.9))).boundingBox
        XCTAssertEqual(pushed.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(pushed.minY, 0, accuracy: 1e-9)
    }

    func testEdgeMovesBothItsCorners() throws {
        let wider = try XCTUnwrap(FigureEditing.dragged(quad, part: .edge(1), by: CGVector(dx: 0.1, dy: 0)))
        XCTAssertEqual(wider.topRight.x, 0.7, accuracy: 1e-9)
        XCTAssertEqual(wider.bottomRight.x, 0.7, accuracy: 1e-9)
        XCTAssertEqual(wider.topLeft, quad.topLeft)
        let clamped = try XCTUnwrap(FigureEditing.dragged(quad, part: .edge(2), by: CGVector(dx: 0, dy: 2)))
        XCTAssertEqual(clamped.bottomLeft.y, 1, accuracy: 1e-9)
    }

    func testCornerMovesAloneAndConcaveOrTinyIsRefused() throws {
        let skewed = try XCTUnwrap(FigureEditing.dragged(quad, part: .corner(1), by: CGVector(dx: 0.05, dy: -0.05)))
        XCTAssertEqual(skewed.topRight.x, 0.65, accuracy: 1e-9)
        XCTAssertEqual(skewed.topRight.y, 0.25, accuracy: 1e-9)
        XCTAssertEqual(skewed.topLeft, quad.topLeft)
        XCTAssertEqual(skewed.bottomRight, quad.bottomRight)
        XCTAssertTrue(skewed.isConvex)
        // Pulled inward past the diagonal: the shape would be concave.
        XCTAssertNil(FigureEditing.dragged(quad, part: .corner(1), by: CGVector(dx: -0.35, dy: 0.15)))
        // Dragged over the opposite corner: it would cross itself.
        XCTAssertNil(FigureEditing.dragged(quad, part: .corner(0), by: CGVector(dx: 0.5, dy: 0.3)))
        // Too small.
        XCTAssertNil(FigureEditing.dragged(Quad(rect: CGRect(x: 0.2, y: 0.2, width: 0.03, height: 0.03)),
                                           part: .edge(1), by: CGVector(dx: -0.02, dy: 0)))
    }

    // MARK: The quad model

    func testOldRectAreasLoadAsQuadsAndBothAreSaved() throws {
        let old = #"{"id": "abc123", "rect": [[0.1, 0.2], [0.3, 0.4]], "source": "user"}"#
        let figure = try JSONDecoder().decode(Figure.self, from: Data(old.utf8))
        XCTAssertEqual(figure.quad, Quad(rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)))
        var skewed = figure
        skewed.quad.topRight = CGPoint(x: 0.42, y: 0.18)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(skewed)) as? [String: Any])
        XCTAssertNotNil(json["quad"])
        XCTAssertNotNil(json["rect"], "an earlier Scanman can still open the set")
        XCTAssertEqual(try JSONDecoder().decode(Figure.self, from: JSONEncoder().encode(skewed)), skewed)
    }

    func testRotationTurnsTheCorners() {
        let q = Quad(topLeft: CGPoint(x: 0.1, y: 0.1), topRight: CGPoint(x: 0.4, y: 0.12),
                     bottomRight: CGPoint(x: 0.38, y: 0.4), bottomLeft: CGPoint(x: 0.12, y: 0.42))
        let cw = q.rotated(clockwise: true)
        // The old bottom-left is the new top-left: (x, y) → (1 − y, x).
        XCTAssertEqual(cw.topLeft.x, 1 - 0.42, accuracy: 1e-9)
        XCTAssertEqual(cw.topLeft.y, 0.12, accuracy: 1e-9)
        XCTAssertTrue(cw.isConvex)
        let back = cw.rotated(clockwise: false)
        for (a, b) in zip(back.points, q.points) {
            XCTAssertEqual(a.x, b.x, accuracy: 1e-9)
            XCTAssertEqual(a.y, b.y, accuracy: 1e-9)
        }
    }

    func testPerspectiveCropIsUprightAndRectanglesCropAsBefore() throws {
        // A 400×300 white image with a dark band along its top edge.
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 240, width: 400, height: 60)) // top 60 px (CG is bottom-up)
        let image = ctx.makeImage()!
        // A rectangle: exactly the pixels, as before.
        let plain = try XCTUnwrap(QuadImage.crop(image, quad: Quad(rect: CGRect(x: 0.25, y: 0, width: 0.5, height: 0.5))))
        XCTAssertEqual(plain.width, 200)
        XCTAssertEqual(plain.height, 150)
        // A slanted quad: comes out upright, sized from its sides (wider than tall, like the
        // quad), with the dark band on top.
        let slanted = Quad(topLeft: CGPoint(x: 0.1, y: 0.05), topRight: CGPoint(x: 0.9, y: 0.0),
                           bottomRight: CGPoint(x: 0.85, y: 0.95), bottomLeft: CGPoint(x: 0.15, y: 0.9))
        let corrected = try XCTUnwrap(QuadImage.crop(image, quad: slanted))
        XCTAssertTrue((250...400).contains(corrected.width), "\(corrected.width)")
        XCTAssertTrue((230...380).contains(corrected.height), "\(corrected.height)")
        XCTAssertGreaterThan(corrected.width, corrected.height)
        let gray = try XCTUnwrap(ImageFiles.grayscalePixels(corrected, maxSide: 100))
        let top = gray.pixels[2 * gray.width + gray.width / 2], bottom = gray.pixels[(gray.height - 3) * gray.width + gray.width / 2]
        XCTAssertLessThan(top, 80, "dark band on top")
        XCTAssertGreaterThan(bottom, 200)
    }

    func testTextInsideASlantedArea() {
        let slanted = Quad(topLeft: CGPoint(x: 0.3, y: 0.2), topRight: CGPoint(x: 0.7, y: 0.2),
                           bottomRight: CGPoint(x: 0.7, y: 0.6), bottomLeft: CGPoint(x: 0.1, y: 0.6))
        // Fully inside, and outside the slant (in the box but not the shape).
        XCTAssertEqual(slanted.intersectionArea(with: CGRect(x: 0.4, y: 0.3, width: 0.2, height: 0.02)), 0.004, accuracy: 1e-9)
        XCTAssertEqual(slanted.intersectionArea(with: CGRect(x: 0.1, y: 0.2, width: 0.05, height: 0.02)), 0, accuracy: 1e-9)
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
        // A detected area: its text goes and the placeholder takes its place; captions stay.
        let detected = Figure(id: "sug001", rect: CGRect(x: 0.05, y: 0.25, width: 0.9, height: 0.14), source: .vision)
        set.restore(DocumentSet.FigureSnapshot(figures: [detected], editedText: nil, aiText: nil, document: nil), page: pageID)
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
        set.setEditedText("Otsikko\nKuvateksti\nJÄSENKORTTI\nOmistajan nimi: Matti\nLoppu\nOma lisäys", for: pageID)
        let id = try XCTUnwrap(set.addFigure(CGRect(x: 0.05, y: 0.25, width: 0.9, height: 0.14), page: pageID))
        let lines = set.page(pageID)!.finalText.components(separatedBy: "\n")
        XCTAssertFalse(lines.contains("JÄSENKORTTI"), "exactly the OCR line: removed")
        XCTAssertTrue(lines.contains("Omistajan nimi: Matti"), "edited by hand: kept")
        XCTAssertTrue(lines.contains("Oma lisäys"))
        XCTAssertEqual(lines.filter { Markdown.figureID(inLine: $0) == id }.count, 1)
        // Removing the area puts nothing back.
        set.removeFigure(id, page: pageID)
        XCTAssertFalse(set.page(pageID)!.finalText.contains("JÄSENKORTTI"))
    }

    func testDetectedAreasFromBeforeGetTheirTagsWhenTheSetIsOpened() throws {
        let detected = Figure(id: "sug001", rect: CGRect(x: 0.1, y: 0.05, width: 0.3, height: 0.04), source: .vision)
        var page = Page(fileName: "p.png")
        try Data().write(to: folder.appendingPathComponent("pages/p.png"))
        page.ocrLines = [TextLine(text: "rivi 0", box: CGRect(x: 0.1, y: 0.8, width: 0.8, height: 0.03), confidence: 1)]
        page.figures = [detected]
        page.editedText = "rivi 0 (korjattu)"
        var manifest = SetManifest(name: "Testi")
        manifest.pages = [page]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        let lines = set.pages[0].finalText.components(separatedBy: "\n")
        XCTAssertEqual(lines.map { Markdown.figureID(inLine: $0) }, ["sug001", nil])
        XCTAssertEqual(lines[1], "rivi 0 (korjattu)")
        // Once: after that, removing the tag by hand isn't undone by opening the set again.
        set.setEditedText("rivi 0 (korjattu)", for: set.pages[0].id)
        let again = try DocumentSet.open(folder: folder)
        XCTAssertEqual(again.pages[0].finalText, "rivi 0 (korjattu)")
        XCTAssertEqual(again.pages[0].dismissedFigures?.map(\.id), ["sug001"])
    }

    func testRemovingADetectedAreaRemembersItAndRestoringBringsItBack() throws {
        let detected = Figure(id: "sug001", rect: CGRect(x: 0.1, y: 0.05, width: 0.3, height: 0.04), source: .vision)
        let (set, pageID) = try makeSet(text: "rivi 0\nrivi 1", figures: [detected])
        set.setEditedText("![Kuva](figure:sug001)\nrivi 0 (korjattu)\nrivi 1", for: pageID)
        set.removeFigure("sug001", page: pageID)
        var page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.figureList, [])
        XCTAssertEqual(page.dismissedFigures, [detected])
        XCTAssertEqual(page.finalText, "rivi 0 (korjattu)\nrivi 1")
        // Restored: the area and its tag at its place.
        set.restoreDetectedFigure("sug001", page: pageID)
        page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.figureList, [detected])
        XCTAssertNil(page.dismissedFigures)
        XCTAssertEqual(page.finalText.components(separatedBy: "\n").first.flatMap(Markdown.figureID(inLine:)), "sug001")
        // A drawn area removed is just gone.
        let drawn = try XCTUnwrap(set.addFigure(CGRect(x: 0.5, y: 0.6, width: 0.3, height: 0.2), page: pageID))
        set.removeFigure(drawn, page: pageID)
        XCTAssertNil(set.page(pageID)?.dismissedFigures)
    }

    func testDeletingADetectedAreasTagLineDismissesItAndUndoingBringsItBack() throws {
        let detected = Figure(id: "sug001", rect: CGRect(x: 0.1, y: 0.05, width: 0.3, height: 0.04), source: .vision)
        let (set, pageID) = try makeSet(text: "rivi 0\nrivi 1", figures: [detected])
        let withTag = set.page(pageID)!.finalText
        XCTAssertTrue(DocumentSet.lines(withTag, referTo: "sug001"), "detected areas are in the automatic text")
        set.setEditedText("rivi 0\nrivi 1", for: pageID)
        XCTAssertEqual(set.page(pageID)?.figureList, [])
        XCTAssertEqual(set.page(pageID)?.dismissedFigures, [detected])
        set.setEditedText(withTag, for: pageID)
        XCTAssertEqual(set.page(pageID)?.figureList, [detected])
        XCTAssertEqual(set.page(pageID)?.dismissedFigures, [])
    }

    func testAddImageAddsTheTagAndAnEstimatedAreaAtOnce() throws {
        // Lines 0...5 at tops 0.10, 0.18, ... 0.50, from x 0.1 to 0.9.
        let (set, pageID) = try makeSet(text: (0..<6).map { "rivi \($0)" }.joined(separator: "\n"))
        let before = try XCTUnwrap(set.figureSnapshot(pageID))
        let id = try XCTUnwrap(set.addImage(beforeLine: 3, page: pageID))
        let page = try XCTUnwrap(set.page(pageID))
        let lines = page.finalText.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 7)
        XCTAssertEqual(Markdown.figureID(inLine: lines[3]), id)
        XCTAssertTrue(lines.contains("rivi 3"), "the guessed area doesn't take text out")
        let area = try XCTUnwrap(page.figureList.first { $0.id == id }).rect
        // Below "rivi 2" (bottom 0.29), the column's width, a quarter of the page.
        XCTAssertEqual(area.minY, 0.30, accuracy: 0.005)
        XCTAssertEqual(area.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(area.width, 0.8, accuracy: 0.001)
        XCTAssertEqual(area.height, 0.25, accuracy: 0.001)
        // Near the bottom it stays on the page.
        let low = try XCTUnwrap(set.addImage(beforeLine: 99, page: pageID))
        XCTAssertLessThanOrEqual(try XCTUnwrap(set.page(pageID)?.figureList.first { $0.id == low }).rect.maxY, 1)
        // One step back.
        set.restore(before, page: pageID)
        XCTAssertEqual(set.page(pageID)?.figureList, [])
        XCTAssertNil(set.page(pageID)?.editedText)
    }

    func testAddImageTakesBackARemovedDetectedAreaNearby() throws {
        let detected = Figure(id: "sug001", rect: CGRect(x: 0.3, y: 0.31, width: 0.4, height: 0.1), source: .vision)
        let (set, pageID) = try makeSet(text: (0..<6).map { "rivi \($0)" }.joined(separator: "\n"), figures: [detected])
        set.removeFigure("sug001", page: pageID)
        let id = try XCTUnwrap(set.addImage(beforeLine: 3, page: pageID))
        let page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.figureList.first { $0.id == id }?.quad, detected.quad)
        XCTAssertNil(page.dismissedFigures)
    }

    func testDocumentSectionsFollowPageMarkers() {
        let lines = ["eka", "toka", DocumentText.markerLine(page: 2), "kolmas", DocumentText.markerLine(page: 3), "neljäs"]
        XCTAssertEqual(DocumentSet.documentSection(page: 1, in: lines), 0..<2)
        XCTAssertEqual(DocumentSet.documentSection(page: 2, in: lines), 3..<4)
        XCTAssertEqual(DocumentSet.documentSection(page: 3, in: lines), 5..<6)
    }

    func testAddImageFromAJoinedParagraphEstimatesBelowIt() throws {
        // Lines 0...5 at tops 0.10 ... 0.50; the first three joined into one paragraph.
        let (set, pageID) = try makeSet(text: ["Ensimmäinen rivi tekstiä", "toinen rivi jatkaa", "kolmas rivi loppuu.", "Neljäs", "Viides", "Kuudes"]
            .joined(separator: "\n"))
        set.joinLines()
        set.saveDocumentText("Ensimmäinen rivi tekstiä toinen rivi jatkaa kolmas rivi loppuu.\n\nNeljäs\n\n# Viides\nKuudes")
        // Edited by hand: the tag goes where the cursor is, the area below the paragraph.
        let id = try XCTUnwrap(set.addImageFromDocument(rect: nil, beforeLine: 1, page: pageID))
        let doc = try XCTUnwrap(set.document)
        XCTAssertEqual(doc.text.components(separatedBy: "\n")[1], Markdown.placeholder(id: id, description: String(localized: "Image")))
        XCTAssertTrue(doc.edited)
        XCTAssertFalse(set.documentIsStale, "the page's text got the tag too, and the document stays up to date")
        let page = try XCTUnwrap(set.page(pageID))
        XCTAssertTrue(DocumentSet.lines(page.finalText, referTo: id))
        // Below "kolmas rivi loppuu." (bottom 0.29).
        XCTAssertEqual(try XCTUnwrap(page.figureList.first { $0.id == id }).rect.minY, 0.30, accuracy: 0.005)
    }

    func testAreaFromAnUneditedDocumentJoinsAgain() throws {
        let (set, pageID) = try makeSet(text: (0..<6).map { "rivi \($0)" }.joined(separator: "\n"))
        set.joinLines()
        let id = try XCTUnwrap(set.addImageFromDocument(rect: CGRect(x: 0.2, y: 0.295, width: 0.5, height: 0.04), beforeLine: 0, page: pageID))
        let doc = try XCTUnwrap(set.document)
        XCTAssertFalse(doc.edited)
        XCTAssertFalse(set.documentIsStale)
        XCTAssertTrue(DocumentSet.lines(doc.text, referTo: id), doc.text)
        // A typed tag in the document gets its area under its own id.
        set.saveDocumentText(doc.text + "\n![Oma](figure:typed1)")
        XCTAssertEqual(set.addImageFromDocument(rect: CGRect(x: 0.2, y: 0.6, width: 0.5, height: 0.2), id: "typed1", beforeLine: 0, page: pageID), "typed1")
        XCTAssertEqual(set.document?.text.components(separatedBy: "\n").filter { Markdown.figureID(inLine: $0) == "typed1" }.count, 1)
        XCTAssertTrue(set.page(pageID)!.figureList.contains { $0.id == "typed1" })
    }

    func testAnAreaGoesToATagWithoutOneRightThere() throws {
        let (set, pageID) = try makeSet(text: (0..<6).map { "rivi \($0)" }.joined(separator: "\n"))
        // A tag typed by hand before line 3, with no area yet.
        set.setEditedText("rivi 0\nrivi 1\nrivi 2\n![Kuva](figure:typed1)\nrivi 3\nrivi 4\nrivi 5", for: pageID)
        let id = set.addFigure(CGRect(x: 0.2, y: 0.295, width: 0.5, height: 0.04), page: pageID)
        XCTAssertEqual(id, "typed1")
        let page = try XCTUnwrap(set.page(pageID))
        XCTAssertEqual(page.figureList.map(\.id), ["typed1"])
        XCTAssertEqual(page.finalText.components(separatedBy: "\n").compactMap(Markdown.figureID(inLine:)), ["typed1"])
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
