import XCTest
import AppKit
import CoreText
@testable import Scanman

final class EmphasisTests: XCTestCase {
    typealias Style = TextStyleAnalysis.WordStyle

    func testStyledTextMergesSpansAndKeepsPunctuationOutside() {
        let words = ["Tämä", "on", "tärkeä", "asia,", "ja", "tämä", "alleviivattu."]
        let b = Style(bold: true), i = Style(italic: true), u = Style(underline: true), p = Style()
        XCTAssertEqual(TextStyleAnalysis.styledText(words, [p, p, b, b, p, i, u]),
                       "Tämä on **tärkeä asia**, ja *tämä* <u>alleviivattu</u>.")
        XCTAssertNil(TextStyleAnalysis.styledText(words, Array(repeating: p, count: words.count)))
        XCTAssertEqual(TextStyleAnalysis.styledText(["sana"], [Style(bold: true, italic: true)]), "***sana***")
    }

    /// A line of text rendered into a page image; returns the page and the word boxes.
    private func render(_ words: [(String, String)], underline: Set<Int> = []) throws
        -> (TextStyleAnalysis.Pixels, [(text: String, box: CGRect)]) {
        let w = 1400, h = 120
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        var x: CGFloat = 20
        var boxes: [(String, CGRect)] = []
        for (i, (text, fontName)) in words.enumerated() {
            let font = CTFontCreateWithName(fontName as CFString, 40, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ]))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            ctx.textPosition = CGPoint(x: x, y: 40)
            CTLineDraw(line, ctx)
            if underline.contains(i) {
                ctx.setFillColor(gray: 0, alpha: 1)
                ctx.fill(CGRect(x: x, y: 33, width: width, height: 2))
            }
            // Box like Vision's: from just below the baseline to the cap height.
            boxes.append((text, CGRect(x: (x - 2) / CGFloat(w), y: 34.0 / CGFloat(h),
                                       width: (width + 4) / CGFloat(w), height: 38.0 / CGFloat(h))))
            x += width + 20
        }
        return (try XCTUnwrap(TextStyleAnalysis.Pixels(image: ctx.makeImage()!)), boxes)
    }

    func testFindsBoldItalicAndUnderlinedWords() throws {
        let regular = "Times New Roman", bold = "Times New Roman Bold", italic = "Times New Roman Italic"
        let (page, words) = try render([("tavallinen", regular), ("lihava", bold), ("teksti", regular),
                                        ("kursiivi", italic), ("muuta", regular), ("alleviivattu", regular),
                                        ("loppuu", regular), ("tähän", regular)], underline: [5])
        let strokes = words.compactMap { TextStyleAnalysis.stroke(in: $0.box, of: page) }.sorted()
        let slants = words.compactMap { TextStyleAnalysis.slant(in: $0.box, of: page) }.sorted()
        let styles = TextStyleAnalysis.wordStyles(words, page: page, typicalStroke: strokes[strokes.count / 2],
                                                  typicalSlant: slants[slants.count / 2])
        XCTAssertEqual(styles.map(\.bold), [false, true, false, false, false, false, false, false])
        XCTAssertEqual(styles.map(\.italic), [false, false, false, true, false, false, false, false])
        XCTAssertEqual(styles.map(\.underline), [false, false, false, false, false, true, false, false])
    }

    func testUnderlineRendersEverywhere() {
        XCTAssertEqual(DocumentText.blocks(of: "a <u>b</u> **c**", markPageBreaks: false),
                       [.paragraph([.text("a "), .underline([.text("b")]), .text(" "), .strong([.text("c")])])])
        let blocks = DocumentText.blocks(of: "Tämä on <u>tärkeä</u>.", markPageBreaks: false)
        XCTAssertTrue(RichExport.html(blocks, resolved: [:], metadata: DocumentMetadata().resolved(setName: "T", textLanguage: "fi")).contains("Tämä on <u>tärkeä</u>."))
        XCTAssertTrue(RichExport.markdown("Tämä on <u>tärkeä</u>.", resolved: [:]).contains("<u>tärkeä</u>"))
        let text = RichExport.attributed(blocks, images: [:])
        let range = (text.string as NSString).range(of: "tärkeä")
        XCTAssertEqual(text.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int, NSUnderlineStyle.single.rawValue)
        XCTAssertEqual(Markdown.plainSnippet("Tämä on <u>tärkeä</u> ja *kursiivi*."), "Tämä on tärkeä ja kursiivi.")
    }

    func testEmphasisOnlyWithTheSetting() {
        var page = Page(fileName: "p.png")
        page.ocrLines = (0..<4).map { i in
            TextLine(text: "rivi \(i) tärkeä", box: CGRect(x: 0.1, y: 0.8 - Double(i) * 0.05, width: 0.8, height: 0.02),
                     confidence: 1, styledText: i == 1 ? "rivi 1 **tärkeä**" : nil)
        }
        let defaults = UserDefaults.standard
        let before = defaults.object(forKey: AppSettings.detectEmphasisKey)
        defer { defaults.set(before, forKey: AppSettings.detectEmphasisKey) }
        defaults.set(false, forKey: AppSettings.detectEmphasisKey)
        XCTAssertFalse(page.recognizedText.contains("**"))
        defaults.set(true, forKey: AppSettings.detectEmphasisKey)
        XCTAssertTrue(page.recognizedText.contains("rivi 1 **tärkeä**"))
    }
}
