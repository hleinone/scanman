import XCTest
@testable import Scanman

final class ReflowTests: XCTestCase {
    func testJoinsLinesAndKeepsBlankLineParagraphs() {
        let text = """
        Hyvä Matti,

        kiitos pitkästä kirjeestäsi, joka
        tuli perille eilen. Täällä on ollut
        kylmää koko viikon.

        Terveisin
        Liisa
        """
        XCTAssertEqual(Reflow.reflow(text), """
        Hyvä Matti,

        kiitos pitkästä kirjeestäsi, joka tuli perille eilen. Täällä on ollut kylmää koko viikon.

        Terveisin Liisa
        """)
    }

    func testRemovesHyphenationBeforeLowercase() {
        XCTAssertEqual(Reflow.reflow("Me kävimme kirjas-\ntossa ja jäätelö-\nkioskilla."),
                       "Me kävimme kirjastossa ja jäätelökioskilla.")
        // ¬ and soft hyphen work the same way.
        XCTAssertEqual(Reflow.reflow("kirjas¬\ntossa"), "kirjastossa")
        XCTAssertEqual(Reflow.reflow("kirjas\u{00AD}\ntossa"), "kirjastossa")
    }

    func testKeepsRealHyphens() {
        // Next line starts uppercase.
        XCTAssertEqual(Reflow.reflow("matka Etelä-\nSuomeen"), "matka Etelä-Suomeen")
        // Abbreviation before the hyphen.
        XCTAssertEqual(Reflow.reflow("kaikki EU-\nmaat"), "kaikki EU-maat")
        XCTAssertEqual(Reflow.reflow("kaikki EU¬\nmaat"), "kaikki EU-maat")
        // A dash after a space is punctuation, not hyphenation.
        XCTAssertEqual(Reflow.reflow("sana -\ntoinen"), "sana - toinen")
    }

    func testAmbiguousHyphensAreListedAndDecidable() {
        let spelling: (String, String) -> Bool? = { hyphenated, _ in hyphenated == "linja-auto" ? true : false }
        var plan = Reflow.plan("Menimme linja-\nautolla ja kirjoit-\nimme.", prefersHyphen: spelling)
        XCTAssertEqual(plan.hyphens.map(\.hyphenated), ["linja-autolla", "kirjoit-imme"])
        // The checker knows "linja-auto" but not "linja-autolla"; the default is to remove.
        XCTAssertEqual(plan.hyphens.map(\.removeHyphen), [true, true])
        plan.hyphens[0].removeHyphen = false
        XCTAssertEqual(plan.result, "Menimme linja-autolla ja kirjoitimme.")

        let known = Reflow.plan("Menimme linja-\nauto", prefersHyphen: spelling)
        XCTAssertEqual(known.hyphens.first?.joined, "linjaauto")
        XCTAssertEqual(known.hyphens.first?.removeHyphen, false)
        XCTAssertEqual(known.result, "Menimme linja-auto")
    }

    func testShortSentenceEndStartsParagraph() {
        let text = """
        Tämä on ensimmäinen kappale, joka jatkuu
        usealle riville ja päättyy tähän.
        Lyhyt.
        Uusi kappale alkaa isolla kirjaimella ja
        jatkuu tässä.
        """
        XCTAssertEqual(Reflow.reflow(text), """
        Tämä on ensimmäinen kappale, joka jatkuu usealle riville ja päättyy tähän. Lyhyt.

        Uusi kappale alkaa isolla kirjaimella ja jatkuu tässä.
        """)
    }

    func testFullLengthSentenceEndDoesNotBreak() {
        XCTAssertEqual(Reflow.reflow("Ensimmäinen lause päättyy tähän pisteeseen.\nToinen lause jatkuu samassa kappaleessa."),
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
        XCTAssertEqual(Reflow.reflow(text), """
        Ostoslista:

        - maitoa
        - leipää
        1. ensin
        2) sitten
        • lopuksi ja tämä jatkuu
        """)
    }

    func testKeepsGapsAndTrimsSpaces() {
        XCTAssertEqual(Reflow.reflow("  kiitos [?]  \n   kirjeestä  "), "kiitos [?] kirjeestä")
        XCTAssertEqual(Reflow.reflow(""), "")
        XCTAssertEqual(Reflow.reflow("yksi rivi"), "yksi rivi")
        XCTAssertEqual(Reflow.reflow("\n\nyksi\n\n\n\nkaksi\n"), "yksi\n\nkaksi")
    }

    func testReflowingTwiceChangesNothing() {
        let once = Reflow.reflow("Rivi yksi jatkuu\ntoiselle riville.\n\nUusi kappa-\nle tässä.")
        XCTAssertEqual(Reflow.reflow(once), once)
    }

    // MARK: Text-only PDF composition

    func testComposeMarksPagesAndJoinsAcrossThem() {
        let pages = ["Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjas-", "tossa ja loppuu.\n\nKolmas.", "Neljäs."]
        let blocks = TextPDFExporter.compose(pages: pages, options: .init(markPageBreaks: true, joinAcrossPages: true))
        XCTAssertEqual(blocks, [
            .paragraph("Ensimmäinen kappale."),
            .paragraph("Toinen kappale jatkuu kirjastossa ja loppuu."),
            .pageMarker(2),
            .paragraph("Kolmas."),
            .pageMarker(3),
            .paragraph("Neljäs."),
        ])
    }

    func testComposeWithoutOptions() {
        let pages = ["Kappale jatkuu", "seuraavalla sivulla."]
        XCTAssertEqual(TextPDFExporter.compose(pages: pages, options: .init(markPageBreaks: false, joinAcrossPages: false)),
                       [.paragraph("Kappale jatkuu"), .paragraph("seuraavalla sivulla.")])
        XCTAssertEqual(TextPDFExporter.compose(pages: pages, options: .init(markPageBreaks: false, joinAcrossPages: true)),
                       [.paragraph("Kappale jatkuu seuraavalla sivulla.")])
        // A finished sentence or an uppercase start isn't joined.
        XCTAssertFalse(TextPDFExporter.continues("Loppu.", into: "alku"))
        XCTAssertFalse(TextPDFExporter.continues("Ei loppua", into: "Alku"))
    }

    func testParagraphsKeepInnerLineBreaks() {
        XCTAssertEqual(TextPDFExporter.paragraphs(of: "rivi 1\nrivi 2\n\n\nrivi 3\n"), ["rivi 1\nrivi 2", "rivi 3"])
    }

    func testTextPDFIsWrittenAndPaginated() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scanman-text-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let long = String(repeating: "Tämä on pitkä kappale, joka täyttää sivun. ", count: 400)
        try TextPDFExporter.export(blocks: [.paragraph(long), .pageMarker(2), .paragraph("Loppu.")], title: "Testi", to: url)
        let doc = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertGreaterThan(doc.numberOfPages, 1)
        XCTAssertEqual(doc.page(at: 1)?.getBoxRect(.mediaBox).width ?? 0, 595.28, accuracy: 0.1)
    }
}
