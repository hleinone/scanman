import AppKit
import CoreText

/// Writes a set's text, without the scans, as a typeset A4 PDF.
enum TextPDFExporter {
    struct Options {
        var markPageBreaks = true
        var joinAcrossPages = true
    }

    /// A piece of the document.
    enum Block: Equatable {
        /// A paragraph; "\n" inside it is a line break kept from the page text.
        case paragraph(String)
        /// Marker where source page `number` (1-based) starts.
        case pageMarker(Int)
    }

    // MARK: Composing (pure)

    /// Paragraphs of a page's text: split at blank lines.
    static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .split(whereSeparator: \.isEmpty)
            .map { $0.joined(separator: "\n") }
    }

    /// The document's blocks. With `joinAcrossPages`, a paragraph that runs over to the next
    /// page (no sentence end, next page starts lowercase) is merged, removing a hyphen the
    /// same way Join Lines does; the page marker then goes after the merged paragraph.
    static func compose(pages: [String], options: Options,
                        prefersHyphen: (String, String) -> Bool? = { _, _ in nil }) -> [Block] {
        var blocks: [Block] = []
        var pendingMarker: Int?
        for (index, text) in pages.enumerated() {
            var paras = paragraphs(of: text)
            let number = index + 1
            if index > 0, options.markPageBreaks { pendingMarker = number }

            if options.joinAcrossPages, let first = paras.first,
               case .paragraph(let previous)? = blocks.last,
               continues(previous, into: first) {
                blocks[blocks.count - 1] = .paragraph(join(previous, first, prefersHyphen: prefersHyphen))
                paras.removeFirst()
            }
            if let marker = pendingMarker {
                blocks.append(.pageMarker(marker))
                pendingMarker = nil
            }
            blocks += paras.map(Block.paragraph)
        }
        return blocks
    }

    /// True when `previous` doesn't end a sentence and `next` starts in lowercase.
    static func continues(_ previous: String, into next: String) -> Bool {
        guard let last = previous.last, let first = next.first else { return false }
        return !Reflow.sentenceEnds.contains(last) && first.isLowercase
    }

    static func join(_ previous: String, _ next: String, prefersHyphen: (String, String) -> Bool?) -> String {
        let lastLine = previous.components(separatedBy: "\n").last ?? previous
        let firstLine = next.components(separatedBy: "\n").first ?? next
        if let (joint, hyphen) = Reflow.hyphenJoint(lastLine, firstLine, id: 0, prefersHyphen: prefersHyphen) {
            switch joint {
            case .hyphen where hyphen?.removeHyphen ?? true:
                return String(previous.dropLast()) + next
            default:
                let base = Reflow.hyphenMarks.contains(previous.last!) ? String(previous.dropLast()) + "-" : previous
                return base + next
            }
        }
        return previous + " " + next
    }

    // MARK: Typesetting

    /// Typesets the blocks (from `compose`) into an A4 PDF. Safe to run off the main thread.
    static func export(blocks: [Block], title: String, to url: URL) throws {
        let text = attributed(title: title, blocks: blocks)

        var mediaBox = CGRect(x: 0, y: 0, width: 595.28, height: 841.89) // A4
        let margin: CGFloat = 56.69 // 20 mm
        let footer: CGFloat = 20
        let frameRect = mediaBox.insetBy(dx: margin, dy: margin)
            .offsetBy(dx: 0, dy: footer / 2).insetBy(dx: 0, dy: footer / 2)

        let info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "Scanman"]
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, info as CFDictionary) else {
            throw PDFExporter.ExportError.cannotCreate(url)
        }
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        var position = 0
        var pageNumber = 1
        repeat {
            ctx.beginPDFPage(nil)
            ctx.textMatrix = .identity
            let path = CGPath(rect: frameRect, transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: position, length: 0), path, nil)
            CTFrameDraw(frame, ctx)
            let visible = CTFrameGetVisibleStringRange(frame)
            drawPageNumber(pageNumber, in: mediaBox, margin: margin, ctx: ctx)
            ctx.endPDFPage()
            // Stop if nothing more fits (shouldn't happen, but avoids an endless loop).
            if visible.length == 0 { break }
            position += visible.length
            pageNumber += 1
        } while position < text.length
        ctx.closePDF()
    }

    /// CoreText reads text colour as a CGColor under its own key.
    private static let textColor = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    static func bodyFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size)
        if let serif = base.fontDescriptor.withDesign(.serif), let font = NSFont(descriptor: serif, size: size) {
            return font
        }
        return NSFont(name: "Times New Roman", size: size) ?? base
    }

    private static func attributed(title: String, blocks: [Block]) -> NSAttributedString {
        let out = NSMutableAttributedString()

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.paragraphSpacing = 18
        out.append(NSAttributedString(string: title + "\n", attributes: [
            .font: NSFontManager.shared.convert(bodyFont(size: 18), toHaveTrait: .boldFontMask),
            .paragraphStyle: titleStyle,
            textColor: NSColor.black.cgColor,
        ]))

        let body = NSMutableParagraphStyle()
        body.lineHeightMultiple = 1.3
        body.paragraphSpacing = 9
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 11), .paragraphStyle: body, textColor: NSColor.black.cgColor,
        ]

        let marker = NSMutableParagraphStyle()
        marker.alignment = .center
        marker.paragraphSpacingBefore = 4
        marker.paragraphSpacing = 12
        let markerAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.5), .paragraphStyle: marker, textColor: NSColor.gray.cgColor,
        ]

        for block in blocks {
            switch block {
            case .paragraph(let text):
                // Keep line breaks inside the paragraph without starting a new paragraph.
                let lines = text.replacingOccurrences(of: "\n", with: "\u{2028}")
                out.append(NSAttributedString(string: lines + "\n", attributes: bodyAttributes))
            case .pageMarker(let number):
                out.append(NSAttributedString(string: String(localized: "— Page \(number) —") + "\n", attributes: markerAttributes))
            }
        }
        return out
    }

    private static func drawPageNumber(_ number: Int, in box: CGRect, margin: CGFloat, ctx: CGContext) {
        let string = NSAttributedString(string: "\(number)", attributes: [
            .font: NSFont.systemFont(ofSize: 9), textColor: NSColor.gray.cgColor,
        ])
        let line = CTLineCreateWithAttributedString(string)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: box.midX - CGFloat(width) / 2, y: margin * 0.6)
        CTLineDraw(line, ctx)
    }
}
