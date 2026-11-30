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
    private func makeSet(_ pages: [(id: UUID, edited: String?, reflowedFrom: String?)], document: JoinedDocument? = nil) throws -> DocumentSet {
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

    func testDocumentGoesStaleWhenPagesChange() throws {
        let a = UUID(), b = UUID()
        let set = try makeSet([(a, "eka sivu", nil), (b, "toka sivu", nil)])
        XCTAssertNil(set.document)
        XCTAssertFalse(set.documentIsStale)

        set.setJoinedDocument("eka sivu toka sivu")
        XCTAssertFalse(set.documentIsStale)

        // Edited page text.
        set.setEditedText("eka sivu, korjattu", for: a)
        XCTAssertTrue(set.documentIsStale)
        set.setEditedText("eka sivu", for: a)
        XCTAssertFalse(set.documentIsStale)

        // Reordered pages.
        set.move(fromOffsets: [1], toOffset: 0)
        XCTAssertTrue(set.documentIsStale)
        set.move(fromOffsets: [1], toOffset: 0)
        XCTAssertFalse(set.documentIsStale)

        // Saved with the set.
        let reopened = try DocumentSet.open(folder: folder)
        XCTAssertEqual(reopened.document?.text, "eka sivu toka sivu")
        XCTAssertFalse(reopened.documentIsStale)
    }

    func testEditingTheDocumentIsRemembered() throws {
        let set = try makeSet([(UUID(), "teksti", nil)])
        set.setJoinedDocument("teksti")
        XCTAssertEqual(set.document?.edited, false)
        set.saveDocumentText("teksti")
        XCTAssertEqual(set.document?.edited, false, "saving unchanged text isn't an edit")
        set.saveDocumentText("teksti, korjattu")
        XCTAssertEqual(set.document?.edited, true)
        XCTAssertFalse(set.documentIsStale, "editing the document doesn't make it stale")
        set.setJoinedDocument("teksti")
        XCTAssertEqual(set.document?.edited, false)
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

    func testLinesAreJoinedByThemselvesUnlessEditedByHand() throws {
        let a = UUID(), b = UUID()
        let set = try makeSet([(a, "Ensimmäinen kappale jatkuu\nseuraavalla rivillä.", nil), (b, "Toinen sivu.", nil)])
        // Combining is the user's step: nothing until then.
        XCTAssertFalse(set.joinLinesIfNeeded())
        XCTAssertNil(set.document)
        set.joinLines()
        XCTAssertTrue(set.document!.text.hasPrefix("Ensimmäinen kappale jatkuu seuraavalla rivillä."), set.document!.text)
        XCTAssertTrue(set.document!.text.contains(DocumentText.markerLine(page: 2)))
        XCTAssertFalse(set.joinLinesIfNeeded(), "up to date")
        // A page changes: joined again, since nothing was edited here.
        set.setEditedText("Toinen sivu, korjattu.", for: b)
        XCTAssertTrue(set.documentIsStale)
        XCTAssertTrue(set.joinLinesIfNeeded())
        XCTAssertTrue(set.document!.text.contains("Toinen sivu, korjattu."), set.document!.text)
        // Edited by hand: kept, even when pages change; Ignore keeps it as it is.
        set.saveDocumentText("# Otsikko\n\n" + set.document!.text)
        set.setEditedText("Toinen sivu, taas.", for: b)
        XCTAssertFalse(set.joinLinesIfNeeded())
        XCTAssertTrue(set.document!.text.hasPrefix("# Otsikko"))
        XCTAssertTrue(set.documentIsStale)
        set.acceptDocumentAsIs()
        XCTAssertFalse(set.documentIsStale)
        XCTAssertTrue(set.document!.edited)
        // Join Again replaces it; restoring brings the edits back.
        let edited = set.document
        set.joinLines()
        XCTAssertFalse(set.document!.edited)
        set.restoreDocument(edited)
        XCTAssertEqual(set.document, edited)
    }

    func testPagesWithGaps() throws {
        let set = try makeSet([(UUID(), "ei aukkoja", nil), (UUID(), "[?] ja [?]", nil), (UUID(), "yksi [?]", nil)])
        XCTAssertEqual(set.pagesWithGaps.map(\.number), [2, 3])
        XCTAssertEqual(set.pagesWithGaps.map(\.gaps), [2, 1])
    }

    func testFingerprintDependsOnTextAndOrder() {
        let a = UUID(), b = UUID()
        let base = DocumentText.fingerprint(pages: [(a, "x"), (b, "y")])
        XCTAssertEqual(base, DocumentText.fingerprint(pages: [(a, "x"), (b, "y")]))
        XCTAssertNotEqual(base, DocumentText.fingerprint(pages: [(b, "y"), (a, "x")]))
        XCTAssertNotEqual(base, DocumentText.fingerprint(pages: [(a, "x "), (b, "y")]))
        XCTAssertNotEqual(base, DocumentText.fingerprint(pages: [(a, "xy"), (b, "")]))
    }
}
