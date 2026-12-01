import XCTest
@testable import Scanman

final class DocumentTextTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanDocTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A set with pages whose (empty) image files exist, so opening keeps them.
    private func makeSet(_ pages: [(id: UUID, edited: String?, reflowedFrom: String?)], document: CombinedDocument? = nil) throws -> DocumentSet {
        var manifest = SetManifest(name: "Testi")
        for page in pages {
            let file = page.id.uuidString + ".png"
            try Data().write(to: folder.appendingPathComponent("pages").appendingPathComponent(file))
            var p = Page(fileName: file)
            p.id = page.id
            p.editedText = page.edited
            p.reflowedFrom = page.reflowedFrom
            manifest.pages.append(p)
        }
        manifest.document = document
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        return try DocumentSet.open(folder: folder)
    }

    func testDocumentTextStaysAsItIsWhenPagesChange() throws {
        let a = UUID(), b = UUID()
        let set = try makeSet([(a, "eka sivu", nil), (b, "toka sivu", nil)])
        XCTAssertNil(set.document)

        set.setCombinedDocument("eka sivu toka sivu")
        // Once combined, the document text is the set's text: page edits and moves leave it be.
        set.setEditedText("eka sivu, korjattu", for: a)
        set.move(fromOffsets: [1], toOffset: 0)
        XCTAssertEqual(set.document?.text, "eka sivu toka sivu")

        // Saved with the set.
        let reopened = try DocumentSet.open(folder: folder)
        XCTAssertEqual(reopened.document?.text, "eka sivu toka sivu")
    }

    func testEditsToTheDocumentAreSaved() throws {
        let set = try makeSet([(UUID(), "teksti", nil)])
        set.setCombinedDocument("teksti")
        set.saveDocumentText("teksti, korjattu")
        XCTAssertEqual(set.document?.text, "teksti, korjattu")
        XCTAssertEqual(try DocumentSet.open(folder: folder).document?.text, "teksti, korjattu")
    }

    /// Earlier versions kept a fingerprint of the pages, when the lines were joined and whether
    /// the text was edited: such a document opens, and those keys are no longer written.
    func testDocumentFromAnEarlierVersionOpens() throws {
        let page = UUID()
        try Data().write(to: folder.appendingPathComponent("pages/p.png"))
        let old = """
        {"version":1,"name":"Vanha","createdAt":"2026-11-01T10:00:00Z","detectedFiguresInText":true,
         "pages":[{"id":"\(page.uuidString)","fileName":"p.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0}],
         "document":{"text":"vanha teksti","fingerprint":"abc","joinedAt":"2026-11-01T10:00:00Z","edited":true,
                     "pageIDs":["\(page.uuidString)"]}}
        """
        try Data(old.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        XCTAssertEqual(set.document, CombinedDocument(text: "vanha teksti", pageIDs: [page]))
        set.saveDocumentText("uusi teksti")
        let saved = try String(contentsOf: folder.appendingPathComponent(DocumentSet.manifestName), encoding: .utf8)
        XCTAssertFalse(saved.contains("fingerprint"))
        XCTAssertFalse(saved.contains("joinedAt"))
    }

    func testPerPageJoinedTextIsMigratedBack() throws {
        let a = UUID(), b = UUID()
        let set = try makeSet([
            (a, "rivit yhdistetty yhdeksi kappaleeksi", "rivit yhdis-\ntetty yhdeksi\nkappaleeksi"),
            (b, nil, nil),
        ])
        XCTAssertEqual(set.page(a)?.editedText, "rivit yhdis-\ntetty yhdeksi\nkappaleeksi")
        XCTAssertNil(set.page(a)?.reflowedFrom)
        XCTAssertNil(set.page(b)?.editedText)
        // And it was saved.
        XCTAssertNil(try DocumentSet.open(folder: folder).page(a)?.reflowedFrom)
    }

    func testOldManifestWithoutDocumentDecodes() throws {
        let old = #"{"version":1,"name":"Vanha","createdAt":"2026-11-01T10:00:00Z","pages":[]}"#
        try Data(old.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        XCTAssertNil(try DocumentSet.open(folder: folder).document)
    }

    func testCombiningIsTheUsersStep() throws {
        let a = UUID(), b = UUID()
        let set = try makeSet([(a, "Ensimmäinen kappale jatkuu\nseuraavalla rivillä.", nil), (b, "Toinen sivu.", nil)])
        XCTAssertNil(set.document)
        set.combine()
        XCTAssertTrue(set.document!.text.hasPrefix("Ensimmäinen kappale jatkuu seuraavalla rivillä."), set.document!.text)
        XCTAssertTrue(set.document!.text.contains(DocumentText.markerLine(page: 2)))
        // Edited by hand: kept when pages change.
        set.saveDocumentText("# Otsikko\n\n" + set.document!.text)
        set.setEditedText("Toinen sivu, korjattu.", for: b)
        XCTAssertTrue(set.document!.text.hasPrefix("# Otsikko"))
        XCTAssertFalse(set.document!.text.contains("korjattu"))
        // Join Again replaces it with the pages joined anew; restoring brings the edits back.
        let edited = set.document
        set.combine()
        XCTAssertTrue(set.document!.text.contains("Toinen sivu, korjattu."), set.document!.text)
        XCTAssertFalse(set.document!.text.hasPrefix("# Otsikko"))
        set.restoreDocument(edited)
        XCTAssertEqual(set.document, edited)
    }

    /// A view saving its typed text as a trashed set closes doesn't make the set's folder again.
    func testSavingASetWhoseFolderIsGoneDoesNothing() throws {
        let page = UUID()
        let set = try makeSet([(page, "teksti", nil)])
        try FileManager.default.removeItem(at: folder)
        set.setEditedText("uusi teksti", for: page)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testPagesWithGaps() throws {
        let set = try makeSet([(UUID(), "ei aukkoja", nil), (UUID(), "[?] ja [?]", nil), (UUID(), "yksi [?]", nil)])
        XCTAssertEqual(set.pagesWithGaps.map(\.number), [2, 3])
        XCTAssertEqual(set.pagesWithGaps.map(\.gaps), [2, 1])
    }
}
