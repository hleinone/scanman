import AppKit
import CoreText

/// Writes a set's text, without the scans, as a typeset A4 PDF: headings, lists and the
/// image areas' crops included (via `RichExport.attributed`), laid out page by page with
/// TextKit.
enum TextPDFExporter {
    static let pageSize = CGSize(width: 595.28, height: 841.89) // A4
    static let margin: CGFloat = 56.69 // 20 mm
    static let footer: CGFloat = 20

    /// Typesets the blocks (from `DocumentText.blocks`) into an A4 PDF; `images` are the
    /// crops for the blocks' image placeholders, by figure id. `title` is only the PDF's title
    /// in its metadata: the document text has its own heading. Safe to run off the main thread.
    static func export(blocks: [DocumentText.Block], images: [String: CGImage] = [:], title: String,
                       metadata: DocumentMetadata? = nil, to url: URL) throws {
        let frame = CGRect(x: margin, y: margin, width: pageSize.width - 2 * margin,
                           height: pageSize.height - 2 * margin - footer)
        var style = RichExport.Style()
        style.forPDF = true
        style.maxImageSize = CGSize(width: frame.width, height: frame.height * 0.7)
        let text = RichExport.attributed(blocks, images: images.mapValues { RichExport.compactForPDF($0) },
                                         title: "", style: style)

        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        // One text container per page, until all the text is laid out.
        var containers: [NSTextContainer] = []
        var laidOut = 0
        repeat {
            let container = NSTextContainer(size: frame.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            containers.append(container)
            let range = layout.glyphRange(for: container)
            // Nothing fitted (shouldn't happen): stop rather than loop forever.
            if range.length == 0 && laidOut < layout.numberOfGlyphs { break }
            laidOut = NSMaxRange(range)
        } while laidOut < layout.numberOfGlyphs && containers.count < 5000

        var mediaBox = CGRect(origin: .zero, size: pageSize)
        let info: [CFString: Any] = metadata?.pdfInfo ?? [kCGPDFContextTitle: title, kCGPDFContextCreator: "Scanman"]
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, info as CFDictionary) else {
            throw PDFExporter.ExportError.cannotCreate(url)
        }
        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        for (index, container) in containers.enumerated() {
            ctx.beginPDFPage(nil)
            // TextKit draws top-down.
            ctx.saveGState()
            ctx.translateBy(x: 0, y: pageSize.height)
            ctx.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            let glyphs = layout.glyphRange(for: container)
            layout.drawBackground(forGlyphRange: glyphs, at: frame.origin)
            layout.drawGlyphs(forGlyphRange: glyphs, at: frame.origin)
            drawPageNumber(index + 1)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    static func bodyFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size)
        if let serif = base.fontDescriptor.withDesign(.serif), let font = NSFont(descriptor: serif, size: size) {
            return font
        }
        return NSFont(name: "Times New Roman", size: size) ?? base
    }

    /// Centred at the bottom, in the flipped page coordinates.
    private static func drawPageNumber(_ number: Int) {
        let string = NSAttributedString(string: "\(number)", attributes: [
            .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.gray,
        ])
        let size = string.size()
        string.draw(at: CGPoint(x: (pageSize.width - size.width) / 2, y: pageSize.height - margin * 0.6 - size.height))
    }
}
