import XCTest
@testable import Scanman

/// Ehdota kuvaus ja avainsanat, with a stand-in for the network: nothing is sent anywhere.
final class DetailsSuggesterTests: XCTestCase {
    private let document = """
        # Kyläkoulun vuosikertomus

        Koulun oppilasmäärä kasvoi syksyllä, ja uusi luokkahuone otettiin käyttöön.

        ![Kuva koulusta](figure:ab12cd)
        Kuvateksti koulun pihasta.

        \(DocumentText.markerLine(page: 2))

        Kevätjuhlassa esitettiin lauluja ja runoja.
        """

    private func reply(_ json: String, status: Int = 200, stop: String = "end_turn") -> (Data, URLResponse) {
        let body: [String: Any] = ["content": [["type": "text", "text": json]], "stop_reason": stop]
        let data = try! JSONSerialization.data(withJSONObject: body)
        return (data, HTTPURLResponse(url: ClaudeTranscriber.endpoint, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func testTheRequest() async throws {
        var sent: URLRequest?
        let suggestion = try await DetailsSuggester.suggest(documentText: document, language: "fi", apiKey: "test-key") { request in
            sent = request
            return self.reply(#"{"description": "Kyläkoulun vuosikertomus.", "keywords": ["koulu", " kylä ", ""]}"#)
        }
        XCTAssertEqual(suggestion, .init(description: "Kyläkoulun vuosikertomus.", keywords: ["koulu", "kylä"]))
        let request = try XCTUnwrap(sent)
        XCTAssertEqual(request.url, ClaudeTranscriber.endpoint)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["required"] as? [String], ["description", "keywords"])
        XCTAssertEqual(((schema["properties"] as? [String: Any])?["keywords"] as? [String: Any])?["type"] as? String, "array")
        let user = try XCTUnwrap(((body["messages"] as? [[String: Any]])?.first)?["content"] as? String)
        XCTAssertTrue(user.contains("in Finnish"), user)
        XCTAssertTrue(user.contains("Koulun oppilasmäärä kasvoi"))
        // Plain text: no image tags, Markdown or page marks.
        XCTAssertFalse(user.contains("figure:"))
        XCTAssertFalse(user.contains("# "))
        XCTAssertFalse(user.contains(DocumentText.markerPrefix))
        XCTAssertTrue((body["system"] as? String)?.contains("1 to 3") == true)
    }

    func testErrors() async {
        for (status, expected) in [(401, "invalidKey"), (429, "rateLimited"), (400, "api")] {
            do {
                _ = try await DetailsSuggester.suggest(documentText: document, language: "fi", apiKey: "k") { _ in
                    let data = try! JSONSerialization.data(withJSONObject: ["error": ["message": "viesti"]])
                    return (data, HTTPURLResponse(url: ClaudeTranscriber.endpoint, statusCode: status, httpVersion: nil, headerFields: nil)!)
                }
                XCTFail("no error for \(status)")
            } catch {
                XCTAssertTrue(String(describing: error).hasPrefix(expected), "\(status): \(error)")
            }
        }
        XCTAssertThrowsError(try DetailsSuggester.parse(reply("ei JSONia").0, statusCode: 200))
        XCTAssertThrowsError(try DetailsSuggester.parse(reply("{}", stop: "refusal").0, statusCode: 200))
    }

    /// A very long text: its beginning and end, cut at paragraphs, and how much was left out.
    func testALongTextIsShortened() {
        let paragraph = "Tämä on keksitty kappale, jossa on muutama lause tekstiä täytteeksi. "
        let paragraphs = (0..<2000).map { "Kappale \($0). " + paragraph }
        let text = DetailsSuggester.sourceText(paragraphs.joined(separator: "\n\n"))
        XCTAssertLessThanOrEqual(text.count, DetailsSuggester.maxCharacters)
        XCTAssertTrue(text.hasPrefix("Kappale 0. "))
        XCTAssertTrue(text.hasSuffix("Kappale 1999. " + paragraph.trimmingCharacters(in: .whitespaces)))
        XCTAssertTrue(text.contains("characters left out"))
        // The cut is at paragraph boundaries.
        let parts = text.components(separatedBy: "\n\n")
        XCTAssertTrue(parts.allSatisfy { $0.hasPrefix("Kappale ") || $0.hasPrefix("[…") }, parts.first { !$0.hasPrefix("Kappale ") } ?? "")
        // A short text goes as it is.
        XCTAssertEqual(DetailsSuggester.sourceText("Lyhyt teksti."), "Lyhyt teksti.")
    }

    /// Empty fields are filled; written ones are kept, the suggestion shown for them.
    func testFillingAndSuggesting() {
        let s = DetailsSuggester.Suggestion(description: "Uusi kuvaus.", keywords: ["koulu", "kylä"])
        let (filled, leftover) = DocumentMetadata().filling(with: s)
        XCTAssertEqual(filled.description, "Uusi kuvaus.")
        XCTAssertEqual(filled.keywords, "koulu, kylä")
        XCTAssertNil(leftover)

        var written = DocumentMetadata()
        written.description = "Oma kuvaus."
        let (kept, shown) = written.filling(with: s)
        XCTAssertEqual(kept.description, "Oma kuvaus.")
        XCTAssertEqual(kept.keywords, "koulu, kylä", "the empty keywords are filled")
        XCTAssertEqual(shown, .init(description: "Uusi kuvaus.", keywords: []))
        XCTAssertEqual(kept.accepting(shown!).description, "Uusi kuvaus.")
        XCTAssertEqual(kept.accepting(shown!).keywords, "koulu, kylä")
    }
}

@MainActor
final class SuggestButtonTests: XCTestCase {
    /// Enabled with document text and nothing running (a missing key is told on click).
    func testWhenTheSuggestButtonWorks() {
        XCTAssertTrue(MetadataEditor.canSuggest(documentText: "Teksti.", running: false))
        XCTAssertFalse(MetadataEditor.canSuggest(documentText: "Teksti.", running: true))
        XCTAssertFalse(MetadataEditor.canSuggest(documentText: nil, running: false))
        XCTAssertFalse(MetadataEditor.canSuggest(documentText: " \n", running: false))
    }
}
