import XCTest
import AppKit
import SwiftUI
@testable import Scanman

@MainActor
private final class SwitchModel: ObservableObject {
    @Published var preview = false
    var top: TextPlaces.SourcePoint?
    var text: String
    init(text: String) { self.text = text }
}

private struct SwitchHarness: View {
    @ObservedObject var model: SwitchModel
    let tools: EditorTools

    var body: some View {
        ZStack {
            MarkdownEditor(text: Binding(get: { model.text }, set: { model.text = $0 }), language: "fi-FI", tools: tools,
                           onScroll: { top, _, _ in model.top = top }, isActive: !model.preview)
                .opacity(model.preview ? 0 : 1)
            if model.preview {
                MarkdownPreview(text: model.text, startAt: model.top, onScroll: { top, _, _ in model.top = top })
            }
        }
        .onChange(of: model.preview) { _, preview in
            if !preview, let top = model.top { tools.scroll(to: top) }
        }
        .frame(width: 500, height: 300)
    }
}

/// Switching between Markdown and Preview keeps the place: the view switched to opens
/// showing the text the other one showed at its top.
@MainActor
final class PreviewPlaceTests: XCTestCase {
    func testSwitchingKeepsThePlaceBothWays() throws {
        let paragraph = "Aino matkusti Tampereelle ja sieltä Turkuun.\n\n"
        let text = (1...12).map { page in
            "## Otsikko \(page)\n\n" + DocumentText.markerLine(page: page) + "\n\n"
                + (1...10).map { "Kappale \($0). " + paragraph }.joined()
        }.joined(separator: "\n")
        let tools = EditorTools()
        let model = SwitchModel(text: text)
        let host = NSHostingView(rootView: SwitchHarness(model: model, tools: tools))
        host.frame = CGRect(x: 0, y: 0, width: 500, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.4)) }
        func textViews(in view: NSView) -> [NSTextView] {
            ((view as? NSTextView).map { [$0] } ?? []) + view.subviews.flatMap(textViews(in:))
        }
        settle()
        let editor = try XCTUnwrap(textViews(in: host).first)
        let source = text as NSString

        // Markdown → Preview: the preview opens at a paragraph's start the editor shows at its top.
        tools.scroll(to: .init(line: 200, column: 0))
        settle()
        XCTAssertEqual(model.top?.line, 200)
        model.preview = true
        settle()
        let preview = try XCTUnwrap(textViews(in: host).first { $0 !== editor })
        XCTAssertGreaterThan(preview.enclosingScrollView!.contentView.bounds.minY, 1000, "not back at the top")
        XCTAssertEqual(model.top?.line, 200)

        // Preview → Markdown: scrolled elsewhere in the preview, the editor follows there.
        let target = source.range(of: "## Otsikko 9").location
        let offset = TextPlaces.previewOffset(forSource: target, spans: TextPlaces.spans(in: preview.textStorage!))
        preview.scrollToTop(character: offset)
        settle()
        let previewTop = try XCTUnwrap(model.top)
        XCTAssertEqual(previewTop, TextPlaces.point(at: target, in: source))
        model.preview = false
        settle()
        XCTAssertEqual(TextPlaces.point(at: editor.topVisibleCharacter, in: editor.string as NSString), previewTop)
    }
}
