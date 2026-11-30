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
