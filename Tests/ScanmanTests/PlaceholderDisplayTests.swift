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

    // MARK: Keeping a suggestion

    func testKeepingASuggestionOnHandEditedTextInsertsItsPlaceholder() throws {
        var manifest = SetManifest(name: "Testi")
        manifest.pages = [page(["eka", "toka", "kolmas"],
                               figures: [Figure(id: "sug001", rect: CGRect(x: 0.1, y: 0.15, width: 0.5, height: 0.02), source: .vision)],
                               edited: "eka (korjattu)\ntoka\nkolmas\noma lisäys")]
        try Data().write(to: folder.appendingPathComponent("pages/p.png"))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        let id = set.pages[0].id
        set.keepFigure("sug001", page: id)
        let lines = set.page(id)!.finalText.components(separatedBy: "\n")
        // The edits are kept, and the placeholder is in, before the first line below the area.
        XCTAssertEqual(lines, ["eka (korjattu)", Markdown.placeholder(id: "sug001", description: String(localized: "Image")),
                               "toka", "kolmas", "oma lisäys"])
    }

    // MARK: The text view

    private func makeView(text: String, withArea: Set<String>? = nil, onEscape: @escaping () -> Bool = { false })
        throws -> (EditorTextView, NSWindow, () -> String) {
        var model = text
        let editor = DocumentEditor(text: Binding(get: { model }, set: { model = $0 }), language: "fi-FI",
                                    tools: DocumentEditorTools(), figuresWithArea: withArea, onEscape: onEscape)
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
        // A tag whose figure has no area is orange; one with an area is dimmed.
        let missing: NSColor? = attribute(.foregroundColor, in: view, of: "![Uusi]")
        let present: NSColor? = attribute(.foregroundColor, in: view, of: "![Kuva]")
        XCTAssertEqual(missing, .systemOrange)
        XCTAssertEqual(present, .secondaryLabelColor)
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

    func testInsertingAndRemovingATagIsUndoable() throws {
        let text = "Eka rivi\nToka rivi"
        let (view, _, model) = try makeView(text: text)
        // Cursor in the middle of the second line: the tag goes on its own line before it.
        view.setSelectedRange(NSRange(location: 12, length: 0))
        view.insertImageTag(id: "new001", description: "Kuva")
        XCTAssertEqual(model(), "Eka rivi\n![Kuva](figure:new001)\nToka rivi")
        XCTAssertEqual(view.figureAtCursor, "new001")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, text)
        view.undoManager?.redo()
        XCTAssertEqual(view.string, "Eka rivi\n![Kuva](figure:new001)\nToka rivi")
        XCTAssertTrue(view.removeImageTag(id: "new001"))
        XCTAssertEqual(model(), text)
        // At the end of a line: after it; at the end of the text, on a new last line.
        view.setSelectedRange(NSRange(location: 8, length: 0))
        view.insertImageTag(id: "new003", description: "Kuva")
        XCTAssertEqual(view.string, "Eka rivi\n![Kuva](figure:new003)\nToka rivi")
        XCTAssertTrue(view.removeImageTag(id: "new003"))
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        view.insertImageTag(id: "new002", description: "Kuva")
        XCTAssertEqual(view.string, text + "\n![Kuva](figure:new002)")
        XCTAssertTrue(view.removeImageTag(id: "new002"))
        XCTAssertEqual(view.string, text)
    }

    func testEscapeGoesToTheEditor() throws {
        var escapes = 0
        let (view, _, _) = try makeView(text: "teksti", onEscape: { escapes += 1; return true })
        view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(escapes, 1)
    }
}
