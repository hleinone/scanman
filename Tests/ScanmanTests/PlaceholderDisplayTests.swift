import XCTest
import AppKit
import SwiftUI
@testable import Scanman

@MainActor
final class PlaceholderDisplayTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ScanmanPlaceholders-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A page whose lines are at tops 0.10, 0.18, …, with the given figures.
    private func page(_ lines: [String], figures: [Figure], edited: String? = nil) -> Page {
        var p = Page(fileName: "p.png")
        p.ocrLines = lines.enumerated().map { i, text in
            let top = 0.1 + Double(i) * 0.08
            return TextLine(text: text, box: CGRect(x: 0.1, y: 1 - top - 0.03, width: 0.8, height: 0.03), confidence: 1)
        }
        p.figures = figures
        p.editedText = edited
        return p
    }

    // MARK: The text view

    private func makeView(text: String, withArea: Set<String>? = nil)
        throws -> (EditorTextView, NSWindow, () -> String) {
        var model = text
        let editor = DocumentEditor(text: Binding(get: { model }, set: { model = $0 }), language: "fi-FI",
                                    tools: DocumentEditorTools(), figuresWithArea: withArea)
        let host = NSHostingView(rootView: editor.frame(width: 500, height: 600))
        host.frame = CGRect(x: 0, y: 0, width: 500, height: 600)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        func find(_ v: NSView) -> EditorTextView? { (v as? EditorTextView) ?? v.subviews.lazy.compactMap(find).first }
        let view = try XCTUnwrap(find(host))
        window.makeFirstResponder(view)
        return (view, window, { model })
    }

    private func attribute<T>(_ key: NSAttributedString.Key, in view: NSTextView, of line: String) -> T? {
        let range = (view.string as NSString).range(of: line)
        return view.textStorage?.attribute(key, at: range.location, effectiveRange: nil) as? T
    }

    func testSourceIsMonospacedPlainText() throws {
        let text = "# Otsikko\n![Kuva](figure:abc123)\n![Uusi](figure:new001)\nTeksti *alla*"
        let (view, _, _) = try makeView(text: text, withArea: ["abc123"])
        XCTAssertEqual(view.string, text)
        // One monospaced size everywhere: headings only bold, nothing indented or raised.
        let body: NSFont = try XCTUnwrap(attribute(.font, in: view, of: "Teksti"))
        let heading: NSFont = try XCTUnwrap(attribute(.font, in: view, of: "Otsikko"))
        XCTAssertTrue(body.isFixedPitch)
        XCTAssertTrue(heading.isFixedPitch)
        XCTAssertEqual(heading.pointSize, body.pointSize)
        XCTAssertTrue(heading.fontDescriptor.symbolicTraits.contains(.bold))
        let style: NSParagraphStyle? = attribute(.paragraphStyle, in: view, of: "![Kuva]")
        XCTAssertEqual(style?.headIndent ?? 0, 0)
        XCTAssertNil(view.textStorage?.attribute(.baselineOffset, at: 12, effectiveRange: nil))
        // A tag with an area is dimmed; one without (typed by hand) is red, with a hint.
        let missing: NSColor? = attribute(.foregroundColor, in: view, of: "![Uusi]")
        let present: NSColor? = attribute(.foregroundColor, in: view, of: "![Kuva]")
        XCTAssertEqual(missing, .systemRed)
        XCTAssertEqual(present, .secondaryLabelColor)
        let hint: String? = attribute(.toolTip, in: view, of: "![Uusi]")
        XCTAssertNotNil(hint)
        XCTAssertNil(attribute(.toolTip, in: view, of: "![Kuva]") as String?)
    }

    func testRevealAndCursor() throws {
        let text = "Otsikko\n![Kuva](figure:abc123)\nTeksti alla"
        let (view, _, _) = try makeView(text: text)
        XCTAssertTrue(view.reveal(figure: "abc123"))
        XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), "![Kuva](figure:abc123)")
        XCTAssertEqual(view.figureAtCursor, "abc123")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertNil(view.figureAtCursor)
        XCTAssertFalse(view.reveal(figure: "nope00"))
    }

    func testANewTagGoesBeforeTheCursorsLineOrAfterItsEnd() throws {
        let (view, _, _) = try makeView(text: "Eka rivi\nToka rivi")
        view.setSelectedRange(NSRange(location: 12, length: 0))
        XCTAssertEqual(view.tagInsertionLine, 1)
        view.setSelectedRange(NSRange(location: 9, length: 0))
        XCTAssertEqual(view.tagInsertionLine, 1)
        view.setSelectedRange(NSRange(location: 8, length: 0))
        XCTAssertEqual(view.tagInsertionLine, 1, "at the end of the first line: after it")
        view.setSelectedRange(NSRange(location: 18, length: 0))
        XCTAssertEqual(view.tagInsertionLine, 2)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertEqual(view.tagInsertionLine, 0)
    }
}
