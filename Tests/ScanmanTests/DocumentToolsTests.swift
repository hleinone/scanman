import XCTest
import AppKit
import SwiftUI
@testable import Scanman

/// Unknown-word finding and Replace All around page markers in the document text.
final class DocumentToolsTests: XCTestCase {
    /// A stub spell checker: words in `unknown` are misspelled.
    private func checker(_ text: String, unknown: Set<String>) -> (Int) -> NSRange {
        let string = text as NSString
        return { location in
            var found = NSRange(location: NSNotFound, length: 0)
            string.enumerateSubstrings(in: NSRange(location: location, length: string.length - location),
                                       options: .byWords) { word, range, _, stop in
                if let word, unknown.contains(word) { found = range; stop.pointee = true }
            }
            return found
        }
    }

    func testFindsUnknownWordsOutsideMarkerLines() {
        let text = "Tämä on vrihe.\n" + DocumentText.markerLine(page: 2) + " vrihe\nToinen vrihe ja kirjoittaa"
        let markers = DocumentEditor.markerLineRanges(in: text as NSString)
        let ranges = UnknownWords.ranges(length: (text as NSString).length, excluding: markers,
                                         next: checker(text, unknown: ["vrihe"]))
        // The one on the marker line doesn't count.
        XCTAssertEqual(ranges.count, 2)
        XCTAssertEqual(ranges.map { (text as NSString).substring(with: $0) }, ["vrihe", "vrihe"])
        XCTAssertTrue(ranges.allSatisfy { r in !markers.contains { NSIntersectionRange($0, r).length > 0 } })
    }

    func testNoUnknownWords() {
        let text = "Kaikki sanat ovat oikein"
        XCTAssertEqual(UnknownWords.ranges(length: (text as NSString).length, excluding: [],
                                           next: checker(text, unknown: [])), [])
    }

    func testNextUnknownWordWrapsAround() {
        let ranges = [NSRange(location: 5, length: 3), NSRange(location: 20, length: 4)]
        XCTAssertEqual(UnknownWords.next(after: 0, in: ranges), ranges[0])
        XCTAssertEqual(UnknownWords.next(after: 8, in: ranges), ranges[1])
        XCTAssertEqual(UnknownWords.next(after: 24, in: ranges), ranges[0])
        XCTAssertNil(UnknownWords.next(after: 0, in: []))
    }

    func testReplaceAllLeavesMarkerLinesAlone() {
        // "Sivu 2 alkaa\n<marker 2>\nSivu 2 jatkuu", as the editor shows it.
        let text = "Sivu 2 alkaa\n" + DocumentEditor.display(DocumentText.markerLine(page: 2)) + "\nSivu 2 jatkuu"
        let string = text as NSString
        let markers = DocumentEditor.protectedRanges(in: string)
        var twos: [NSRange] = []
        var search = NSRange(location: 0, length: string.length)
        while true {
            let r = string.range(of: "2", options: [], range: search)
            if r.location == NSNotFound { break }
            twos.append(r)
            search = NSRange(location: NSMaxRange(r), length: string.length - NSMaxRange(r))
        }
        XCTAssertEqual(twos.count, 3)
        let allowed = DocumentEditor.allowedReplacements(twos, Array(repeating: "Z", count: 3), markers: markers)
        XCTAssertEqual(allowed.map(\.range), [twos[0], twos[2]])
        XCTAssertEqual(allowed.map(\.string), ["Z", "Z"])
        // Typing at the start of a marker line is a change touching it.
        XCTAssertTrue(DocumentEditor.touches(NSRange(location: markers[0].content.location, length: 0), markers))
        XCTAssertFalse(DocumentEditor.touches(NSRange(location: 0, length: 4), markers))
    }

    func testUnknownWordSummary() {
        XCTAssertEqual(DocumentTextView.unknownSummary(0), String(localized: "No unknown words"))
        XCTAssertEqual(DocumentTextView.unknownSummary(1), String(localized: "1 unknown word"))
        XCTAssertEqual(DocumentTextView.unknownSummary(12), String(localized: "\(12) unknown words"))
    }

    /// The find bar highlights matches from the text view's rects for them. With TextKit 2
    /// only text near the visible part is laid out, so most matches in a long document had no
    /// rects and weren't highlighted; the editor uses TextKit 1 with contiguous layout.
    @MainActor func testEveryFindMatchInALongDocumentHasRects() throws {
        let paragraph = "Koskinen pyöräili Lahteen ja sieltä Hollolaan.\n"
        let text = (1...12).map { DocumentText.markerLine(page: $0) + "\n" + String(repeating: paragraph, count: 15) }
            .joined(separator: "\n")
        let tools = DocumentEditorTools()
        var model = text
        let host = NSHostingView(rootView: DocumentEditor(text: Binding(get: { model }, set: { model = $0 }),
                                                          language: "fi-FI", tools: tools)
            .frame(width: 500, height: 300))
        host.frame = CGRect(x: 0, y: 0, width: 500, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))

        func textView(in view: NSView) -> NSTextView? {
            (view as? NSTextView) ?? view.subviews.lazy.compactMap(textView(in:)).first
        }
        let view = try XCTUnwrap(textView(in: host))
        XCTAssertNil(view.textLayoutManager, "TextKit 2 leaves far-off find matches without rects")
        XCTAssertEqual(view.layoutManager?.allowsNonContiguousLayout, false)

        // NSTextFinderClient's rectsForCharacterRange:, which Swift doesn't expose on NSTextView.
        typealias RectsFunction = @convention(c) (AnyObject, Selector, NSRange) -> NSArray?
        let selector = NSSelectorFromString("rectsForCharacterRange:")
        let method = try XCTUnwrap(class_getInstanceMethod(NSTextView.self, selector))
        let rects = unsafeBitCast(method_getImplementation(method), to: RectsFunction.self)

        let string = view.string as NSString
        var search = NSRange(location: 0, length: string.length)
        var matches = 0
        while true {
            let match = string.range(of: "Koskinen", options: [], range: search)
            if match.location == NSNotFound { break }
            matches += 1
            XCTAssertGreaterThan(rects(view, selector, match)?.count ?? 0, 0, "match at \(match.location)")
            search = NSRange(location: NSMaxRange(match), length: string.length - NSMaxRange(match))
        }
        XCTAssertEqual(matches, 12 * 15)
    }
}

@MainActor
final class AreaSelectedOnScanTests: XCTestCase {
    /// Under the preview, an area selected on the scan is marked there and the hidden editor
    /// isn't touched; while the editor shows, the editor goes to the tag instead.
    func testUnderThePreviewTheSelectionGoesToThePreview() throws {
        let tools = DocumentEditorTools()
        let view = EditorTextView(usingTextLayoutManager: false)
        view.string = "Teksti\n![Kuva](figure:abc123)\nLoppu"
        tools.attach(view, language: "fi-FI")
        var selected: [String?] = []

        tools.isHidden = true
        tools.areaSelectedOnScan("abc123") { selected.append($0) }
        tools.areaSelectedOnScan(nil) { selected.append($0) }
        XCTAssertEqual(selected, ["abc123", nil])
        XCTAssertEqual(view.selectedRange(), NSRange(location: view.string.utf16.count, length: 0), "hidden editor untouched")

        tools.isHidden = false
        tools.areaSelectedOnScan("abc123") { selected.append($0) }
        XCTAssertEqual(selected.count, 2, "the editor's own selection reports it")
        XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), "![Kuva](figure:abc123)")
    }
}
