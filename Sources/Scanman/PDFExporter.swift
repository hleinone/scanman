import AppKit
import CoreGraphics
import CoreText

/// Writes a document set as one searchable PDF: each page shows the scan, with the
/// recognized text laid over it invisibly so it can be searched and copied.
enum PDFExporter {
    struct PageInput {
        var imageURL: URL
        var lines: [TextLine]
        var editedText: String?
    }

    enum ExportError: LocalizedError {
        case cannotCreate(URL)
        case noPages

        var errorDescription: String? {
            switch self {
            case .cannotCreate(let url): return String(localized: "Couldn't create \(url.lastPathComponent).")
            case .noPages: return String(localized: "The set has no pages to export.")
            }
        }
    }

    static func export(pages: [PageInput], title: String, to url: URL, jpegQuality: CGFloat = 0.8) throws {
        guard !pages.isEmpty else { throw ExportError.noPages }
        let info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "Scanman"]
        guard let ctx = CGContext(url as CFURL, mediaBox: nil, info as CFDictionary) else {
            throw ExportError.cannotCreate(url)
        }
        for page in pages {
            let full = try ImageFiles.load(page.imageURL)
            // Re-encode as JPEG so the PDF embeds compact image data.
            let image: CGImage
            if let data = ImageFiles.jpegData(full, quality: jpegQuality),
               let provider = CGDataProvider(data: data as CFData),
               let jpeg = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
                image = jpeg
            } else {
                image = full
            }
            var box = CGRect(origin: .zero, size: pageSize(for: full, dpi: ImageFiles.dpi(of: page.imageURL)))
            ctx.beginPage(mediaBox: &box)
            ctx.interpolationQuality = .high
            ctx.draw(image, in: box)
            if let edited = page.editedText {
                drawInvisible(lines: layout(edited, in: box), in: box, ctx: ctx)
            } else {
                drawInvisible(lines: page.lines, in: box, ctx: ctx)
            }
            ctx.endPage()
        }
        ctx.closePDF()
    }

    /// Plain-text version of the set, with a marker before each page.
    static func plainText(pages: [PageInput]) -> String {
        pages.enumerated().map { index, page in
            let text = page.editedText ?? page.lines.map(\.text).joined(separator: "\n")
            return String(localized: "--- Page \(index + 1) ---") + "\n\(text)"
        }.joined(separator: "\n\n") + "\n"
    }

    /// Page size in points. Uses the scan's DPI when present; otherwise fits an A4 height.
    static func pageSize(for image: CGImage, dpi: CGFloat?) -> CGSize {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        if let dpi, dpi >= 100 {
            return CGSize(width: w * 72 / dpi, height: h * 72 / dpi)
        }
        let scale = 842 / max(w, h)
        return CGSize(width: w * scale, height: h * scale)
    }

    /// For hand-corrected text there are no positions, so spread the lines down the page.
    private static func layout(_ text: String, in box: CGRect) -> [TextLine] {
        let rows = text.components(separatedBy: .newlines)
        guard !rows.isEmpty else { return [] }
        let lineHeight = min(1.0 / CGFloat(rows.count), 0.03)
        return rows.enumerated().compactMap { i, row in
            guard !row.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let y = 1 - 0.05 - CGFloat(i + 1) * lineHeight
            return TextLine(text: row, box: CGRect(x: 0.06, y: max(0, y), width: 0.88, height: lineHeight * 0.8), confidence: 1)
        }
    }

    private static func drawInvisible(lines: [TextLine], in box: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.setTextDrawingMode(.invisible)
        for line in lines where !line.text.isEmpty {
            let r = CGRect(
                x: box.minX + line.box.minX * box.width,
                y: box.minY + line.box.minY * box.height,
                width: line.box.width * box.width,
                height: line.box.height * box.height
            )
            guard r.width > 1, r.height > 1 else { continue }
            let font = CTFontCreateWithName("Helvetica" as CFString, r.height * 0.85, nil)
            let attributed = NSAttributedString(string: line.text, attributes: [.font: font])
            let ctLine = CTLineCreateWithAttributedString(attributed)
            let width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: r.minX, y: r.minY + r.height * 0.15)
            // Stretch the text to the width of the line on the scan so selection lines up.
            if width > 0 { ctx.scaleBy(x: r.width / width, y: 1) }
            ctx.textPosition = .zero
            CTLineDraw(ctLine, ctx)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }
}
