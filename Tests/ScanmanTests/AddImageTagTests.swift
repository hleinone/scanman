import XCTest
import AppKit
@testable import Scanman

/// Lisää kuva: where the new tag goes in the text, and taking it out when drawing its area is
/// given up.
@MainActor
final class AddImageTagTests: XCTestCase {
    private func view(_ text: String, cursor: Int) -> EditorTextView {
        let view = EditorTextView(usingTextLayoutManager: false)
        view.string = text
        view.setSelectedRange(NSRange(location: cursor, length: 0))
        return view
    }

    private let tag = Markdown.placeholder(id: "abc123", description: "Kuva")

    func testATagGoesOnItsOwnLineAtTheCursor() {
        // Cursor at the start of a line: before it.
        let a = view("Eka.\nToka.", cursor: 5)
        XCTAssertTrue(a.insertTagLine(tag))
        XCTAssertEqual(a.string, "Eka.\n\(tag)\nToka.")
        XCTAssertEqual(a.figureAtCursor, "abc123", "the cursor is then in the tag")
        // At the end of a line with text: after it.
        let b = view("Eka.\nToka.", cursor: 4)
        XCTAssertTrue(b.insertTagLine(tag))
        XCTAssertEqual(b.string, "Eka.\n\(tag)\nToka.")
        // At the very end, without a final line break: a new last line.
        let c = view("Eka.", cursor: 4)
        XCTAssertTrue(c.insertTagLine(tag))
        XCTAssertEqual(c.string, "Eka.\n\(tag)")
        XCTAssertEqual(c.figureAtCursor, "abc123")
        // Empty text.
        let d = view("", cursor: 0)
        XCTAssertTrue(d.insertTagLine(tag))
        XCTAssertEqual(d.string, "\(tag)\n")
    }

    func testGivingUpTakesTheTagOutAgain() {
        for (text, cursor) in [("Eka.\nToka.", 5), ("Eka.", 4), ("", 0)] {
            let v = view(text, cursor: cursor)
            XCTAssertTrue(v.insertTagLine(tag))
            XCTAssertTrue(v.removeTagLine(figure: "abc123"))
            XCTAssertEqual(v.string, text)
        }
        XCTAssertFalse(view("Ei kuvaa.", cursor: 0).removeTagLine(figure: "abc123"))
    }
}
