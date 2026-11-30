import XCTest
@testable import Scanman

final class PageSlicesTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()
    private func m(_ n: Int) -> String { DocumentText.markerLine(page: n) }

    func testEachPageGetsItsPart() {
        let text = "# Otsikko\n\nEka sivu.\n\n\(m(2))\n\nToka sivu.\n\n\(m(3))\n\nKolmas."
        let slices = DocumentText.pageSlices(of: text, pageIDs: [a, b, c])
        XCTAssertEqual(slices[a], "# Otsikko\n\nEka sivu.")
        XCTAssertEqual(slices[b], "Toka sivu.")
        XCTAssertEqual(slices[c], "Kolmas.")
    }

    /// Joining puts a paragraph that continues on the next page before that page's marker:
    /// the whole paragraph is the first page's.
    func testAParagraphOverThePageBoundaryIsInOnePart() {
        let text = "Alku ja kappale, joka jatkuu seuraavalla sivulla loppuun asti.\n\n\(m(2))\n\nToinen kappale."
        let slices = DocumentText.pageSlices(of: text, pageIDs: [a, b])
        XCTAssertEqual(slices[a], "Alku ja kappale, joka jatkuu seuraavalla sivulla loppuun asti.")
        XCTAssertEqual(slices[b], "Toinen kappale.")
    }

    /// A marker the user deleted: that page has no part (its text falls back to its own).
    func testADeletedMarkerLeavesThePageWithoutAPart() {
        let text = "Eka.\n\nToka ilman merkkiä.\n\n\(m(3))\n\nKolmas."
        let slices = DocumentText.pageSlices(of: text, pageIDs: [a, b, c])
        XCTAssertEqual(slices[a], "Eka.\n\nToka ilman merkkiä.")
        XCTAssertNil(slices[b])
        XCTAssertEqual(slices[c], "Kolmas.")
    }

    /// Pages moved since joining: markers still name the pages by their order when joined.
    /// A marker of a page that's gone adds to the page before it.
    func testMovedAndRemovedPages() {
        let text = "Eka.\n\(m(2))\nToka.\n\(m(3))\nKolmas."
        // Joined as a, b, c; page c has since been removed.
        let slices = DocumentText.pageSlices(of: text, pageIDs: [a, b])
        XCTAssertEqual(slices[a], "Eka.")
        XCTAssertEqual(slices[b], "Toka.\nKolmas.")
        XCTAssertNil(slices[c])
    }

    func testMarkerOffsets() {
        let text = "Eka.\n\(m(2))\nToka."
        XCTAssertEqual(DocumentText.markerOffset(page: 1, in: text), 0)
        XCTAssertEqual(DocumentText.markerOffset(page: 2, in: text), 5)
        XCTAssertNil(DocumentText.markerOffset(page: 3, in: text))
    }

    func testReplacingOnePagesPartKeepsTheRest() {
        let text = "Eka, muokattu.\n\n\(m(2))\n\nVanha toka.\n\n\(m(3))\n\nKolmas, muokattu."
        XCTAssertEqual(DocumentText.replacingPageSlice(page: 2, in: text, with: "Uusi toka.\nRivi."),
                       "Eka, muokattu.\n\n\(m(2))\n\nUusi toka.\nRivi.\n\n\(m(3))\n\nKolmas, muokattu.")
        XCTAssertEqual(DocumentText.replacingPageSlice(page: 1, in: text, with: "Uusi eka."),
                       "Uusi eka.\n\n\(m(2))\n\nVanha toka.\n\n\(m(3))\n\nKolmas, muokattu.")
        XCTAssertEqual(DocumentText.replacingPageSlice(page: 3, in: text, with: "Uusi kolmas."),
                       "Eka, muokattu.\n\n\(m(2))\n\nVanha toka.\n\n\(m(3))\n\nUusi kolmas.")
        XCTAssertNil(DocumentText.replacingPageSlice(page: 4, in: text, with: "x"))
    }
}

/// After combining: the set's pages' parts of the document, and replacing one page's part.
final class CombinedSetTests: XCTestCase {
    func testReplacingAPagesPartKeepsTheOtherEditsAndUpToDateness() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
        let p1 = UUID(), p2 = UUID()
        let manifest = """
            {"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","pages":[
              {"id":"\(p1.uuidString)","fileName":"a.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"# Eka sivu\\n\\nEka sivu.\\n"},
              {"id":"\(p2.uuidString)","fileName":"b.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"Vanha toka."}
            ]}
            """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        XCTAssertFalse(set.isCombined)
        XCTAssertTrue(set.documentSlices.isEmpty)
        set.joinLines()
        XCTAssertTrue(set.isCombined)
        set.saveDocumentText(set.document!.text.replacingOccurrences(of: "Eka sivu.", with: "# Eka sivu, otsikoksi."))
        XCTAssertEqual(set.documentSlices[p1], "# Eka sivu\n\n# Eka sivu, otsikoksi.")
        XCTAssertEqual(set.documentSlices[p2], "Vanha toka.")

        // Page 2 read again: its new text replaces its part; page 1's edit stays.
        let previous = set.page(p2)!.finalText
        set.setEditedText("Uusi toka\nkahdella rivillä.", for: p2)
        let before = try XCTUnwrap(set.replaceDocumentSlice(of: p2, with: "Uusi toka\nkahdella rivillä.", previousPageText: previous))
        XCTAssertTrue(before.text.contains("Vanha toka."))
        XCTAssertEqual(set.documentSlices[p1], "# Eka sivu\n\n# Eka sivu, otsikoksi.")
        XCTAssertEqual(set.documentSlices[p2], "Uusi toka kahdella rivillä.")
        XCTAssertFalse(set.documentIsStale, "up to date with the pages, as it was before")
        XCTAssertTrue(set.document!.edited)
        // Moved pages: the markers still name them by the order when joined.
        set.move(fromOffsets: [1], toOffset: 0)
        XCTAssertEqual(set.documentPageNumber(of: p2), 2)
        XCTAssertEqual(set.documentSlices[p2], "Uusi toka kahdella rivillä.")
    }
}

final class PageBoundaryTests: XCTestCase {
    private func m(_ n: Int) -> String { DocumentText.markerLine(page: n) }

    /// Joining moved the start of page 2's text to the end of page 1's part.
    func testAParagraphContinuingAcrossTheBreakIsNoticed() {
        let previous = "Ensimmäinen kappale.\n\nKoskinen pyöräili vielä Lahteen ja jatkoi sieltä edelleen Hollolaan."
        XCTAssertTrue(DocumentText.paragraphContinuesFromPrevious(pageText: "sieltä edelleen Hollolaan.\nToinen rivi.",
                                                                    previousPart: previous))
        XCTAssertFalse(DocumentText.paragraphContinuesFromPrevious(pageText: "Uusi kappale alkaa tästä.",
                                                                     previousPart: previous))
        XCTAssertFalse(DocumentText.paragraphContinuesFromPrevious(pageText: "", previousPart: previous))
    }

    func testTheBoundaryToCheckSpansTheParagraphsAroundTheMarker() {
        let text = "Eka.\n\nViimeinen kappale ennen.\n\n\(m(2))\n\nEnsimmäinen jälkeen.\n\nToinen."
        let range = try! XCTUnwrap(DocumentText.boundaryRange(page: 2, in: text))
        let selected = (text as NSString).substring(with: range)
        XCTAssertTrue(selected.hasPrefix("Viimeinen kappale ennen."))
        XCTAssertTrue(selected.hasSuffix("Ensimmäinen jälkeen."))
        XCTAssertNil(DocumentText.boundaryRange(page: 1, in: text))
        XCTAssertNil(DocumentText.boundaryRange(page: 5, in: text))
    }
}

final class CombinedEditingTests: XCTestCase {
    private func makeSet() throws -> (DocumentSet, UUID, UUID, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
        let p1 = UUID(), p2 = UUID()
        let manifest = """
            {"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","pages":[
              {"id":"\(p1.uuidString)","fileName":"a.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"# Eka\\n\\nEka sivu.\\n"},
              {"id":"\(p2.uuidString)","fileName":"b.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"Toka [?] sivu."}
            ]}
            """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        return (try DocumentSet.open(folder: folder), p1, p2, folder)
    }

    /// After combining, gaps are counted and filled in the page's part of the document.
    func testGapsAreFilledInTheDocument() throws {
        let (set, _, p2, folder) = try makeSet()
        defer { try? FileManager.default.removeItem(at: folder) }
        set.joinLines()
        XCTAssertEqual(set.pagesWithGaps.map(\.number), [2])
        set.setDocumentSlice(of: p2, to: "Toka täydennetty sivu.")
        XCTAssertEqual(set.documentSlices[p2], "Toka täydennetty sivu.")
        XCTAssertTrue(set.pagesWithGaps.isEmpty)
        XCTAssertEqual(set.page(p2)?.editedText, "Toka [?] sivu.", "the page's own text isn't touched")
    }

    /// After combining, an area drawn on a page's scan puts its tag into that page's part of
    /// the document text.
    func testANewAreaGoesIntoTheDocument() throws {
        let (set, p1, p2, folder) = try makeSet()
        defer { try? FileManager.default.removeItem(at: folder) }
        set.joinLines()
        set.saveDocumentText(set.document!.text + "\n")   // edited by hand
        let id = try XCTUnwrap(set.addFigureToDocument(CGRect(x: 0.2, y: 0.1, width: 0.5, height: 0.3), page: p2))
        XCTAssertTrue(set.documentSlices[p2]?.contains("figure:\(id)") == true)
        XCTAssertFalse(set.documentSlices[p1]?.contains("figure:\(id)") == true)
        XCTAssertTrue(set.page(p2)?.figureList.contains { $0.id == id } == true)
    }
}

final class AddingAndRemovingPagesTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), n = UUID()
    private func m(_ x: Int) -> String { DocumentText.markerLine(page: x) }

    func testANewPageGoesAfterThePageBeforeIt() {
        let text = "# Eka\n\nEka.\n\n\(m(2))\n\nToka, muokattu.\n\n\(m(3))\n\nKolmas."
        // Scanned after combining, moved between pages 2 and 3.
        let result = DocumentText.addingPages([(n, "Uusi sivu.")], to: text, pageIDs: [a, b, c], pageOrder: [a, b, n, c])
        XCTAssertEqual(result.pageIDs, [a, b, n, c])
        XCTAssertEqual(result.text, "# Eka\n\nEka.\n\n\(m(2))\n\nToka, muokattu.\n\n\(m(3))\n\nUusi sivu.\n\n\(m(4))\n\nKolmas.")
        let slices = DocumentText.pageSlices(of: result.text, pageIDs: result.pageIDs)
        XCTAssertEqual(slices[n], "Uusi sivu.")
        XCTAssertEqual(slices[b], "Toka, muokattu.")
        XCTAssertEqual(slices[c], "Kolmas.")
    }

    func testANewPageAtTheEndAndAtTheStart() {
        let text = "Eka.\n\n\(m(2))\n\nToka."
        let end = DocumentText.addingPages([(n, "Loppu.")], to: text, pageIDs: [a, b], pageOrder: [a, b, n])
        XCTAssertEqual(end.text, "Eka.\n\n\(m(2))\n\nToka.\n\n\(m(3))\n\nLoppu.\n")
        let start = DocumentText.addingPages([(n, "Alku.")], to: text, pageIDs: [a, b], pageOrder: [n, a, b])
        XCTAssertEqual(start.pageIDs, [n, a, b])
        XCTAssertEqual(start.text, "Alku.\n\n\(m(2))\n\nEka.\n\n\(m(3))\n\nToka.")
        XCTAssertEqual(DocumentText.pageSlices(of: start.text, pageIDs: start.pageIDs)[a], "Eka.")
    }

    func testARemovedPagesSectionGoes() {
        let text = "Eka.\n\n\(m(2))\n\nToka.\n\n\(m(3))\n\nKolmas."
        let middle = DocumentText.removingPages([b], from: text, pageIDs: [a, b, c])
        XCTAssertEqual(middle.pageIDs, [a, c])
        XCTAssertEqual(middle.text, "Eka.\n\n\(m(2))\n\nKolmas.")
        let first = DocumentText.removingPages([a], from: text, pageIDs: [a, b, c])
        XCTAssertEqual(first.text, "Toka.\n\n\(m(2))\n\nKolmas.")
        XCTAssertEqual(DocumentText.pageSlices(of: first.text, pageIDs: first.pageIDs)[c], "Kolmas.")
    }
}

/// Pages added or removed after combining, and the banners' actions.
final class PagesAfterCombiningTests: XCTestCase {
    func testNewAndRemovedPagesAndTheirSections() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
        let p1 = UUID(), p2 = UUID(), p3 = UUID()
        func page(_ id: UUID, _ file: String, _ text: String) -> String {
            #"{"id":"\#(id.uuidString)","fileName":"\#(file)","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"\#(text)"}"#
        }
        let manifest = #"{"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","pages":["#
            + [page(p1, "a.png", "Eka sivu.\\n"), page(p2, "b.png", "Toka sivu.\\n")].joined(separator: ",") + "]}"
        try Data(manifest.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        XCTAssertTrue(set.pagesNotInDocument.isEmpty, "not combined: nothing to add")
        set.joinLines()
        set.saveDocumentText("# Otsikko\n\n" + set.document!.text)   // edited by hand
        XCTAssertTrue(set.pagesNotInDocument.isEmpty)

        // A page scanned after combining, and moved to the middle.
        let pages = folder.appendingPathComponent("pages")
        try Data("x".utf8).write(to: pages.appendingPathComponent("c.png"))
        let new = try set.addPage(imageAt: pages.appendingPathComponent("c.png"), move: false)
        set.setEditedText("Uusi sivu.", for: new.id)
        set.move(fromOffsets: [2], toOffset: 1)
        XCTAssertEqual(set.pagesNotInDocument, [new.id])
        XCTAssertNotNil(set.addNewPagesToDocument())
        XCTAssertTrue(set.pagesNotInDocument.isEmpty)
        XCTAssertEqual(set.documentPageIDs, [p1, new.id, p2])
        XCTAssertEqual(set.documentSlices[new.id], "Uusi sivu.")
        XCTAssertEqual(set.documentSlices[p1], "# Otsikko\n\nEka sivu.", "the edit stays")
        XCTAssertEqual(set.documentSlices[p2], "Toka sivu.")
        _ = p3

        // A page removed: its section stays until removed from the document.
        set.remove(p1)
        XCTAssertEqual(set.removedPagesInDocument, [p1])
        XCTAssertTrue(set.document!.text.contains("Eka sivu."))
        XCTAssertNotNil(set.removeRemovedPagesFromDocument())
        XCTAssertTrue(set.removedPagesInDocument.isEmpty)
        XCTAssertFalse(set.document!.text.contains("Eka sivu."))
        XCTAssertEqual(set.documentSlices[new.id], "Uusi sivu.")
        XCTAssertEqual(set.documentSlices[p2], "Toka sivu.")
    }
}
