import XCTest
import AppKit
@testable import Scanman

/// Typing restyles only the edited lines, and they look just as after styling all of it.
@MainActor
final class RestyleTests: XCTestCase {
    private let text = "# Otsikko\n\nEnsimmäinen kappale, jossa on `koodia` ja [linkki](https://example.com).\n"
        + "\u{E000}— Page 2 —\n![Kuva](figure:ab12cd)\nToinen kappale.\n\n## Väliotsikko\nLoppu."

    private func editor() -> (NSTextView, MarkdownEditor.Coordinator) {
        let editor = MarkdownEditor(text: .constant(""), language: "fi", tools: EditorTools(), figuresWithArea: [])
        let coordinator = MarkdownEditor.Coordinator(editor)
        let scroll = MarkdownEditor.textKit1ScrollView()
        let view = scroll.documentView as! NSTextView
        view.delegate = coordinator
        view.textStorage?.delegate = coordinator
        return (view, coordinator)
    }

    /// The text's fonts and colours, character by character.
    private func styles(_ view: NSTextView) -> [String] {
        let storage = view.textStorage!
        return (0..<storage.length).map { i in
            let a = storage.attributes(at: i, effectiveRange: nil)
            return "\((a[.font] as? NSFont)?.fontName ?? "-") \((a[.font] as? NSFont)?.pointSize ?? 0) \(String(describing: a[.foregroundColor]))"
        }
    }

    func testTypingStylesTheLineAsStylingEverythingWould() {
        for (typed, at) in [("x", "kappale,"), ("# ", "Toinen"), ("\n", "Loppu"), ("`b`", "Toinen")] {
            let (view, coordinator) = editor()
            view.string = text
            coordinator.restyle(view)
            let location = (view.string as NSString).range(of: at).location
            view.setSelectedRange(NSRange(location: location, length: 0))
            view.insertText(typed, replacementRange: view.selectedRange())
            let restyled = try! XCTUnwrap(coordinator.lastRestyled)
            if !typed.contains("`") {
                XCTAssertLessThan(restyled.length, (view.string as NSString).length / 2, "only the edited lines")
            }
            let (fresh, freshCoordinator) = editor()
            fresh.string = view.string
            freshCoordinator.restyle(fresh)
            XCTAssertEqual(styles(view), styles(fresh), "typing \(typed.debugDescription)")
            XCTAssertEqual(coordinator.unchecked.sorted { $0.location < $1.location },
                           freshCoordinator.unchecked.sorted { $0.location < $1.location }, "typing \(typed.debugDescription)")
        }
    }

    func testOnlyTheEditedLinesUnlessCodeMayChange() {
        let s = "Eka rivi.\nToka rivi.\nKolmas." as NSString
        XCTAssertEqual(MarkdownEditor.restyleRange(forEdit: NSRange(location: 12, length: 1), in: s),
                       s.lineRange(for: NSRange(location: 12, length: 0)))
        XCTAssertNil(MarkdownEditor.restyleRange(forEdit: NSRange(location: 0, length: 1), in: "a\n```\nkoodia\n```" as NSString))
        XCTAssertNil(MarkdownEditor.restyleRange(forEdit: NSRange(location: 0, length: 1), in: "\n    koodia" as NSString))
    }
}
