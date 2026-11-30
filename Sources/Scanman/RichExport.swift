import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Exports the set's Markdown text with its images: as Markdown or HTML next to an images
/// folder, or as the text of the text-only PDF. (A Word export was tried: AppKit's .docx
/// writer leaves the images out, so there is none. Word opens the HTML with its images.) Image placeholders
/// (`![…](figure:ID)`) are resolved to crops of the full-resolution scans here, and only here.
enum RichExport {
    /// A placeholder's image: the source page (1-based), the area, the scan, and the crop's
    /// file name (`p3-fig1.jpg`, numbered per page in reading order).
    struct ResolvedFigure: Equatable {
        var page: Int
        var figure: Figure
        var imageURL: URL
        var fileName: String
    }

    static let imagesFolderName = "images"

    // MARK: Resolving placeholders

    /// The figures the blocks' image placeholders refer to, by figure id. `pages` are the
    /// set's pages in order; a page without its image file has no images to give.
    static func resolve(_ blocks: [DocumentText.Block], pages: [(figures: [Figure], imageURL: URL?)]) -> [String: ResolvedFigure] {
        var resolved: [String: ResolvedFigure] = [:]
        var perPage: [Int: Int] = [:]
        for block in blocks {
            guard case .image(_, let target) = block, target.hasPrefix(Markdown.figureScheme) else { continue }
            let id = String(target.dropFirst(Markdown.figureScheme.count))
            guard resolved[id] == nil,
                  let index = pages.firstIndex(where: { $0.figures.contains { $0.id == id } }),
                  let url = pages[index].imageURL,
                  let figure = pages[index].figures.first(where: { $0.id == id }) else { continue }
            let n = (perPage[index] ?? 0) + 1
            perPage[index] = n
            resolved[id] = ResolvedFigure(page: index + 1, figure: figure, imageURL: url, fileName: "p\(index + 1)-fig\(n).jpg")
        }
        return resolved
    }

    /// The figure id of an image block's target, if it's a placeholder.
    static func figureID(_ target: String) -> String? {
        target.hasPrefix(Markdown.figureScheme) ? String(target.dropFirst(Markdown.figureScheme.count)) : nil
    }

    // MARK: Images

    /// The area cut out of the full-resolution scan, perspective-corrected into an upright
    /// rectangle when its corners aren't a rectangle.
    static func crop(_ figure: Figure, from url: URL) throws -> CGImage {
        let image = try ImageFiles.load(url)
        guard let cropped = QuadImage.crop(image, quad: figure.quad) else { throw ImageFileError.unreadable(url) }
        return cropped
    }

    /// Crops of all resolved figures as JPEG files in `folder`, by figure id.
    @discardableResult
    static func writeCrops(_ resolved: [String: ResolvedFigure], to folder: URL) throws -> [String: CGImage] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var images: [String: CGImage] = [:]
        for (id, item) in resolved {
            let image = try crop(item.figure, from: item.imageURL)
            guard let data = ImageFiles.jpegData(image, quality: 0.9) else { throw ImageFileError.unreadable(item.imageURL) }
            try data.write(to: folder.appendingPathComponent(item.fileName))
            images[id] = image
        }
        return images
    }

    /// Crops in memory, for the Word document and the PDF.
    static func crops(_ resolved: [String: ResolvedFigure]) -> [String: CGImage] {
        resolved.compactMapValues { try? crop($0.figure, from: $0.imageURL) }
    }

    /// A copy for the PDF: at most `maxSide` pixels (about 300 dpi at the largest size shown)
    /// and backed by JPEG data, which PDF drawing embeds as JPEG. Keeps the PDF small.
    static func compactForPDF(_ image: CGImage, maxSide: Int = 1800) -> CGImage {
        var source = image
        let longest = max(image.width, image.height)
        if longest > maxSide {
            let scale = Double(maxSide) / Double(longest)
            let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                if let scaled = ctx.makeImage() { source = scaled }
            }
        }
        guard let data = ImageFiles.jpegData(source, quality: 0.85),
              let provider = CGDataProvider(data: data as CFData),
              let jpeg = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true,
                                 intent: .defaultIntent) else { return source }
        return jpeg
    }

    // MARK: Markdown

    /// The Markdown file's text: placeholders point at the crops in the images folder,
    /// unresolved ones are left out, and page markers in the blocks become HTML comments.
    static func markdown(_ blocks: [DocumentText.Block], resolved: [String: ResolvedFigure]) -> String {
        var out: [String] = []
        var previousWasListItem = false
        for block in blocks {
            var piece: String?
            switch block {
            case .paragraph(let text): piece = text
            case .heading(let level, let text): piece = String(repeating: "#", count: level) + " " + text
            case .listItem(let line): piece = line
            case .image(let description, let target):
                if let id = figureID(target) {
                    if let item = resolved[id] { piece = "![\(description)](\(imagesFolderName)/\(item.fileName))" }
                } else {
                    piece = "![\(description)](\(target))"
                }
            case .pageMarker(let number):
                piece = "<!-- " + String(localized: "— Page \(number) —") + " -->"
            case .table(let rows, let hasHeader):
                piece = TableDetection.markdown(.init(rows: rows, hasHeader: hasHeader, lineIndices: [], top: 0))
                    .joined(separator: "\n")
            }
            guard let piece else { continue }
            let isListItem: Bool
            if case .listItem = block { isListItem = true } else { isListItem = false }
            if !out.isEmpty { out.append(previousWasListItem && isListItem ? "\n" : "\n\n") }
            out.append(piece)
            previousWasListItem = isListItem
        }
        return out.joined() + "\n"
    }

    // MARK: Inline Markdown

    /// A line's inline Markdown as runs: text with bold, italic and underline (`<u>…</u>`,
    /// the one HTML element the text uses).
    static func inlineRuns(_ text: String) -> [(text: String, bold: Bool, italic: Bool, underline: Bool)] {
        var runs: [(String, Bool, Bool, Bool)] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            if let open = rest.range(of: "<u>"), let close = rest[open.upperBound...].range(of: "</u>") {
                runs += markdownRuns(String(rest[..<open.lowerBound]), underline: false)
                runs += markdownRuns(String(rest[open.upperBound..<close.lowerBound]), underline: true)
                rest = rest[close.upperBound...]
            } else {
                runs += markdownRuns(String(rest), underline: false)
                break
            }
        }
        return runs.filter { !$0.0.isEmpty }
    }

    private static func markdownRuns(_ text: String, underline: Bool) -> [(String, Bool, Bool, Bool)] {
        guard !text.isEmpty else { return [] }
        guard let parsed = try? AttributedString(
            markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return [(text, false, false, underline)]
        }
        return parsed.runs.map { run in
            let intent = run.inlinePresentationIntent ?? []
            return (String(parsed[run.range].characters), intent.contains(.stronglyEmphasized), intent.contains(.emphasized), underline)
        }
    }

    // MARK: HTML

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func inlineHTML(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            inlineRuns(line).map { run in
                var s = escape(run.text)
                if run.underline { s = "<u>\(s)</u>" }
                if run.italic { s = "<em>\(s)</em>" }
                if run.bold { s = "<strong>\(s)</strong>" }
                return s
            }.joined()
        }.joined(separator: "<br>\n")
    }

    /// A standalone web page; images point at the crops in the images folder.
    static func html(_ blocks: [DocumentText.Block], resolved: [String: ResolvedFigure], title: String, language: String) -> String {
        var body: [String] = ["<h1 class=\"title\">\(escape(title))</h1>"]
        var openList: String?
        func closeList() {
            if let tag = openList { body.append("</\(tag)>"); openList = nil }
        }
        for block in blocks {
            if case .listItem(let line) = block {
                let parts = Markdown.listParts(line)
                let tag = parts.ordered ? "ol" : "ul"
                if openList != tag { closeList(); body.append("<\(tag)>"); openList = tag }
                body.append("<li>\(inlineHTML(parts.text))</li>")
                continue
            }
            closeList()
            switch block {
            case .paragraph(let text): body.append("<p>\(inlineHTML(text))</p>")
            case .heading(let level, let text):
                let l = min(level + 1, 6) // the set's name is the h1
                body.append("<h\(l)>\(inlineHTML(text))</h\(l)>")
            case .image(let description, let target):
                let src: String?
                if let id = figureID(target) { src = resolved[id].map { "\(imagesFolderName)/\($0.fileName)" } } else { src = target }
                if let src { body.append("<figure><img src=\"\(escape(src))\" alt=\"\(escape(description))\"></figure>") }
            case .table(let rows, let hasHeader):
                var tableRows = rows
                body.append("<table>")
                if hasHeader, !tableRows.isEmpty {
                    body.append("<thead><tr>" + tableRows.removeFirst().map { "<th>\(inlineHTML($0))</th>" }.joined() + "</tr></thead>")
                }
                body.append("<tbody>")
                body += tableRows.map { "<tr>" + $0.map { "<td>\(inlineHTML($0))</td>" }.joined() + "</tr>" }
                body.append("</tbody></table>")
            case .pageMarker, .listItem:
                break
            }
        }
        closeList()
        let lang = String(language.prefix { $0 != "-" && $0 != "_" })
        return """
        <!DOCTYPE html>
        <html\(lang.isEmpty ? "" : " lang=\"\(escape(lang))\"")>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>
        body { font-family: Georgia, "Times New Roman", serif; line-height: 1.55; max-width: 40em; margin: 2em auto; padding: 0 1em; color: #222; }
        h1.title { font-size: 1.6em; }
        figure { margin: 1.5em 0; text-align: center; }
        img { max-width: 100%; height: auto; }
        table { border-collapse: collapse; margin: 1em 0; }
        th, td { border: 1px solid #ccc; padding: 0.25em 0.6em; text-align: left; vertical-align: top; }
        th { background: #f3f3f3; }
        </style>
        </head>
        <body>
        \(body.joined(separator: "\n"))
        </body>
        </html>

        """
    }

    // MARK: Attributed text (Word, PDF)

    struct Style {
        var bodySize: CGFloat = 11
        /// Widest and tallest an image may be, in points.
        var maxImageSize = CGSize(width: 480, height: 520)
        /// Text colour as CoreText reads it is set too, for the PDF.
        var forPDF = false
        var textColor: NSColor = .black
        /// Page markers.
        var secondaryColor: NSColor = .gray
        var tableBorder: NSColor = .lightGray
        var tableHeaderBackground = NSColor(white: 0.94, alpha: 1)

        /// For showing in the app (the Markdown preview): system colours, light and dark.
        static var screen: Style {
            var s = Style()
            s.bodySize = 13
            s.textColor = .textColor
            s.secondaryColor = .secondaryLabelColor
            s.tableBorder = .separatorColor
            s.tableHeaderBackground = .quaternaryLabelColor
            s.maxImageSize = CGSize(width: 420, height: 360)
            return s
        }
    }

    /// The text as attributed text with headings, lists and images. `images` are the crops
    /// by figure id.
    static func attributed(_ blocks: [DocumentText.Block], images: [String: CGImage], title: String,
                           style: Style = Style()) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let body = TextPDFExporter.bodyFont(size: style.bodySize)
        func font(_ base: NSFont, bold: Bool, italic: Bool) -> NSFont {
            var f = base
            if bold { f = NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
            if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
            return f
        }
        func paragraphStyle(before: CGFloat = 0, after: CGFloat = 8, indent: CGFloat = 0,
                            alignment: NSTextAlignment = .natural) -> NSParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.lineHeightMultiple = 1.25
            p.paragraphSpacingBefore = before
            p.paragraphSpacing = after
            p.alignment = alignment
            if indent > 0 {
                p.headIndent = indent
                p.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
                p.defaultTabInterval = indent
            }
            return p
        }
        func color(_ c: NSColor) -> [NSAttributedString.Key: Any] {
            var a: [NSAttributedString.Key: Any] = [.foregroundColor: c]
            if style.forPDF { a[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = c.cgColor }
            return a
        }
        func append(_ text: String, base: NSFont, paragraph: NSParagraphStyle, inline: Bool = true, textColor: NSColor? = nil) {
            let textColor = textColor ?? style.textColor
            let lines = text.components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let runs = inline ? inlineRuns(line) : [(line, false, false, false)]
                for run in runs {
                    var attributes = color(textColor)
                    attributes[.font] = font(base, bold: run.1, italic: run.2)
                    if run.3 { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                    attributes[.paragraphStyle] = paragraph
                    out.append(NSAttributedString(string: run.0, attributes: attributes))
                }
                // Line breaks inside a paragraph don't start a new one.
                let end = i == lines.count - 1 ? "\n" : "\u{2028}"
                out.append(NSAttributedString(string: end, attributes: [.font: base, .paragraphStyle: paragraph]))
            }
        }

        if !title.isEmpty {
            append(title, base: font(body.withSize(style.bodySize * 1.65), bold: true, italic: false),
                   paragraph: paragraphStyle(after: 14), inline: false)
        }
        for block in blocks {
            switch block {
            case .paragraph(let text):
                append(text, base: body, paragraph: paragraphStyle())
            case .heading(let level, let text):
                let size = style.bodySize * (level == 1 ? 1.45 : level == 2 ? 1.25 : 1.1)
                append(text, base: font(body.withSize(size), bold: true, italic: false),
                       paragraph: paragraphStyle(before: 10, after: 6))
            case .listItem(let line):
                let parts = Markdown.listParts(line)
                append(parts.marker + "\t" + parts.text, base: body, paragraph: paragraphStyle(after: 3, indent: 18))
            case .image(_, let target):
                guard let id = figureID(target), let image = images[id] else { continue }
                out.append(imageParagraph(image, name: id, style: style))
            case .table(let rows, let hasHeader):
                out.append(tableText(rows, hasHeader: hasHeader, body: body, style: style, color: color))
            case .pageMarker(let number):
                append(String(localized: "— Page \(number) —"), base: NSFont.systemFont(ofSize: style.bodySize * 0.78),
                       paragraph: paragraphStyle(before: 4, after: 10, alignment: .center), inline: false, textColor: style.secondaryColor)
            }
        }
        return out
    }

    /// A table as AppKit text-table cells (laid out by TextKit 1, so the PDF draws it).
    private static func tableText(_ rows: [[String]], hasHeader: Bool, body: NSFont, style: Style,
                                  color: (NSColor) -> [NSAttributedString.Key: Any]) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return out }
        let table = NSTextTable()
        table.numberOfColumns = columns
        table.collapsesBorders = true
        table.setContentWidth(100, type: .percentageValueType)
        let bold = NSFontManager.shared.convert(body, toHaveTrait: .boldFontMask)
        for (r, row) in rows.enumerated() {
            let header = hasHeader && r == 0
            for c in 0..<columns {
                let block = NSTextTableBlock(table: table, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
                block.setWidth(4, type: .absoluteValueType, for: .padding)
                block.setWidth(0.5, type: .absoluteValueType, for: .border)
                block.setBorderColor(style.tableBorder)
                if header { block.backgroundColor = style.tableHeaderBackground }
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [block]
                var attributes = color(style.textColor)
                attributes[.font] = header ? bold : body
                attributes[.paragraphStyle] = paragraph
                let text = c < row.count ? row[c] : ""
                for run in inlineRuns(text) where !run.text.isEmpty {
                    var a = attributes
                    a[.font] = NSFontManager.shared.convert(attributes[.font] as! NSFont,
                                                            toHaveTrait: [run.bold ? .boldFontMask : [], run.italic ? .italicFontMask : []])
                    if run.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                    out.append(NSAttributedString(string: run.text, attributes: a))
                }
                out.append(NSAttributedString(string: "\n", attributes: attributes))
            }
        }
        // Space after the table.
        let after = NSMutableParagraphStyle()
        after.paragraphSpacing = 6
        out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 4), .paragraphStyle: after]))
        return out
    }

    /// An image on its own centred line, scaled to fit, embedded as a JPEG file.
    private static func imageParagraph(_ image: CGImage, name: String, style: Style) -> NSAttributedString {
        let size = CGSize(width: image.width, height: image.height)
        let scale = min(1, style.maxImageSize.width / size.width, style.maxImageSize.height / size.height)
        let shown = CGSize(width: size.width * scale, height: size.height * scale)
        let wrapper = FileWrapper(regularFileWithContents: ImageFiles.jpegData(image, quality: 0.9) ?? Data())
        wrapper.preferredFilename = name + ".jpg"
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        attachment.image = NSImage(cgImage: image, size: shown)
        attachment.bounds = CGRect(origin: .zero, size: shown)
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        p.paragraphSpacingBefore = 6
        p.paragraphSpacing = 10
        let result = NSMutableAttributedString(attachment: attachment)
        result.append(NSAttributedString(string: "\n"))
        result.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: result.length))
        return result
    }
}
