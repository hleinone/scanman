import XCTest
@testable import Scanman

final class MarkdownTests: XCTestCase {
    func testLineKinds() {
        XCTAssertEqual(Markdown.headingLevel("# Otsikko"), 1)
        XCTAssertEqual(Markdown.headingLevel("### Alaotsikko"), 3)
        XCTAssertNil(Markdown.headingLevel("#hashtag"))
        XCTAssertNil(Markdown.headingLevel("Ei otsikko"))
        XCTAssertEqual(Markdown.headingText("## Kirje  "), "Kirje")
        XCTAssertTrue(Markdown.isListItem("- omenat"))
        XCTAssertTrue(Markdown.isListItem("+ päärynät"))
        XCTAssertTrue(Markdown.isListItem("2) toinen"))
        XCTAssertFalse(Markdown.isListItem("-2 astetta"))
        XCTAssertEqual(Markdown.image(inLine: " ![Valokuva talosta](figure:ab12) ")?.description, "Valokuva talosta")
        XCTAssertEqual(Markdown.figureID(inLine: "![Leima](figure:ab12)"), "ab12")
        XCTAssertNil(Markdown.figureID(inLine: "![Kuva](images/p1-fig1.jpg)"))
        XCTAssertNil(Markdown.image(inLine: "Teksti ![kuva](figure:1) keskellä"))
        XCTAssertEqual(Markdown.placeholder(id: "x1", description: "Kartta [vanha]"), "![Kartta [vanha)](figure:x1)")
        XCTAssertEqual(Markdown.figureID(inLine: Markdown.placeholder(id: "x1", description: "a]b")), "x1")
    }

    func testJoinLinesKeepsHeadingsListsAndImagesApart() {
        let text = """
        # Eilan kesä
        Eila Koskisen pitkä ja vaihe-
        rikas kalastajaura sai jatkoa
        päättyi syksyllä.
        ![Valokuva Eilasta](figure:1)
        Hän pyöräili Lahteen
        ja sieltä Turkuun.
        - ensimmäinen kohta
        - toinen kohta
        """
        let joined = LineJoining.join(text)
        XCTAssertEqual(joined, """
        # Eilan kesä

        Eila Koskisen pitkä ja vaiherikas kalastajaura sai jatkoa keväällä.

        ![Valokuva Eilasta](figure:1)

        Hän pyöräili Lahteen ja sieltä Hollolaan.

        - ensimmäinen kohta
        - toinen kohta
        """)
    }

    func testHyphenJoinAcrossPagesStillWorks() {
        let text = "Hän matkusti Tampereen kaut-\n" + DocumentText.markerLine(page: 2) + "\nta Turkuun.\n![Leima](figure:2)"
        let joined = LineJoining.join(text)
        XCTAssertTrue(joined.hasPrefix("Hän matkusti Tampereen kautta Turkuun."), joined)
        XCTAssertTrue(joined.contains(DocumentText.markerLine(page: 2)))
        XCTAssertTrue(joined.hasSuffix("\n\n![Leima](figure:2)"), joined)
    }

    func testStructuredTranscription() throws {
        let reply = ##"{"transcription": "# Kirje\nHyvä Matti,\n![Valokuva](figure:1)\n", "figures": [{"number": 1, "description": "Valokuva", "x": 0.1, "y": 0.5, "width": 0.4, "height": 0.3}, {"number": 2, "description": "liian pieni", "x": 0.9, "y": 0.9, "width": 0.001, "height": 0.2}, {"number": 3, "description": "yli reunan", "x": 0.8, "y": 0.9, "width": 0.5, "height": 0.5}]}"##
        let body = try JSONSerialization.data(withJSONObject: [
            "stop_reason": "end_turn",
            "content": [["type": "text", "text": reply]],
        ])
        let result = try ClaudeTranscriber.parseTranscription(body, statusCode: 200)
        XCTAssertEqual(result.text, "# Kirje\nHyvä Matti,\n![Valokuva](figure:1)")
        XCTAssertEqual(result.figures.map(\.number), [1, 3])
        let first = result.figures[0].rect
        for (a, b) in [(first.minX, 0.1), (first.minY, 0.5), (first.width, 0.4), (first.height, 0.3)] {
            XCTAssertEqual(a, b, accuracy: 1e-9)
        }
        // Clamped to the page.
        XCTAssertEqual(result.figures[1].rect.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(result.figures[1].rect.maxY, 1, accuracy: 1e-9)
        // The text-only reading still works for callers that want just the text.
        XCTAssertEqual(try ClaudeTranscriber.parseResponse(body, statusCode: 200), result.text)
    }
}
