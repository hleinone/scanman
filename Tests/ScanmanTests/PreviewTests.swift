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

final class PreviewRenderKeyTests: XCTestCase {
    private func image(_ gray: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: gray, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return ctx.makeImage()!
    }

    /// A changed image area gives its figure a new crop under the same id: the preview renders
    /// again; the same crops don't make it.
    func testANewCropForTheSameFigureRendersAgain() {
        let first = image(0.2)
        let a = MarkdownPreview.RenderKey(text: "![](figure:ab12cd)", images: ["ab12cd": first])
        XCTAssertEqual(a, MarkdownPreview.RenderKey(text: "![](figure:ab12cd)", images: ["ab12cd": first]))
        XCTAssertNotEqual(a, MarkdownPreview.RenderKey(text: "![](figure:ab12cd)", images: ["ab12cd": image(0.2)]))
        XCTAssertNotEqual(a, MarkdownPreview.RenderKey(text: "![](figure:ab12cd)", images: [:]))
        XCTAssertNotEqual(a, MarkdownPreview.RenderKey(text: "Muu", images: ["ab12cd": first]))
    }
}
