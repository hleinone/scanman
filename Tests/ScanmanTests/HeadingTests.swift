import XCTest
import AppKit
import CoreText
@testable import Scanman

final class HeadingTests: XCTestCase {
    /// A line at a top (origin top-left), Vision-style box.
    private func line(_ text: String, top: CGFloat, height: CGFloat = 0.018, stroke: Double = 0.07) -> HeadingDetection.Line {
        (text, CGRect(x: 0.07, y: 1 - top - height, width: 0.75, height: height), stroke)
    }

    private var page: [HeadingDetection.Line] {
        [
            line("Kalastusseuran vuosikirja ja kokousten pöytäkirjat vuosilta 1962 - 1978 sekä", top: 0.078, stroke: 0.1),
            line("lyhyt katsaus seuran vesialueisiin ja kalaistutuksiin järvillä", top: 0.096, stroke: 0.1),
            line("Alkuvaiheet", top: 0.132, stroke: 0.16),
            line("Seuran ensimmäinen kokous pidettiin 3.6.1962 kylän seuratalolla, ja paikalle", top: 0.15),
            line("saapui kolmisenkymmentä kalastajaa lähikylistä. Pöytäkirjan laati jo silloin", top: 0.168),
            line("sihteeri, joka jatkoi tehtävässä 1970.", top: 0.186, stroke: 0.11), // short, bold-looking, ends a sentence
            line("Verkkokalastuksen säännöt herättivät väittelyä heti ensimmäisellä kaudella", top: 0.23),
            line("kun rahastonhoitaja Lehtonen", top: 0.248, stroke: 0.11), // bold-looking but inside a paragraph
            line("ehdotti, että verkkojen silmäkoko päätetään yhteisesti", top: 0.266),
        ] + (0..<8).map { i in
            line("tavallinen leipätekstin rivi numero \(i) joka jatkuu sivun leveydeltä", top: 0.284 + CGFloat(i) * 0.018)
        }
    }

    func testBoldTitleAndSubheading() {
        let headings = HeadingDetection.headings(in: page)
        XCTAssertEqual(headings, [
            .init(lines: [0, 1], level: 1),
            .init(lines: [2], level: 2),
        ])
    }

    func testLargerLineIsAHeadingEvenWithoutStrokes() {
        var lines = page.map { ($0.text, $0.box, nil as Double?) }
        lines[6] = ("Kesäjuhlat", CGRect(x: 0.07, y: 1 - 0.214 - 0.03, width: 0.2, height: 0.03), nil)
        let headings = HeadingDetection.headings(in: lines)
        XCTAssertEqual(headings, [.init(lines: [6], level: 1)])
    }

    func testAutomaticTextMarksHeadingsAndJoinsATwoLineTitle() {
        var p = Page(fileName: "p.png")
        p.ocrLines = page.map { TextLine(text: $0.text, box: $0.box, confidence: 1, stroke: $0.stroke) }
        let lines = p.recognizedText.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "# Kalastusseuran vuosikirja ja kokousten pöytäkirjat vuosilta 1962 - 1978 sekä lyhyt katsaus seuran vesialueisiin ja kalaistutuksiin järvillä")
        XCTAssertEqual(lines[1], "## Alkuvaiheet")
        XCTAssertEqual(lines[2], "Seuran ensimmäinen kokous pidettiin 3.6.1962 kylän seuratalolla, ja paikalle")
        XCTAssertEqual(lines.filter { Markdown.headingLevel($0) != nil }.count, 2)
        // Hand-edited text is left alone.
        p.editedText = "Alkuvaiheet\nteksti"
        XCTAssertEqual(p.finalText, "Alkuvaiheet\nteksti")
    }

    func testBoldTextHasThickerStrokes() throws {
        func strokeOf(bold: Bool) throws -> Double {
            let w = 900, h = 80
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let name = bold ? "Times New Roman Bold" : "Times New Roman"
            let font = CTFontCreateWithName(name as CFString, 40, nil)
            let text = NSAttributedString(string: "Kalastusseuran puheenjohtaja", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ])
            ctx.textPosition = CGPoint(x: 10, y: 20)
            CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
            let page = try XCTUnwrap(TextStyleAnalysis.Pixels(image: ctx.makeImage()!))
            return try XCTUnwrap(TextStyleAnalysis.stroke(in: CGRect(x: 0, y: 0.1, width: 1, height: 0.8), of: page))
        }
        XCTAssertGreaterThan(try strokeOf(bold: true), try strokeOf(bold: false) * HeadingDetection.boldRatio)
    }
}
