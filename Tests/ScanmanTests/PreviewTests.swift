import XCTest
import AppKit
@testable import Scanman

final class PreviewTests: XCTestCase {
    func testPageListSnippetHidesMarkdownSyntax() {
        let text = "# Otsikko\n![Kuva](figure:ab12cd)\nKuvateksti **lihava**.\n|  |  |\n| --- | --- |\n| Puheenjohtaja | Koskinen |"
        XCTAssertEqual(Markdown.plainSnippet(text), "Otsikko Kuvateksti lihava. Puheenjohtaja Koskinen")
    }

    func testScreenStyleRendersWithoutATitleAndInSystemColours() {
        let blocks = DocumentText.blocks(of: "# Otsikko\nTeksti.\n|  |  |\n| --- | --- |\n| a | b |", markPageBreaks: true)
        let text = RichExport.attributed(blocks, images: [:], title: "", style: .screen)
        XCTAssertTrue(text.string.hasPrefix("Otsikko\n"), text.string)
        XCTAssertEqual(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, NSColor.textColor)
        // The table's cells are there as text-table blocks.
        var cells = 0
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let style = value as? NSParagraphStyle, !style.textBlocks.isEmpty { cells += 1 }
        }
        XCTAssertGreaterThanOrEqual(cells, 2)
    }
}
