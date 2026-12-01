import XCTest
import SwiftUI
import AppKit
@testable import Scanman

/// Ehdota tekoälyllä, with a stand-in for the network: nothing is sent anywhere. All texts
/// are made up.
final class DetailsSuggesterTests: XCTestCase {
    /// A made-up document: a dateline and a byline at the top, a name and a date that are
    /// only its subject in the middle, a signature at the end.
    private func document(paragraphs: Int = 40) -> String {
        let body = (0..<paragraphs).map { i in
            i == paragraphs / 2
                ? "Kokouksessa muisteltiin, kuinka Eero Esimerkki perusti kerhon 3.4.1921 ja johti sitä pitkään."
                : "Kappale \(i): kyläkoulun arjesta, oppilaista ja juhlista kerrotaan tässä keksityssä tekstissä melko pitkästi."
        }
        return "Kylänmäki 5.12.1980\n\n# Kyläkoulun vuosikertomus\n\nKirjoittanut Maija Malli\n\n"
            + body.joined(separator: "\n\n")
            + "\n\n![Kuva koulusta](figure:ab12cd)\n\(DocumentText.markerLine(page: 2))\n\nTerveisin\nMaija Malli"
    }

    private func reply(_ object: [String: Any], status: Int = 200, stop: String = "end_turn") -> (Data, URLResponse) {
        let json = String(data: try! JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
        let body: [String: Any] = ["content": [["type": "text", "text": json]], "stop_reason": stop]
        return (try! JSONSerialization.data(withJSONObject: body),
                HTTPURLResponse(url: ClaudeAPI.endpoint, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func claim(_ value: String?, _ evidence: String?, _ basis: String) -> Any {
        ["value": value.map { $0 as Any } ?? NSNull(), "evidence": evidence.map { $0 as Any } ?? NSNull(), "basis": basis]
    }

    private func answer(author: Any? = nil, date: Any? = nil) -> [String: Any] {
        ["description": "Kyläkoulun vuosikertomus.", "keywords": ["koulu", " kylä ", ""],
         "author": author ?? claim(nil, nil, "none"), "date": date ?? claim(nil, nil, "none")]
    }

    private func suggest(_ answer: [String: Any], document: String? = nil,
                         setLanguage: String = "fi-FI") async throws -> (DetailsSuggester.Result, URLRequest) {
        var sent: URLRequest?
        let result = try await DetailsSuggester.suggest(documentText: document ?? self.document(), language: "fi",
                                                        setLanguage: setLanguage, apiKey: "test-key") { request in
            sent = request
            return self.reply(answer)
        }
        return (result, try XCTUnwrap(sent))
    }

    func testTheRequest() async throws {
        let (result, request) = try await suggest(answer())
        XCTAssertEqual(result.suggestion.description, "Kyläkoulun vuosikertomus.")
        XCTAssertEqual(result.suggestion.keywords, ["koulu", "kylä"])
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        // The model always thinks, and its thinking counts towards max_tokens.
        XCTAssertEqual(body["max_tokens"] as? Int, 16000)
        XCTAssertEqual((body["output_config"] as? [String: Any])?["effort"] as? String, "low")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["required"] as? [String], ["description", "keywords", "author", "date"])
        let author = try XCTUnwrap((schema["properties"] as? [String: Any])?["author"] as? [String: Any])
        XCTAssertEqual(author["required"] as? [String], ["value", "evidence", "basis"])
        let basis = try XCTUnwrap((author["properties"] as? [String: Any])?["basis"] as? [String: Any])
        XCTAssertEqual(basis["enum"] as? [String], ["byline", "signature", "letterhead", "dateline", "title_page", "none"])
        let user = try XCTUnwrap(((body["messages"] as? [[String: Any]])?.first)?["content"] as? String)
        XCTAssertTrue(user.contains("in Finnish"))
        XCTAssertFalse(user.contains("figure:"))
        XCTAssertFalse(user.contains(DocumentText.markerPrefix))
        let system = try XCTUnwrap(body["system"] as? String)
        XCTAssertTrue(system.contains("only if the document itself states its own author"))
        XCTAssertTrue(system.contains("When unsure, return null"))
        // No source: it isn't in the document.
        XCTAssertNil((schema["properties"] as? [String: Any])?["source"])
    }

    func testABylineAuthorIsAccepted() async throws {
        let (result, _) = try await suggest(answer(author: claim("Maija Malli", "Kirjoittanut Maija Malli", "byline")))
        XCTAssertEqual(result.suggestion.author, "Maija Malli")
        XCTAssertTrue(result.autoFill.contains(.author))
        let (filled, leftover) = DocumentMetadata().filling(with: result)
        XCTAssertEqual(filled.author, "Maija Malli")
        XCTAssertNil(leftover)
    }

    /// The model returns null for a name only in the body; a made-up one whose quote isn't in
    /// the text, or whose value isn't in its quote, is dropped.
    func testANameOnlyInTheBodyOrMadeUpIsIgnored() async throws {
        let (none, _) = try await suggest(answer(author: claim(nil, nil, "none")))
        XCTAssertNil(none.suggestion.author)
        let (invented, _) = try await suggest(answer(author: claim("Pekka Keksitty", "Kirjoittanut Pekka Keksitty", "byline")))
        XCTAssertNil(invented.suggestion.author)
        let (mismatched, _) = try await suggest(answer(author: claim("Pekka Keksitty", "Kirjoittanut Maija Malli", "byline")))
        XCTAssertNil(mismatched.suggestion.author)
        let (noBasis, _) = try await suggest(answer(author: claim("Maija Malli", "Kirjoittanut Maija Malli", "none")))
        XCTAssertNil(noBasis.suggestion.author)
        XCTAssertTrue(DocumentMetadata().filling(with: invented).0.author.isEmpty)
    }

    func testADatelineDateAtTheTopIsAccepted() async throws {
        let (day, _) = try await suggest(answer(date: claim("5.12.1980", "Kylänmäki 5.12.1980", "dateline")))
        XCTAssertEqual(day.suggestion.date, "1980-12-05")
        XCTAssertTrue(day.autoFill.contains(.date))
        XCTAssertEqual(DocumentMetadata().filling(with: day).0.documentDate.finnish, "5.12.1980")
        // Month or year precision, as the document states it.
        let month = document().replacingOccurrences(of: "Kylänmäki 5.12.1980", with: "Kylänmäki 12/1980")
        let (m, _) = try await suggest(answer(date: claim("12/1980", "Kylänmäki 12/1980", "dateline")), document: month)
        XCTAssertEqual(m.suggestion.date, "1980-12")
        let year = document().replacingOccurrences(of: "Kylänmäki 5.12.1980", with: "Kylänmäki 1980")
        let (y, _) = try await suggest(answer(date: claim("1980", "Kylänmäki 1980", "dateline")), document: year)
        XCTAssertEqual(y.suggestion.date, "1980")
        // Not a date the app can read: dropped.
        let (text, _) = try await suggest(answer(date: claim("Kylänmäki", "Kylänmäki 5.12.1980", "dateline")))
        XCTAssertNil(text.suggestion.date)
    }

    /// A date (or a name) stated only in the middle of a long document isn't filled by itself:
    /// it's shown, to accept or dismiss.
    func testADateInTheBodyIsntFilledByItself() async throws {
        let quote = "Eero Esimerkki perusti kerhon 3.4.1921"
        let (result, _) = try await suggest(answer(author: claim("Eero Esimerkki", quote, "byline"),
                                                   date: claim("3.4.1921", quote, "dateline")))
        XCTAssertEqual(result.suggestion.date, "1921-04-03")
        XCTAssertFalse(result.autoFill.contains(.date))
        XCTAssertFalse(result.autoFill.contains(.author))
        let (filled, leftover) = DocumentMetadata().filling(with: result)
        XCTAssertTrue(filled.date.isEmpty)
        XCTAssertTrue(filled.author.isEmpty)
        XCTAssertEqual(leftover?.date, "1921-04-03")
        XCTAssertEqual(leftover?.author, "Eero Esimerkki")
    }

    func testWrittenFieldsAreKeptAndTheSuggestionShown() async throws {
        let (result, _) = try await suggest(answer(author: claim("Maija Malli", "Kirjoittanut Maija Malli", "byline")))
        var written = DocumentMetadata()
        written.description = "Oma kuvaus."
        written.author = "Oma Tekijä"
        written.source = "Oma lähde"
        written.title = "Oma otsikko"
        let (kept, shown) = written.filling(with: result)
        XCTAssertEqual(kept.description, "Oma kuvaus.")
        XCTAssertEqual(kept.author, "Oma Tekijä")
        XCTAssertEqual(kept.keywords, "koulu, kylä", "empty keywords are filled")
        XCTAssertEqual(shown?.description, "Kyläkoulun vuosikertomus.")
        XCTAssertEqual(shown?.author, "Maija Malli")
        let accepted = kept.accepting(shown!)
        XCTAssertEqual(accepted.author, "Maija Malli")
        // The source and title are never touched.
        XCTAssertEqual(accepted.source, "Oma lähde")
        XCTAssertEqual(accepted.title, "Oma otsikko")
    }

    func testLanguageIsDetectedHere() async throws {
        let swedish = (0..<20).map { _ in "Det här är en påhittad text om en liten skola i en by, där eleverna lär sig läsa och skriva." }
            .joined(separator: "\n\n")
        XCTAssertEqual(DetailsSuggester.detectLanguage(swedish), "sv")
        XCTAssertEqual(DetailsSuggester.detectLanguage(DetailsSuggester.sourceText(document())), "fi")
        // Different from the set's language: suggested (filled when Kieli is empty).
        let (result, _) = try await suggest(answer(), document: swedish)
        XCTAssertEqual(result.suggestion.language, "sv")
        XCTAssertEqual(DocumentMetadata().filling(with: result).0.language, "sv")
        // The same as the set's: nothing.
        let (same, _) = try await suggest(answer())
        XCTAssertNil(same.suggestion.language)
        // Too short to tell: nothing.
        XCTAssertNil(DetailsSuggester.detectLanguage("ok"))
    }

    func testNearTheEdge() {
        let text = String(repeating: "a", count: 20_000)
        func range(_ at: Int) -> Range<String.Index> {
            text.index(text.startIndex, offsetBy: at)..<text.index(text.startIndex, offsetBy: at + 10)
        }
        XCTAssertTrue(DetailsSuggester.isNearEdge(range(100), of: text))
        XCTAssertTrue(DetailsSuggester.isNearEdge(range(2_900), of: text), "the first 15 %")
        XCTAssertFalse(DetailsSuggester.isNearEdge(range(10_000), of: text))
        XCTAssertTrue(DetailsSuggester.isNearEdge(range(19_000), of: text))
        let short = String(repeating: "a", count: 2_000)
        XCTAssertTrue(DetailsSuggester.isNearEdge(short.index(short.startIndex, offsetBy: 1_000)..<short.index(short.startIndex, offsetBy: 1_010), of: short))
    }

    func testErrors() async {
        for (status, expected) in [(401, "invalidKey"), (429, "rateLimited"), (400, "api")] {
            do {
                _ = try await DetailsSuggester.suggest(documentText: document(), language: "fi", setLanguage: "fi-FI", apiKey: "k") { _ in
                    let data = try! JSONSerialization.data(withJSONObject: ["error": ["message": "viesti"]])
                    return (data, HTTPURLResponse(url: ClaudeAPI.endpoint, statusCode: status, httpVersion: nil, headerFields: nil)!)
                }
                XCTFail("no error for \(status)")
            } catch {
                XCTAssertTrue(String(describing: error).hasPrefix(expected), "\(status): \(error)")
            }
        }
        XCTAssertThrowsError(try DetailsSuggester.parse(reply(["x": 1]).0, statusCode: 200))
        XCTAssertThrowsError(try DetailsSuggester.parse(reply(answer(), stop: "refusal").0, statusCode: 200)) {
            XCTAssertEqual($0 as? ClaudeAPIError, .refused(.document))
            XCTAssertEqual($0.localizedDescription, ClaudeAPIError.refused(.document).errorDescription)
            XCTAssertNotEqual($0.localizedDescription, ClaudeAPIError.refused(.page).errorDescription)
        }
        XCTAssertThrowsError(try DetailsSuggester.parse(reply(answer(), stop: "max_tokens").0, statusCode: 200)) {
            XCTAssertEqual($0 as? ClaudeAPIError, .tooLong(.document))
        }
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
        XCTAssertEqual(DetailsSuggester.sourceText("Lyhyt teksti."), "Lyhyt teksti.")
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
        // And why, when it can't.
        XCTAssertNil(MetadataEditor.suggestUnavailableReason(documentText: "Teksti.", running: false))
        XCTAssertEqual(MetadataEditor.suggestUnavailableReason(documentText: nil, running: false),
                       String(localized: "Combine the pages into a document first"))
        XCTAssertEqual(MetadataEditor.suggestUnavailableReason(documentText: "Teksti.", running: true),
                       String(localized: "Getting a suggestion…"))
    }

}

final class KeywordsFieldTests: XCTestCase {
    func testKeywordsStayOneLine() {
        XCTAssertEqual(MetadataEditor.oneLine("koulu,\nkylä,\r\nvuosi\rjuhla"), "koulu, kylä, vuosi juhla")
        XCTAssertEqual(MetadataEditor.oneLine("koulu, kylä"), "koulu, kylä")
    }
}
