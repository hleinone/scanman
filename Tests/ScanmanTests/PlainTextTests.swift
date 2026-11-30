import XCTest
@testable import Scanman

/// The PDF of the scans' text layer: a page's Markdown as plain text.
final class PlainTextTests: XCTestCase {
    private func plain(_ s: String) -> String { PlainText.of(markdown: s) }

    func testParagraphsKeepTheirBreaksAndLines() {
        XCTAssertEqual(plain("Eka rivi\ntoka rivi.\n\nToinen kappale."), "Eka rivi\ntoka rivi.\n\nToinen kappale.")
    }

    func testImageTagsAreDroppedAndTheirCaptionsKept() {
        XCTAssertEqual(plain("![Kuva](figure:ab12cd)\nKylän keskusta 1950-luvulla."), "Kylän keskusta 1950-luvulla.")
        XCTAssertEqual(plain("Teksti ![kuva](figure:ab12cd) jatkuu."), "Teksti jatkuu.")
    }

    func testTablesAreCellsWithoutPipesOrDelimiterRows() {
        let table = "|  |  |  |\n| --- | --- | --- |\n| Puheenjohtaja | toimitusjohtaja | Virtanen |\n|  | tilintarkastaja | Heikkinen |"
        XCTAssertEqual(plain(table), "Puheenjohtaja\ttoimitusjohtaja\tVirtanen\n\ttilintarkastaja\tHeikkinen")
        XCTAssertEqual(plain("| A | B |\n| --- | --- |\n| 1 | 2 |"), "A\tB\n1\t2")
    }

    func testHeadingsLoseTheirHashes() {
        XCTAssertEqual(plain("# Otsikko\n\n### Alaotsikko"), "Otsikko\n\nAlaotsikko")
    }

    func testEmphasisStrikethroughAndUnderlineMarksGo() {
        XCTAssertEqual(plain("**lihava**, *kursiivi*, _toinen_, ~~yliviivattu~~ ja <u>alleviivattu</u>."),
                       "lihava, kursiivi, toinen, yliviivattu ja alleviivattu.")
    }

    func testQuotesLoseTheirMarkers() {
        XCTAssertEqual(plain("> Lainaus\n> jatkuu."), "Lainaus\njatkuu.")
    }

    func testCodeLosesFencesAndBackticks() {
        XCTAssertEqual(plain("Komento `ls -l` tässä.\n\n```swift\nlet a = 1\n```"), "Komento ls -l tässä.\n\nlet a = 1")
    }

    func testLinksAreTheirText() {
        XCTAssertEqual(plain("Katso [Kansallisarkisto](https://arkisto.fi) ja <https://example.com>."),
                       "Katso Kansallisarkisto ja https://example.com.")
    }

    func testListItemsAreLines() {
        XCTAssertEqual(plain("- yksi\n- kaksi"), "• yksi\n• kaksi")
        XCTAssertEqual(plain("3. kolmas\n4. neljäs"), "3. kolmas\n4. neljäs")
    }

    func testNoPageMarkerGetsThrough() {
        let text = "Eka.\n\(DocumentText.markerLine(page: 2))\nToka."
        let result = plain(text)
        XCTAssertFalse(result.contains(DocumentText.markerPrefix))
        XCTAssertFalse(result.contains("Page"))
        XCTAssertEqual(result, "Eka.\nToka.")
    }

    func testRulesAndRawHTMLTags() {
        XCTAssertEqual(plain("Ennen\n\n---\n\nJälkeen"), "Ennen\n\nJälkeen")
        XCTAssertEqual(plain("<div>Sisältö</div>"), "Sisältö")
    }
}
