import XCTest
import AppKit
import PDFKit
@testable import Scanman

/// Every CommonMark + GFM construct, through the one model into the preview, the web page and
/// the text-only PDF.
final class FullMarkdownTests: XCTestCase {
    static let kitchenSink = """
    # Otsikko yksi

    Setext-otsikko
    ==============

    Toinen setext
    -------------

    ### Kolmas ###
    #### Neljäs
    ##### Viides
    ###### Kuudes

    Kappale, jossa on *kursiivia*, **lihavaa**, ***molempia***, ~~yliviivattua~~, <u>alleviivattua</u> \
    ja `koodia`. **Lihavan sisällä *kursiivia* ja ~~yliviivaus~~**.
    Rivinvaihto  
    kovana, ja \\*tähti\\* ilman korostusta. Linkki [Kylään](https://example.com/kyla) ja \
    automaattinen https://example.org sekä <https://example.net>.

    > Lainaus ensimmäisellä tasolla.
    >
    > > Sisäkkäinen lainaus.
    > - lista lainauksessa

    - yksi
    - kaksi
      - sisäkkäinen
        - syvempi
    - kolme

    3. kolmas
    4. neljäs
       1. sisällä

    - [x] tehty
    - [ ] tekemättä

    ```swift
    let x = "<b>ei html</b>"
        sisennetty rivi
    ```

        sisennetty koodilohko
        toinen rivi

    ---

    | Vasen | Keski | Oikea |
    | :--- | :---: | ---: |
    | a | **b** | 1 |
    | c | `d` | 22 |

    <script>alert("x")</script>

    Tekstiä <span>muuta html:ää</span> ja <u>alleviivaus</u>.

    ![Kuva](figure:abc123)
    """

    private var blocks: [DocumentText.Block] { DocumentText.blocks(of: Self.kitchenSink, markPageBreaks: false) }

    func testModel() {
        let blocks = self.blocks
        let headings = blocks.compactMap { b -> Int? in if case .heading(let l, _) = b { return l }; return nil }
        XCTAssertEqual(headings, [1, 1, 2, 3, 4, 5, 6])
        XCTAssertTrue(blocks.contains { if case .quote(let inner) = $0 { return inner.contains { if case .quote = $0 { return true }; return false } }; return false })
        let lists = blocks.compactMap { b -> DocumentText.List? in if case .list(let l) = b { return l }; return nil }
        XCTAssertEqual(lists.count, 3)
        XCTAssertEqual(lists[1].start, 3)
        XCTAssertEqual(lists[2].items.map(\.checked), [true, false])
        XCTAssertTrue(blocks.contains(.code(language: "swift", text: "let x = \"<b>ei html</b>\"\n    sisennetty rivi")))
        XCTAssertTrue(blocks.contains(.code(language: nil, text: "sisennetty koodilohko\ntoinen rivi")))
        XCTAssertTrue(blocks.contains(.rule))
        XCTAssertTrue(blocks.contains(.image(description: "Kuva", target: "figure:abc123")))
        guard let table = blocks.compactMap({ b -> DocumentText.Table? in if case .table(let t) = b { return t }; return nil }).first else {
            return XCTFail("no table")
        }
        XCTAssertEqual(table.alignments, [.left, .center, .right])
        XCTAssertEqual(table.header.map(\.plainText), ["Vasen", "Keski", "Oikea"])
        // Inline: everything nests; escapes are plain text; HTML other than <u> stays text.
        guard case .paragraph(let inlines) = blocks.first(where: { if case .paragraph(let i) = $0 { return i.plainText.hasPrefix("Kappale") }; return false })! else { return XCTFail() }
        XCTAssertTrue(inlines.contains(.strikethrough([.text("yliviivattua")])))
        XCTAssertTrue(inlines.contains(.underline([.text("alleviivattua")])))
        XCTAssertTrue(inlines.contains(.code("koodia")))
        XCTAssertTrue(inlines.contains(.strong([.text("Lihavan sisällä "), .emphasis([.text("kursiivia")]), .text(" ja "), .strikethrough([.text("yliviivaus")])])))
        XCTAssertTrue(inlines.contains(.lineBreak))
        XCTAssertTrue(inlines.plainText.contains("*tähti*"))
        XCTAssertTrue(inlines.contains(.link(destination: "https://example.com/kyla", [.text("Kylään")])))
        XCTAssertTrue(inlines.contains(.link(destination: "https://example.org", [.text("https://example.org")])))
        XCTAssertTrue(inlines.contains(.link(destination: "https://example.net", [.text("https://example.net")])))
    }

    func testHTML() {
        let html = RichExport.html(blocks, resolved: [:], metadata: DocumentMetadata().resolved(setName: "T", textLanguage: "fi"))
        for part in [
            "<h1>Otsikko yksi</h1>", "<h1>Setext-otsikko</h1>", "<h2>Toinen setext</h2>", "<h3>Kolmas</h3>", "<h6>Kuudes</h6>",
            "<em>kursiivia</em>", "<strong>lihavaa</strong>", "<del>yliviivattua</del>", "<u>alleviivattua</u>", "<code>koodia</code>",
            "<strong>Lihavan sisällä <em>kursiivia</em> ja <del>yliviivaus</del></strong>",
            "Rivinvaihto<br>", "*tähti*", "<a href=\"https://example.com/kyla\">Kylään</a>", "<a href=\"https://example.org\">",
            "<blockquote>\n<p>Lainaus ensimmäisellä tasolla.</p>\n<blockquote>",
            "<li>yksi</li>", "<li>kaksi\n<ul>\n<li>sisäkkäinen\n<ul>\n<li>syvempi</li>", "<ol start=\"3\">",
            "<input type=\"checkbox\" disabled checked> tehty", "<input type=\"checkbox\" disabled> tekemättä",
            "<pre><code class=\"language-swift\">let x = &quot;&lt;b&gt;ei html&lt;/b&gt;&quot;\n    sisennetty rivi</code></pre>",
            "<pre><code>sisennetty koodilohko\ntoinen rivi</code></pre>", "<hr>",
            "<th style=\"text-align: left\">Vasen</th>", "<td style=\"text-align: center\"><strong>b</strong></td>",
            "<td style=\"text-align: right\">22</td>",
            "&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;", "&lt;span&gt;muuta html:ää&lt;/span&gt;",
        ] {
            XCTAssertTrue(html.contains(part), "missing: \(part)")
        }
        XCTAssertFalse(html.contains("<script>"))
        XCTAssertFalse(html.contains("<span>"))
        XCTAssertFalse(html.contains("figure:abc123"), "an unresolved image tag is left out")
        XCTAssertFalse(RichExport.isSafeLink("javascript:alert(1)"))
    }

    func testPreviewAttributes() {
        let text = RichExport.attributed(blocks, images: [:], style: .screen)
        let s = text.string as NSString
        func attribute(_ key: NSAttributedString.Key, of word: String) -> Any? {
            let r = s.range(of: word)
            XCTAssertNotEqual(r.location, NSNotFound, word)
            return r.location == NSNotFound ? nil : text.attribute(key, at: r.location, effectiveRange: nil)
        }
        func font(_ word: String) -> NSFont? { attribute(.font, of: word) as? NSFont }
        XCTAssertTrue(font("lihavaa")!.fontDescriptor.symbolicTraits.contains(.bold))
        XCTAssertTrue(font("kursiivia")!.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertNotNil(attribute(.strikethroughStyle, of: "yliviivattua"))
        XCTAssertNotNil(attribute(.underlineStyle, of: "alleviivattua"))
        XCTAssertTrue(font("koodia")!.isFixedPitch)
        XCTAssertTrue(font("sisennetty koodilohko")!.isFixedPitch)
        XCTAssertEqual((attribute(.link, of: "Kylään") as? URL)?.absoluteString, "https://example.com/kyla")
        XCTAssertGreaterThan(font("Otsikko yksi")!.pointSize, font("Kuudes")!.pointSize)
        // Quotes sit in a block with a bar, nested ones in two.
        let outer = (attribute(.paragraphStyle, of: "Lainaus ensimmäisellä") as? NSParagraphStyle)?.textBlocks.count
        let inner = (attribute(.paragraphStyle, of: "Sisäkkäinen lainaus") as? NSParagraphStyle)?.textBlocks.count
        XCTAssertEqual(outer, 1)
        XCTAssertEqual(inner, 2)
        // Lists: markers, nesting deeper, numbers from the start, task boxes.
        XCTAssertTrue(s.contains("•\tyksi"))
        XCTAssertTrue(s.contains("◦\tsisäkkäinen"))
        XCTAssertTrue(s.contains("3.\tkolmas"))
        XCTAssertTrue(s.contains("☑\ttehty"))
        XCTAssertTrue(s.contains("☐\ttekemättä"))
        let top = (attribute(.paragraphStyle, of: "yksi") as? NSParagraphStyle)?.headIndent ?? 0
        let nested = (attribute(.paragraphStyle, of: "syvempi") as? NSParagraphStyle)?.headIndent ?? 0
        XCTAssertGreaterThan(nested, top)
        // A table with its alignments, and raw HTML as text.
        XCTAssertEqual((attribute(.paragraphStyle, of: "22") as? NSParagraphStyle)?.alignment, .right)
        XCTAssertTrue(s.contains("<script>alert(\"x\")</script>"))
        XCTAssertTrue(s.contains("*tähti*"))
    }

    func testPDFText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kitchen-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try TextPDFExporter.export(blocks: blocks, metadata: DocumentMetadata().resolved(setName: "Testi", textLanguage: ""), to: url)
        let text = try XCTUnwrap(PDFDocument(url: url)?.string)
        for part in ["Otsikko yksi", "Setext-otsikko", "Kuudes", "kursiivia", "yliviivattua", "koodia", "Lainaus ensimmäisellä",
                     "Sisäkkäinen lainaus", "lista lainauk", "syvempi", "sisällä", "kolmas", "tehty", "sisennetty koodilohko", "Keski", "22",
                     "Kylään", "*tähti*"] {
            XCTAssertTrue(text.contains(part), "PDF misses: \(part)")
        }
    }

    func testJoiningKeepsQuotesCodeAndSetextApart() {
        let text = """
        Kappale jatkuu
        tällä rivillä.
        > Lainaus, joka
        > jatkuu.
        Teksti taas.
        ```
        koodi   säilyy

          sisennys myös
        ```
        Otsikko
        =======
        Lisää tekstiä
        ja vielä.
        ---
        - kohta
          - sisäkkäinen kohta
        """
        let joined = LineJoining.join(text)
        XCTAssertTrue(joined.contains("Kappale jatkuu tällä rivillä.\n\n> Lainaus, joka\n> jatkuu.\n\nTeksti taas."), joined)
        XCTAssertTrue(joined.contains("```\nkoodi   säilyy\n\n  sisennys myös\n```"), joined)
        // "---" right under text underlines it (a setext heading), as it did before joining.
        XCTAssertTrue(joined.contains("Otsikko\n=======\n\nLisää tekstiä ja vielä.\n---\n\n- kohta"), joined)
        XCTAssertTrue(joined.contains("- kohta\n  - sisäkkäinen kohta"), joined)
    }

    func testSpellCheckSkipsCodeAndLinks() {
        let text = "Sana `koodi` ja https://example.com/polku sekä [linkki](https://x.fi).\n```\nkoodilohko\n```\nloppu" as NSString
        let ranges = MarkdownEditor.codeAndLinkRanges(in: text)
        func skipped(_ word: String) -> Bool {
            let r = text.range(of: word)
            return ranges.contains { NSIntersectionRange($0, r).length > 0 }
        }
        XCTAssertTrue(skipped("koodi`"))
        XCTAssertTrue(skipped("example.com"))
        XCTAssertTrue(skipped("x.fi"))
        XCTAssertTrue(skipped("koodilohko"))
        XCTAssertFalse(skipped("Sana"))
        XCTAssertFalse(skipped("linkki"))
        XCTAssertFalse(skipped("loppu"))
    }
}
