import XCTest
@testable import Scanman

/// Parsing and request-building only. Nothing here touches the network.
final class ClaudeTranscriberTests: XCTestCase {
    private func json(_ object: Any) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    private func message(stop: String = "end_turn", content: [[String: Any]]) -> Data {
        json(["type": "message", "role": "assistant", "model": "claude-opus-5-5",
              "stop_reason": stop, "content": content])
    }

    func testExtractsTextBetweenTags() throws {
        let data = message(content: [["type": "text", "text": "Here it is:\n<transcription>\nHyvä Matti,\nkiitos kirjeestä.\n</transcription>\n"]])
        XCTAssertEqual(try ClaudeTranscriber.parseResponse(data, statusCode: 200), "Hyvä Matti,\nkiitos kirjeestä.")
    }

    func testUsesWholeTextWithoutTags() throws {
        let data = message(content: [["type": "text", "text": "  Päiväkirja 1952  \n"]])
        XCTAssertEqual(try ClaudeTranscriber.parseResponse(data, statusCode: 200), "Päiväkirja 1952")
    }

    func testJoinsTextBlocksAndSkipsOthers() throws {
        let data = message(content: [
            ["type": "thinking", "thinking": "", "signature": "abc"],
            ["type": "fallback", "from": ["model": "claude-opus-5-5"], "to": ["model": "claude-opus-5"]],
            ["type": "text", "text": "<transcription>Ensimmäinen rivi\n"],
            ["type": "text", "text": "toinen rivi [?]</transcription>"],
        ])
        XCTAssertEqual(try ClaudeTranscriber.parseResponse(data, statusCode: 200), "Ensimmäinen rivi\ntoinen rivi [?]")
    }

    func testRefusalThrowsBeforeReadingContent() {
        let data = message(stop: "refusal", content: [["type": "text", "text": "<transcription>partial"]])
        XCTAssertThrowsError(try ClaudeTranscriber.parseResponse(data, statusCode: 200)) {
            XCTAssertEqual($0 as? ClaudeTranscriber.TranscriptionError, .refused)
        }
    }

    func testMaxTokensThrows() {
        let data = message(stop: "max_tokens", content: [["type": "text", "text": "<transcription>very long"]])
        XCTAssertThrowsError(try ClaudeTranscriber.parseResponse(data, statusCode: 200)) {
            XCTAssertEqual($0 as? ClaudeTranscriber.TranscriptionError, .tooLong)
        }
    }

    func testHTTPErrorsCarryAPIMessage() {
        func error(_ status: Int, _ message: String) -> ClaudeTranscriber.TranscriptionError? {
            let body = json(["type": "error", "error": ["type": "x", "message": message]])
            do { _ = try ClaudeTranscriber.parseResponse(body, statusCode: status); return nil }
            catch { return error as? ClaudeTranscriber.TranscriptionError }
        }
        XCTAssertEqual(error(401, "invalid x-api-key"), .invalidKey("invalid x-api-key"))
        XCTAssertEqual(error(429, "slow down"), .rateLimited("slow down"))
        XCTAssertEqual(error(529, "Overloaded"), .busy("Overloaded"))
        XCTAssertEqual(error(500, "oops"), .busy("oops"))
        XCTAssertEqual(error(400, "bad field"), .api(status: 400, message: "bad field"))
    }

    func testRequestShape() throws {
        let request = try ClaudeTranscriber.makeRequest(imageJPEG: Data([1, 2, 3]), draft: "luonnos", language: "fi-FI", apiKey: "test-key")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 180)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")

        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertEqual((body["output_config"] as? [String: Any])?["effort"] as? String, "high")
        // Structured output: the Markdown text and the figures' boxes.
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["required"] as? [String], ["transcription", "figures"])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        // Emphasis in the same syntax the app renders: **bold**, *italic*, <u>underline</u>.
        let system = try XCTUnwrap(body["system"] as? String)
        XCTAssertTrue(system.contains("**bold**") && system.contains("*italic*") && system.contains("<u>text</u>"))
        for forbidden in ["thinking", "temperature", "tool_choice"] { XCTAssertNil(body[forbidden], forbidden) }
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        let content = try XCTUnwrap(messages[0]["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["image", "text"])
        XCTAssertEqual((content[0]["source"] as? [String: Any])?["data"] as? String, "AQID")
        let text = try XCTUnwrap(content[1]["text"] as? String)
        XCTAssertTrue(text.hasPrefix("Language: Finnish"), text)
        XCTAssertTrue(text.contains("<ocr_draft>\nluonnos\n</ocr_draft>"), text)
    }

    func testOldManifestPageDecodesWithoutAIText() throws {
        let page = try JSONDecoder().decode(Page.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","fileName":"a.png","addedAt":0,"imageVersion":0}"#.utf8))
        XCTAssertNil(page.aiText)
    }
}
