import XCTest
@testable import Scanman

final class DraftTests: XCTestCase {
    private func page(ocr: String, edited: String? = nil) -> Page {
        var p = Page(fileName: "a.png")
        p.ocrLines = ocr.split(separator: "\n").map { TextLine(text: String($0), box: .zero, confidence: 1) }
        p.editedText = edited
        return p
    }

    func testDraftEqualToRecognizedTextStoresNothing() {
        let p = page(ocr: "Hyvä Matti\nkiitos")
        XCTAssertNil(p.editedText(forDraft: "Hyvä Matti\nkiitos"))
        XCTAssertEqual(p.editedText(forDraft: "Hyvä Matti,\nkiitos"), "Hyvä Matti,\nkiitos")
    }

    func testUntouchedDraftFollowsNewText() {
        XCTAssertEqual(Draft.updated("", keptTextChangedFrom: "", to: "OCR text"), "OCR text")
        XCTAssertEqual(Draft.updated("old OCR", keptTextChangedFrom: "old OCR", to: "new OCR"), "new OCR")
    }

    func testTypedDraftIsKeptWhenTextChanges() {
        XCTAssertEqual(Draft.updated("my typing", keptTextChangedFrom: "", to: "OCR text"), "my typing")
        XCTAssertEqual(Draft.updated("my fix", keptTextChangedFrom: "OCR", to: "AI-assisted OCR"), "my fix")
    }
}
