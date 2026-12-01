import XCTest
@testable import Scanman

final class LineJoiningTests: XCTestCase {
    func testJoinsLinesAndKeepsBlankLineParagraphs() {
        let text = """
        Hyvä Matti,

        kiitos pitkästä kirjeestäsi, joka
        tuli perille eilen. Täällä on ollut
        kylmää koko viikon.

        Terveisin
        Liisa
        """
        XCTAssertEqual(LineJoining.join(text), """
        Hyvä Matti,

        kiitos pitkästä kirjeestäsi, joka tuli perille eilen. Täällä on ollut kylmää koko viikon.

        Terveisin Liisa
        """)
    }

    func testRemovesHyphenationBeforeLowercase() {
        XCTAssertEqual(LineJoining.join("Me kävimme kirjas-\ntossa ja jäätelö-\nkioskilla."),
                       "Me kävimme kirjastossa ja jäätelökioskilla.")
        // ¬ and soft hyphen work the same way.
        XCTAssertEqual(LineJoining.join("kirjas¬\ntossa"), "kirjastossa")
        XCTAssertEqual(LineJoining.join("kirjas\u{00AD}\ntossa"), "kirjastossa")
    }

    func testKeepsRealHyphens() {
        // Next line starts uppercase.
        XCTAssertEqual(LineJoining.join("matka Etelä-\nSuomeen"), "matka Etelä-Suomeen")
        // Abbreviation before the hyphen.
        XCTAssertEqual(LineJoining.join("kaikki EU-\nmaat"), "kaikki EU-maat")
        XCTAssertEqual(LineJoining.join("kaikki EU¬\nmaat"), "kaikki EU-maat")
        // A dash after a space is punctuation, not hyphenation.
        XCTAssertEqual(LineJoining.join("sana -\ntoinen"), "sana - toinen")
    }

    func testTheSpellingPreferenceDecidesAmbiguousHyphens() {
        var asked: [[String]] = []
        let spelling: (String, String) -> Bool? = { hyphenated, joined in
            asked.append([hyphenated, joined])
            return hyphenated == "linja-auto" ? true : hyphenated == "kirjoit-imme" ? false : nil
        }
        // The checker knows "linja-auto" but not "linja-autolla": unknown words lose the hyphen.
        XCTAssertEqual(LineJoining.join("Menimme linja-\nautolla ja kirjoit-\nimme.", prefersHyphen: spelling),
                       "Menimme linjaautolla ja kirjoitimme.")
        XCTAssertEqual(asked, [["linja-autolla", "linjaautolla"], ["kirjoit-imme", "kirjoitimme"]])
        XCTAssertEqual(LineJoining.join("Menimme linja-\nauto", prefersHyphen: spelling), "Menimme linja-auto")
        // A real hyphen (capital or abbreviation) isn't asked about.
        asked = []
        XCTAssertEqual(LineJoining.join("kaikki EU-\nmaat", prefersHyphen: spelling), "kaikki EU-maat")
        XCTAssertEqual(asked, [])
    }

    func testShortSentenceEndStartsParagraph() {
        let text = """
        Tämä on ensimmäinen kappale, joka jatkuu
        usealle riville ja päättyy tähän.
        Lyhyt.
        Uusi kappale alkaa isolla kirjaimella ja
        jatkuu tässä.
        """
        XCTAssertEqual(LineJoining.join(text), """
        Tämä on ensimmäinen kappale, joka jatkuu usealle riville ja päättyy tähän. Lyhyt.

        Uusi kappale alkaa isolla kirjaimella ja jatkuu tässä.
        """)
    }

    func testFullLengthSentenceEndDoesNotBreak() {
        XCTAssertEqual(LineJoining.join("Ensimmäinen lause päättyy tähän pisteeseen.\nToinen lause jatkuu samassa kappaleessa."),
                       "Ensimmäinen lause päättyy tähän pisteeseen. Toinen lause jatkuu samassa kappaleessa.")
    }

    func testListItemsStayOnTheirOwnLines() {
        let text = """
        Ostoslista:
        - maitoa
        - leipää
        1. ensin
        2) sitten
        • lopuksi
        ja tämä jatkuu
        """
        XCTAssertEqual(LineJoining.join(text), """
        Ostoslista:

        - maitoa
        - leipää
        1. ensin
        2) sitten
        • lopuksi ja tämä jatkuu
        """)
    }

    func testKeepsGapsAndTrimsSpaces() {
        XCTAssertEqual(LineJoining.join("  kiitos [?]  \n   kirjeestä  "), "kiitos [?] kirjeestä")
        XCTAssertEqual(LineJoining.join(""), "")
        XCTAssertEqual(LineJoining.join("yksi rivi"), "yksi rivi")
        XCTAssertEqual(LineJoining.join("\n\nyksi\n\n\n\nkaksi\n"), "yksi\n\nkaksi")
    }

    func testJoiningTwiceChangesNothing() {
        let once = LineJoining.join("Rivi yksi jatkuu\ntoiselle riville.\n\nUusi kappa-\nle tässä.")
        XCTAssertEqual(LineJoining.join(once), once)
    }

    // MARK: Across pages

    private func m(_ page: Int) -> String { DocumentText.markerLine(page: page) }

    func testHyphenatedWordAcrossPagesIsJoinedAndMarkerFollowsTheParagraph() {
        let text = DocumentText.lineByLine(pages: [
            "Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjas-",
            "tossa ja loppuu tähän.\n\nKolmas kappale.",
        ])
        XCTAssertEqual(text, "Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjas-\n\(m(2))\ntossa ja loppuu tähän.\n\nKolmas kappale.")
        XCTAssertEqual(LineJoining.join(text), "Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjastossa ja loppuu tähän.\n\n\(m(2))\n\nKolmas kappale.")
    }

    func testParagraphAcrossPagesWithoutHyphen() {
        let text = DocumentText.lineByLine(pages: ["Kappale jatkuu", "seuraavalla sivulla."])
        XCTAssertEqual(LineJoining.join(text), "Kappale jatkuu seuraavalla sivulla.\n\n\(m(2))")
    }

    func testMarkerBetweenParagraphsStaysThere() {
        let text = DocumentText.lineByLine(pages: ["Sivu yksi päättyy.\n", "Sivu kaksi alkaa."])
        XCTAssertEqual(LineJoining.join(text), "Sivu yksi päättyy.\n\n\(m(2))\n\nSivu kaksi alkaa.")
    }

    func testEmptyPagesKeepTheirMarkers() {
        let text = DocumentText.lineByLine(pages: ["Teksti", "", "Lisää tekstiä", ""])
        // An empty page in between ends the paragraph.
        XCTAssertEqual(LineJoining.join(text), "Teksti\n\n\(m(2))\n\n\(m(3))\n\nLisää tekstiä\n\n\(m(4))")
        XCTAssertEqual(LineJoining.join(DocumentText.lineByLine(pages: ["", "Vain toisella sivulla."])),
                       "\(m(2))\n\nVain toisella sivulla.")
    }

    func testListAcrossPages() {
        let text = DocumentText.lineByLine(pages: ["Lista:\n- yksi", "- kaksi"])
        XCTAssertEqual(LineJoining.join(text), "Lista:\n\n- yksi\n\n\(m(2))\n\n- kaksi")
    }

    // MARK: Document text

    func testMarkerLines() {
        XCTAssertEqual(DocumentText.page(ofMarkerLine: m(12)), 12)
        XCTAssertNil(DocumentText.page(ofMarkerLine: "12"))
        XCTAssertNil(DocumentText.page(ofMarkerLine: "— Page 4 —"))
        // The editor's display form parses back to the same marker.
        let shown = MarkdownEditor.display("a\n\(m(4))\nb")
        XCTAssertNotEqual(shown, "a\n\(m(4))\nb")
        XCTAssertEqual(MarkdownEditor.stored(shown), "a\n\(m(4))\nb")
    }

    func testBlocksForExport() {
        let doc = "Eka kappale\nrivinvaihdolla.\n\n\(m(2))\n\nToka."
        let first: DocumentText.Block = .paragraph([.text("Eka kappale"), .softBreak, .text("rivinvaihdolla.")])
        XCTAssertEqual(DocumentText.blocks(of: doc, markPageBreaks: true), [first, .pageMarker(2), .paragraph([.text("Toka.")])])
        XCTAssertEqual(DocumentText.blocks(of: doc, markPageBreaks: false), [first, .paragraph([.text("Toka.")])])
        // Line by line, markers sit between lines without blank lines around them.
        XCTAssertEqual(DocumentText.blocks(of: DocumentText.lineByLine(pages: ["a\nb", "c"]), markPageBreaks: true),
                       [.paragraph([.text("a"), .softBreak, .text("b")]), .pageMarker(2), .paragraph([.text("c")])])
    }

    // MARK: Exports made from the text leave the page markers out

    func testExportsLeaveThePageMarkersOutWithoutBlankLines() {
        // Between paragraphs, with blank lines around it: one blank line stays.
        XCTAssertEqual(DocumentText.removingPageMarkers("Eka.\n\n\(m(2))\n\nToka."), "Eka.\n\nToka.")
        // Cutting a paragraph (line by line): it flows on.
        XCTAssertEqual(DocumentText.removingPageMarkers("alku\n\(m(2))\njatkuu"), "alku\njatkuu")
        XCTAssertEqual(DocumentText.blocks(of: "alku\n\(m(2))\njatkuu", markPageBreaks: false),
                       [.paragraph([.text("alku"), .softBreak, .text("jatkuu")])])
        // At the very start and with a blank line on one side only.
        XCTAssertEqual(DocumentText.removingPageMarkers("\(m(2))\nToka.\n\(m(3))\n\nKolmas."), "Toka.\n\nKolmas.")
        XCTAssertEqual(DocumentText.removingPageMarkers("Eka.\n\n\(m(2))\nToka."), "Eka.\n\nToka.")
        XCTAssertEqual(DocumentText.removingPageMarkers("Ei merkkejä.\n\nKappale."), "Ei merkkejä.\n\nKappale.")
    }

    func testMarkdownExportHasNoPageMarkers() {
        let doc = "# Otsikko\n\nEka kappale.\n\n\(m(2))\n\nToka kappale\n\(m(3))\njatkuu."
        let markdown = RichExport.markdown(doc, resolved: [:])
        XCTAssertEqual(markdown, "# Otsikko\n\nEka kappale.\n\nToka kappale\njatkuu.\n")
        XCTAssertFalse(markdown.contains("Page"))
        XCTAssertFalse(markdown.contains(String(DocumentText.markerPrefix)))
        let html = RichExport.html(DocumentText.blocks(of: doc, markPageBreaks: false), resolved: [:], metadata: DocumentMetadata().resolved(setName: "T", textLanguage: "fi-FI"))
        XCTAssertFalse(html.contains("Page"))
        XCTAssertFalse(html.contains(String(DocumentText.markerPrefix)))
    }

    func testTextPDFIsWrittenAndPaginated() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scanman-text-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let long = String(repeating: "Tämä on pitkä kappale, joka täyttää sivun. ", count: 400)
        try TextPDFExporter.export(blocks: [.paragraph([.text(long)]), .pageMarker(2), .paragraph([.text("Loppu.")])], metadata: DocumentMetadata().resolved(setName: "Testi", textLanguage: ""), to: url)
        let doc = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertGreaterThan(doc.numberOfPages, 1)
        XCTAssertEqual(doc.page(at: 1)?.getBoxRect(.mediaBox).width ?? 0, 595.28, accuracy: 0.1)
    }
}
