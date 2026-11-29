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

    // MARK: Where suggestions would go

    func testSuggestionAnchors() {
        let suggestion = Figure(id: "sug001", rect: CGRect(x: 0.1, y: 0.25, width: 0.5, height: 0.02), source: .vision)
        let lines = ["eka", "toka", "kolmas", "neljäs"]
        // Automatic text: where recognizedText would put it (before "kolmas", top 0.26).
        let auto = page(lines, figures: [suggestion])
        XCTAssertEqual(DocumentSet.suggestionAnchors(for: auto, text: auto.finalText).map(\.beforeLine), [2])
        // Edited text: where keeping would insert it.
        let edited = page(lines, figures: [suggestion], edited: "eka\ntoka\nkolmas\nneljäs")
        XCTAssertEqual(DocumentSet.suggestionAnchors(for: edited, text: edited.finalText).map(\.beforeLine), [2])
        // Kept areas aren't suggestions.
        var kept = suggestion
        kept.source = .user
        XCTAssertTrue(DocumentSet.suggestionAnchors(for: page(lines, figures: [kept]), text: "").isEmpty)
    }

    // MARK: The text view

    private func makeView(text: String, ghosts: [EditorTextView.Ghost]) throws -> (EditorTextView, NSWindow, () -> [String]) {
        var model = text
        var kept: [String] = []
        let editor = DocumentEditor(text: Binding(get: { model }, set: { model = $0 }), language: "fi-FI",
                                    tools: DocumentEditorTools(), ghosts: ghosts,
                                    onKeepSuggestion: { kept.append($0) })
        let host = NSHostingView(rootView: editor.frame(width: 500, height: 600))
        host.frame = CGRect(x: 0, y: 0, width: 500, height: 600)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        func find(_ v: NSView) -> EditorTextView? { (v as? EditorTextView) ?? v.subviews.lazy.compactMap(find).first }
        return (try XCTUnwrap(find(host)), window, { kept })
    }

    func testGhostKeepButtonAndRevealAndCursor() throws {
        let text = "Otsikko\n![Kuva](figure:abc123)\nTeksti alla\nToinen rivi"
        let (view, window, kept) = try makeView(text: text, ghosts: [.init(id: "sug001", beforeLine: 3)])
        // Drawing and the room for it don't change the text.
        XCTAssertEqual(view.string, text)
        // The ghost sits above "Toinen rivi", in its own space.
        let ghost = try XCTUnwrap(view.ghostRects().first)
        XCTAssertEqual(ghost.ghost.id, "sug001")
        let button = view.keepButtonRect(in: ghost.rect)
        let p = view.convert(CGPoint(x: button.midX, y: button.midY), to: nil)
        view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                clickCount: 1, pressure: 1)!)
        XCTAssertEqual(kept(), ["sug001"])
        // Going to a placeholder selects its line; the cursor there names the figure.
        XCTAssertTrue(view.reveal(figure: "abc123"))
        XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), "![Kuva](figure:abc123)")
        XCTAssertEqual(view.figureAtCursor, "abc123")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertNil(view.figureAtCursor)
        XCTAssertFalse(view.reveal(figure: "nope00"))
    }
}
