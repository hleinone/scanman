import XCTest
@testable import Scanman

@MainActor
final class SetLanguageTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testOldManifestWithoutLanguageMeansFinnish() throws {
        let old = #"{"version":1,"name":"Kirjeet","createdAt":"2026-11-01T10:00:00Z","pages":[]}"#
        try Data(old.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        XCTAssertEqual(set.textLanguage, "fi-FI")
        XCTAssertEqual(set.name, "Kirjeet")
    }

    func testLanguageIsSavedWithTheSet() throws {
        let set = try DocumentSet.open(folder: folder)
        try set.setTextLanguage("sv-SE")
        XCTAssertEqual(try DocumentSet.open(folder: folder).textLanguage, "sv-SE")
        let json = try String(contentsOf: folder.appendingPathComponent(DocumentSet.manifestName), encoding: .utf8)
        XCTAssertTrue(json.contains(#""ocrLanguage" : "sv-SE""#), "saved under the original key, so older versions still read it")
        try set.setTextLanguage("")
        XCTAssertEqual(try DocumentSet.open(folder: folder).textLanguage, "", "detect automatically is kept, not replaced by the default")
    }

    func testKeyTestRequestIsMinimal() throws {
        let request = try ClaudeAPI.makeTestRequest(apiKey: "test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["max_tokens"] as? Int, 16)
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["content"] as? String, "ping")
    }
}
