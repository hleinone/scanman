import XCTest
import AppKit
@testable import Scanman

final class ScrollSyncTests: XCTestCase {
    private let marker2 = DocumentText.markerLine(page: 2)
    private let marker3 = DocumentText.markerLine(page: 3)

    // MARK: Lines and columns

    func testPointAndOffsetRoundTrip() {
        let text = "Eka rivi\nToka\n\nNeljäs" as NSString
        XCTAssertEqual(TextPlaces.point(at: 0, in: text), .init(line: 0, column: 0))
        XCTAssertEqual(TextPlaces.point(at: 11, in: text), .init(line: 1, column: 2))
        XCTAssertEqual(TextPlaces.point(at: 14, in: text), .init(line: 2, column: 0))
        XCTAssertEqual(TextPlaces.point(at: text.length, in: text), .init(line: 3, column: 6))
        for offset in 0...text.length {
            XCTAssertEqual(TextPlaces.offset(of: TextPlaces.point(at: offset, in: text), in: text), offset)
        }
    }

    func testOffsetKeepsTheColumnWithinItsLine() {
        let text = "abc\nde\nfgh" as NSString
        XCTAssertEqual(TextPlaces.offset(of: .init(line: 1, column: 10), in: text), 6)
        XCTAssertEqual(TextPlaces.offset(of: .init(line: 9, column: 0), in: text), text.length)
    }

    /// The editor shows marker lines with a longer label, so the same place has another
    /// offset there; by line and column it's the same.
    func testPointIsTheSameInTheStoredAndTheEditorText() {
        let stored = "Eka sivu.\n\(marker2)\nToka sivu." as NSString
        let shown = MarkdownEditor.display(stored as String) as NSString
        XCTAssertNotEqual(stored.length, shown.length)
        let inStored = stored.range(of: "sivu.", options: .backwards).location
        let inShown = shown.range(of: "sivu.", options: .backwards).location
        XCTAssertEqual(TextPlaces.point(at: inStored, in: stored), TextPlaces.point(at: inShown, in: shown))
    }

    // MARK: Pages

    func testPageOneBeforeAnyMarker() {
        let text = "Alku.\n\(marker2)\nToinen." as NSString
        XCTAssertEqual(ScrollSync.pagePosition(at: 0, in: text), .init(page: 1, fraction: 0))
        XCTAssertEqual(ScrollSync.pagePosition(at: 3, in: text).page, 1)
        XCTAssertEqual(ScrollSync.pagePosition(at: 3, in: text).fraction, 0.5, accuracy: 0.01)
    }

    func testPageAndFractionBetweenMarkers() {
        let body = String(repeating: "x", count: 99) + "\n"
        let text = ("Eka.\n\(marker2)\n" + body + "\(marker3)\nKolmas.") as NSString
        let start = text.range(of: body).location
        XCTAssertEqual(ScrollSync.pagePosition(at: start, in: text), .init(page: 2, fraction: 0))
        let middle = ScrollSync.pagePosition(at: start + 50, in: text)
        XCTAssertEqual(middle.page, 2)
        XCTAssertEqual(middle.fraction, 0.5, accuracy: 0.001)
        // The marker line itself starts its page.
        XCTAssertEqual(ScrollSync.pagePosition(at: text.range(of: marker3).location, in: text), .init(page: 3, fraction: 0))
        XCTAssertEqual(ScrollSync.pagePosition(at: text.length, in: text), .init(page: 3, fraction: 1))
    }

    func testPagesFromTheEditorsMarkerLabels() {
        let shown = MarkdownEditor.display("Eka.\n\(marker2)\nToka.\n\(DocumentText.markerLine(page: 12))\nKahdestoista.") as NSString
        XCTAssertEqual(ScrollSync.pagePosition(at: shown.range(of: "Toka").location, in: shown).page, 2)
        XCTAssertEqual(ScrollSync.pagePosition(at: shown.range(of: "Kahdestoista").location, in: shown).page, 12)
    }

    func testScrolledToTheTopIsAlwaysPageOne() {
        // Even when the text starts with a page marker (page 1 has no text of its own).
        let text = "\(marker2)\nToka sivu.\n\(marker3)\nKolmas." as NSString
        XCTAssertEqual(ScrollSync.readingPosition(at: 0, in: text, atTop: true), .init(page: 1, fraction: 0))
        XCTAssertEqual(ScrollSync.readingPosition(at: 0, in: text, atTop: false).page, 2)
        // Text before the first marker is page 1 anyway.
        let plain = "Alku.\n\(marker2)\nToka." as NSString
        XCTAssertEqual(ScrollSync.readingPosition(at: 2, in: plain, atTop: false).page, 1)
        XCTAssertEqual(ScrollSync.readingPosition(at: 2, in: plain, atTop: true), .init(page: 1, fraction: 0))
    }

    func testCursorAfterTheTextIsSetFromOutside() {
        // Opening: at the start, wherever setting the text left it.
        XCTAssertEqual(MarkdownEditor.cursorAfterReplacingText(selection: NSRange(location: 900, length: 0), length: 900, opening: true),
                       NSRange(location: 0, length: 0))
        // Joined again: where it was, within the new text.
        XCTAssertEqual(MarkdownEditor.cursorAfterReplacingText(selection: NSRange(location: 120, length: 5), length: 900, opening: false),
                       NSRange(location: 120, length: 0))
        XCTAssertEqual(MarkdownEditor.cursorAfterReplacingText(selection: NSRange(location: 1200, length: 0), length: 900, opening: false),
                       NSRange(location: 900, length: 0))
    }

    func testScanYGoesThroughTheRecognizedLinesByCharacters() {
        // Two lines, top-down: the first (10 characters) from 0.1 to 0.2 of the page, the
        // second (30 characters) from 0.5 to 0.6. Vision boxes have their origin bottom-left.
        let lines = [
            TextLine(text: String(repeating: "a", count: 10), box: CGRect(x: 0.1, y: 0.8, width: 0.8, height: 0.1), confidence: 1),
            TextLine(text: String(repeating: "b", count: 30), box: CGRect(x: 0.1, y: 0.4, width: 0.8, height: 0.1), confidence: 1),
        ]
        XCTAssertEqual(ScrollSync.scanY(fraction: 0, lines: lines), 0.1, accuracy: 0.0001)
        XCTAssertEqual(ScrollSync.scanY(fraction: 0.25, lines: lines), 0.2, accuracy: 0.0001)
        XCTAssertEqual(ScrollSync.scanY(fraction: 0.625, lines: lines), 0.55, accuracy: 0.0001)
        XCTAssertEqual(ScrollSync.scanY(fraction: 1, lines: lines), 0.6, accuracy: 0.0001)
        // Without recognized lines, the same fraction of the page.
        XCTAssertEqual(ScrollSync.scanY(fraction: 0.3, lines: []), 0.3, accuracy: 0.0001)
    }

    func testScanYFindsTheTopTextOnTheScan() {
        func line(_ text: String, top: Double) -> TextLine {
            TextLine(text: text, box: CGRect(x: 0.1, y: 1 - top - 0.03, width: 0.8, height: 0.03), confidence: 1)
        }
        let lines = [
            line("Ensimmäinen kappale, joka on lyhyt.", top: 0.1),
            line("Sen jälkeen rannalle raken-", top: 0.4),
            line("nettiin uusi venevaja kesäksi jo.", top: 0.44),
            line("Sen jälkeen rannalle tuli muuta.", top: 0.8),
        ]
        // Found across a hyphenated line break and Markdown, whatever the fraction says: where
        // "raken-" is on its line, between that line's top and the next one's.
        XCTAssertEqual(ScrollSync.scanY(snippet: "**rakennettiin** uusi venevaja", fraction: 0.9, lines: lines),
                       0.4 + 0.04 * 18 / 23, accuracy: 0.0001)
        // On several lines: the one nearest the fraction.
        XCTAssertEqual(ScrollSync.scanY(snippet: "Sen jälkeen rannalle", fraction: 0.95, lines: lines), 0.8, accuracy: 0.0001)
        XCTAssertEqual(ScrollSync.scanY(snippet: "Sen jälkeen rannalle", fraction: 0.3, lines: lines), 0.4, accuracy: 0.0001)
        // Not on the scan: by the fraction.
        XCTAssertEqual(ScrollSync.scanY(snippet: "— Page 3 —", fraction: 0, lines: lines), 0.1, accuracy: 0.0001)
    }

    // MARK: Reading line

    func testReadingLineIsAThirdDownInTheMiddleOfALongText() {
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: 3000, contentHeight: 10000, visibleHeight: 600), 1.0 / 3, accuracy: 1e-9)
    }

    func testReadingLineReachesTheEdgesAtTheEnds() {
        let content = 10000.0, visible = 600.0, range = content - visible
        // Scrolled to the very top: the top edge; to the very end: the bottom edge.
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: 0, contentHeight: content, visibleHeight: visible), 0)
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: range, contentHeight: content, visibleHeight: visible), 1)
        // Sliding over the first and last screenful of scrolling.
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: 300, contentHeight: content, visibleHeight: visible), 1.0 / 6, accuracy: 1e-9)
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: range - 300, contentHeight: content, visibleHeight: visible), 2.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: range - 600, contentHeight: content, visibleHeight: visible), 1.0 / 3, accuracy: 1e-9)
    }

    /// The text under the reading line moves on steadily as the text scrolls, from its first
    /// line to its last: every part of the text comes under it.
    func testEveryPartOfTheTextPassesUnderTheReadingLine() {
        for content in [10000.0, 1000.0, 700.0] {
            let visible = 600.0, range = content - visible
            var last = -1.0
            for step in 0...1000 {
                let offset = range * Double(step) / 1000
                let line = ScrollSync.readingLine(scrollOffset: offset, contentHeight: content, visibleHeight: visible)
                let read = offset + line * visible
                XCTAssertGreaterThanOrEqual(read, last, "content \(content)")
                last = read
            }
            XCTAssertEqual(last, content, accuracy: 1e-6)
        }
    }

    func testReadingLineWhenTheTextFits() {
        XCTAssertEqual(ScrollSync.readingLine(scrollOffset: 0, contentHeight: 400, visibleHeight: 600), 1.0 / 3, accuracy: 1e-9)
    }

    // MARK: Markdown and preview

    func testSourcedBlocksKnowTheirLines() {
        let text = "# Otsikko\n\nEka kappale\njatkuu.\n![Kuva](figure:ab12cd)\nKuvateksti.\n\(marker2)\n- yksi\n- kaksi"
        let ns = text as NSString
        let blocks = DocumentText.sourcedBlocks(of: text, markPageBreaks: true)
        XCTAssertEqual(blocks.map(\.block), DocumentText.blocks(of: text, markPageBreaks: true))
        let sources = blocks.map { ns.substring(with: $0.source) }
        XCTAssertEqual(sources, [
            "# Otsikko",
            "Eka kappale\njatkuu.",
            "![Kuva](figure:ab12cd)",
            "Kuvateksti.",
            marker2,
            "- yksi\n- kaksi",
        ])
    }

    func testSourceOffsetMapsToItsPreviewBlockAndBack() {
        let text = "# Otsikko\n\nEka kappale.\n\n\(marker2)\n## Toinen\n\nToinen kappale, pidempi."
        let ns = text as NSString
        let blocks = DocumentText.sourcedBlocks(of: text, markPageBreaks: true)
        let preview = RichExport.attributed(blocks.map(\.block), images: [:], style: .screen,
                                            sourceRanges: blocks.map(\.source))
        let spans = TextPlaces.spans(in: preview)
        XCTAssertEqual(spans.count, blocks.count)
        let shown = preview.string as NSString

        // A block's start goes to its start in the preview, and back.
        for heading in ["Toinen\n", "Eka kappale."] {
            let source = ns.range(of: heading.hasPrefix("Toinen") ? "## Toinen" : heading).location
            let previewOffset = TextPlaces.previewOffset(forSource: source, spans: spans)
            XCTAssertEqual(previewOffset, shown.range(of: heading).location, heading)
            XCTAssertEqual(TextPlaces.sourceOffset(forPreview: previewOffset, spans: spans), source, heading)
        }
        // A blank line between blocks goes to the start of the next block.
        let blank = ns.range(of: "\n\nToinen kappale").location + 1
        XCTAssertEqual(TextPlaces.previewOffset(forSource: blank, spans: spans), shown.range(of: "Toinen kappale").location)
        // Within a paragraph, as far in as in the Markdown.
        let inside = ns.range(of: "pidempi").location
        let mapped = TextPlaces.previewOffset(forSource: inside, spans: spans)
        XCTAssertEqual(shown.substring(with: NSRange(location: mapped, length: 7)), "pidempi")
        // The page marker's block in the preview comes back to page 2.
        let markerInPreview = shown.range(of: "2 —").location
        XCTAssertNotEqual(markerInPreview, NSNotFound)
        let back = TextPlaces.sourceOffset(forPreview: markerInPreview, spans: spans)
        XCTAssertEqual(ScrollSync.pagePosition(at: back, in: ns).page, 2)
    }

    func testNoSourceRangesWithoutAskingForThem() {
        let blocks = DocumentText.blocks(of: "# A\n\nB.", markPageBreaks: true)
        let text = RichExport.attributed(blocks, images: [:], style: .screen)
        XCTAssertTrue(TextPlaces.spans(in: text).isEmpty)
        XCTAssertEqual(TextPlaces.previewOffset(forSource: 3, spans: []), 0)
        XCTAssertEqual(TextPlaces.sourceOffset(forPreview: 3, spans: []), 0)
    }
}

final class PreviewFigureTests: XCTestCase {
    private func image() -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        return ctx.makeImage()!
    }

    /// The preview knows where each figure's image is, to highlight it and to know which was
    /// clicked; never as the raw tag.
    func testFigureImagesAreFoundInThePreview() {
        let text = "Teksti.\n\n![Kuva](figure:ab12cd)\nKuvateksti.\n\n![Toinen](figure:cd34ef)"
        let blocks = DocumentText.blocks(of: text, markPageBreaks: true)
        let preview = RichExport.attributed(blocks, images: ["ab12cd": image(), "cd34ef": image()], style: .screen)
        let ranges = MarkdownPreview.figureRanges(in: preview)
        XCTAssertEqual(Set(ranges.keys), ["ab12cd", "cd34ef"])
        for range in ranges.values {
            XCTAssertNotNil(preview.attribute(.attachment, at: range.location, effectiveRange: nil))
        }
        XCTAssertLessThan(ranges["ab12cd"]!.location, ranges["cd34ef"]!.location)
        XCTAssertFalse(preview.string.contains("figure:"))
        XCTAssertFalse(preview.string.contains("!["))
    }

    func testRevealingAnImageScrollsNoMoreThanNeeded() {
        let visible = CGRect(x: 0, y: 1000, width: 500, height: 600)
        // Already whole on screen: no scrolling.
        XCTAssertNil(MarkdownPreview.offsetRevealing(CGRect(x: 0, y: 1100, width: 300, height: 200), visible: visible))
        // Cut off at the bottom: just enough to show its bottom (with a margin).
        XCTAssertEqual(MarkdownPreview.offsetRevealing(CGRect(x: 0, y: 1500, width: 300, height: 200), visible: visible), 1112)
        // Cut off at the top, or below: its top comes to the top.
        XCTAssertEqual(MarkdownPreview.offsetRevealing(CGRect(x: 0, y: 950, width: 300, height: 200), visible: visible), 938)
        // Taller than the view: from its top.
        XCTAssertEqual(MarkdownPreview.offsetRevealing(CGRect(x: 0, y: 1300, width: 300, height: 900), visible: visible), 1288)
    }
}
