import XCTest
import AppKit
@testable import Scanman

/// Each page's following runs from the scan's top edge to its bottom edge: scrolled to the
/// very top of the text, the scan shows the first page's top; with a page marker at the
/// reading line, its page's top; scrolled to the end, the last page's bottom.
@MainActor
final class ScanPageEdgesTests: XCTestCase {
    private let lines = [
        TextLine(text: "Otsikko sivun alussa", box: CGRect(x: 0.1, y: 0.85, width: 0.8, height: 0.03), confidence: 1),
        TextLine(text: "Kappaleen ensimmäinen rivi jatkuu tässä", box: CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.03), confidence: 1),
        TextLine(text: "Sivun viimeinen rivi päättyy tähän", box: CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.03), confidence: 1),
    ]

    private var text: String {
        let paragraph = String(repeating: "Kappaleen ensimmäinen rivi jatkuu tässä ja vielä hiukan pidempään. ", count: 12)
        return "# Otsikko sivun alussa\n\n\(paragraph)\n\nSivun viimeinen rivi päättyy tähän.\n\n"
            + DocumentText.markerLine(page: 2) + "\n\n# Toinen sivu\n\n\(paragraph)\n\nLoppu."
    }

    func testTheMarkdownsBlocks() {
        let blocks = ScrollSync.blocks(in: text as NSString)
        let starts = blocks.map { (text as NSString).substring(with: $0.source).prefix(8) }
        XCTAssertEqual(starts, ["# Otsikk", "Kappalee", "Sivun vi", "\u{E000}2\n", "# Toinen", "Kappalee", "Loppu."])
        XCTAssertEqual(ScrollSync.blocks(in: "![Kuva](figure:ab12cd)\nTeksti" as NSString).count, 2, "an image tag is a block")
    }

    func testThePageEdgesAreTheScansEdges() {
        func reading(_ passage: ScrollSync.Passage) -> ScrollSync.Reading {
            .init(position: .init(page: 1, fraction: 0), snippet: "", line: 0, passage: passage)
        }
        let first = ScrollSync.Anchor(snippet: "Otsikko sivun alussa", fraction: 0)
        XCTAssertEqual(ScrollSync.scanY(following: reading(.init(from: .pageTop, to: first, through: 0)), figures: [], lines: lines), 0)
        XCTAssertEqual(ScrollSync.scanY(following: reading(.init(from: .pageTop, to: first, through: 1)), figures: [], lines: lines),
                       0.12, accuracy: 0.0001)
        let last = ScrollSync.Anchor(snippet: "Sivun viimeinen rivi päättyy tähän", fraction: 0.95)
        XCTAssertEqual(ScrollSync.scanY(following: reading(.init(from: last, to: .pageBottom, through: 1)), figures: [], lines: lines), 1)
    }

    /// The Markdown in a text view: the passage at the reading line at the text's very top,
    /// with page 2's marker at it, and at the very end.
    func testScrolledToTheTopTheMarkerAndTheEnd() throws {
        let scroll = MarkdownEditor.textKit1ScrollView()
        scroll.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let view = try XCTUnwrap(scroll.documentView as? NSTextView)
        view.textContainerInset = NSSize(width: 10, height: 10)
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        view.string = text
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        view.sizeToFit()
        let source = view.string as NSString
        let blocks = ScrollSync.blocks(in: source)
        func scanY(atLine line: Double) -> Double? {
            view.passage(atLine: line, blocks: blocks, source: source, figure: { _ in nil }).map {
                ScrollSync.scanY(following: .init(position: .init(page: 1, fraction: 0), snippet: "", line: line, passage: $0),
                                 figures: [], lines: lines)
            }
        }
        // The very top: the reading line is the top edge.
        view.scrollToTop(character: 0)
        XCTAssertEqual(try XCTUnwrap(scanY(atLine: 0)), 0, accuracy: 0.0001)
        // Page 2's marker at the top edge: its page's top.
        let marker = source.range(of: DocumentText.markerLine(page: 2)).location
        view.scrollToTop(character: marker)
        XCTAssertEqual(try XCTUnwrap(scanY(atLine: 0)), 0, accuracy: 0.0001)
        // The very end: the reading line is the bottom edge, the page's bottom.
        let clip = scroll.contentView
        clip.setBoundsOrigin(CGPoint(x: 0, y: view.frame.height - clip.bounds.height))
        XCTAssertEqual(try XCTUnwrap(scanY(atLine: 1)), 1, accuracy: 0.0001)
    }
}
