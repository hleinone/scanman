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
        for target in blocks.flatMap(\.imageTargets) {
            guard let id = figureID(target), resolved[id] == nil,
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

    /// The Markdown file's text: the document text as written, with figure placeholders
    /// pointing at the crops in the images folder (unresolved ones left out) and without the
    /// page markers. Code blocks are kept as they are.
    /// `metadata`, if given, goes first as YAML front matter.
    static func markdown(_ text: String, resolved: [String: ResolvedFigure], metadata: DocumentMetadata? = nil) -> String {
        var out: [String] = []
        var fence: String?
        // Page markers are left out: the text flows over the page boundaries.
        for line in DocumentText.removingPageMarkers(text).components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                out.append(line)
                if trimmed.hasPrefix(open) && trimmed.drop(while: { $0 == open.first }).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix { $0 == trimmed.first })
                out.append(line)
                continue
            }
            // A placeholder line whose image can't be cut out is left out.
            if let id = Markdown.figureID(inLine: line), resolved[id] == nil { continue }
            out.append(line.replacing(#/\]\(figure:(?<id>[A-Za-z0-9]+)\)/#) { match in
                let id = String(match.id)
                return resolved[id].map { "](\(imagesFolderName)/\($0.fileName))" } ?? "](figure:\(id))"
            })
        }
        // Never more than one blank line in a row (outside code, where it doesn't matter much).
        var text = out.joined(separator: "\n")
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return (metadata?.yamlFrontMatter ?? "") + text.trimmingCharacters(in: .newlines) + "\n"
    }

    // MARK: HTML

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Link targets that are safe to follow from an exported page.
    static func isSafeLink(_ destination: String) -> Bool {
        let lower = destination.lowercased().trimmingCharacters(in: .whitespaces)
        guard let colon = lower.firstIndex(of: ":"), !lower[..<colon].contains("/") else { return true } // relative
        return ["http", "https", "mailto"].contains(String(lower[..<colon]))
    }

    private static func imageSource(_ target: String, resolved: [String: ResolvedFigure]) -> String? {
        if let id = figureID(target) { return resolved[id].map { "\(imagesFolderName)/\($0.fileName)" } }
        return isSafeLink(target) ? target : nil
    }

    static func inlineHTML(_ inlines: [DocumentText.Inline], resolved: [String: ResolvedFigure]) -> String {
        inlines.map { inline -> String in
            switch inline {
            case .text(let s): return escape(s)
            case .code(let s): return "<code>\(escape(s))</code>"
            case .emphasis(let c): return "<em>\(inlineHTML(c, resolved: resolved))</em>"
            case .strong(let c): return "<strong>\(inlineHTML(c, resolved: resolved))</strong>"
            case .strikethrough(let c): return "<del>\(inlineHTML(c, resolved: resolved))</del>"
            case .underline(let c): return "<u>\(inlineHTML(c, resolved: resolved))</u>"
            case .link(let destination, let c):
                let content = inlineHTML(c, resolved: resolved)
                return isSafeLink(destination) ? "<a href=\"\(escape(destination))\">\(content)</a>" : content
            case .image(let description, let target):
                guard let src = imageSource(target, resolved: resolved) else { return "" }
                return "<img src=\"\(escape(src))\" alt=\"\(escape(description))\">"
            case .softBreak, .lineBreak: return "<br>\n"
            case .html(let raw): return escape(raw)
            }
        }.joined()
    }

    static func blocksHTML(_ blocks: [DocumentText.Block], resolved: [String: ResolvedFigure]) -> [String] {
        var body: [String] = []
        for block in blocks {
            switch block {
            case .paragraph(let inlines): body.append("<p>\(inlineHTML(inlines, resolved: resolved))</p>")
            case .heading(let level, let inlines):
                let l = min(max(level, 1), 6)
                body.append("<h\(l)>\(inlineHTML(inlines, resolved: resolved))</h\(l)>")
            case .quote(let inner):
                body.append("<blockquote>")
                body += blocksHTML(inner, resolved: resolved)
                body.append("</blockquote>")
            case .list(let list):
                let tag = list.ordered ? "ol" : "ul"
                body.append(list.ordered && list.start != 1 ? "<ol start=\"\(list.start)\">" : "<\(tag)>")
                for item in list.items {
                    var content: String
                    // A tight item: its first paragraph without <p>, unless it has more of them.
                    let paragraphs = item.blocks.filter { if case .paragraph = $0 { return true }; return false }.count
                    if paragraphs == 1, case .paragraph(let inlines)? = item.blocks.first {
                        let rest = blocksHTML(Array(item.blocks.dropFirst()), resolved: resolved)
                        content = inlineHTML(inlines, resolved: resolved) + (rest.isEmpty ? "" : "\n" + rest.joined(separator: "\n") + "\n")
                    } else {
                        content = "\n" + blocksHTML(item.blocks, resolved: resolved).joined(separator: "\n") + "\n"
                    }
                    if let checked = item.checked {
                        content = "<input type=\"checkbox\" disabled\(checked ? " checked" : "")> " + content
                        body.append("<li class=\"task\">\(content)</li>")
                    } else {
                        body.append("<li>\(content)</li>")
                    }
                }
                body.append("</\(tag)>")
            case .code(let language, let text):
                let cls = language.map { " class=\"language-\(escape($0))\"" } ?? ""
                body.append("<pre><code\(cls)>\(escape(text))</code></pre>")
            case .rule:
                body.append("<hr>")
            case .image(let description, let target):
                if let src = imageSource(target, resolved: resolved) {
                    body.append("<figure><img src=\"\(escape(src))\" alt=\"\(escape(description))\"></figure>")
                }
            case .table(let table):
                func align(_ c: Int) -> String {
                    switch table.alignments[safe: c] ?? .none {
                    case .none: ""
                    case .left: " style=\"text-align: left\""
                    case .center: " style=\"text-align: center\""
                    case .right: " style=\"text-align: right\""
                    }
                }
                body.append("<table>")
                if !table.header.isEmpty {
                    body.append("<thead><tr>" + table.header.enumerated().map { "<th\(align($0))>\(inlineHTML($1, resolved: resolved))</th>" }.joined() + "</tr></thead>")
                }
                body.append("<tbody>")
                body += table.rows.map { row in
                    "<tr>" + row.enumerated().map { "<td\(align($0))>\(inlineHTML($1, resolved: resolved))</td>" }.joined() + "</tr>"
                }
                body.append("</tbody></table>")
            case .html(let raw):
                body.append("<pre>\(escape(raw))</pre>")
            case .pageMarker:
                break
            }
        }
        return body
    }

    /// A standalone web page; images point at the crops in the images folder.
    /// `metadata`, if given, gives the page's title, language and details in its <head>.
    static func html(_ blocks: [DocumentText.Block], resolved: [String: ResolvedFigure], title: String, language: String,
                     metadata: DocumentMetadata? = nil) -> String {
        // The title is the page's title only: the document text has its own heading.
        let body = blocksHTML(blocks, resolved: resolved)
        let title = metadata?.title ?? title
        let lang = DocumentMetadata.languageCode(metadata?.language ?? language)
        let details = (metadata?.htmlMetaTags ?? []).map { $0 + "\n" }.joined()
        return """
        <!DOCTYPE html>
        <html\(lang.isEmpty ? "" : " lang=\"\(escape(lang))\"")>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        \(details)<title>\(escape(title))</title>
        <style>
        body { font-family: Georgia, "Times New Roman", serif; line-height: 1.55; max-width: 40em; margin: 2em auto; padding: 0 1em; color: #222; }
        figure { margin: 1.5em 0; text-align: center; }
        img { max-width: 100%; height: auto; }
        blockquote { margin: 1em 0; padding: 0 1em; border-left: 3px solid #ccc; color: #555; }
        pre { background: #f5f5f5; padding: 0.6em 0.8em; overflow-x: auto; }
        code { font-family: Menlo, Consolas, monospace; font-size: 0.9em; }
        li.task { list-style: none; }
        hr { border: none; border-top: 1px solid #ccc; margin: 1.5em 0; }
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

    // MARK: Attributed text (preview, PDF)

    struct Style {
        var bodySize: CGFloat = 11
        /// Widest and tallest an image may be, in points.
        var maxImageSize = CGSize(width: 480, height: 520)
        /// Text colour as CoreText reads it is set too, for the PDF.
        var forPDF = false
        var textColor: NSColor = .black
        /// Page markers and quotes.
        var secondaryColor: NSColor = .gray
        var linkColor: NSColor = NSColor(calibratedRed: 0.1, green: 0.3, blue: 0.75, alpha: 1)
        var tableBorder: NSColor = .lightGray
        var tableHeaderBackground = NSColor(white: 0.94, alpha: 1)
        var codeBackground = NSColor(white: 0.95, alpha: 1)

        /// For showing in the app (the Markdown preview): system colours, light and dark.
        static var screen: Style {
            var s = Style()
            s.bodySize = 13
            s.textColor = .textColor
            s.secondaryColor = .secondaryLabelColor
            s.linkColor = .linkColor
            s.tableBorder = .separatorColor
            s.tableHeaderBackground = .quaternaryLabelColor
            s.codeBackground = .quaternaryLabelColor.withAlphaComponent(0.12)
            s.maxImageSize = CGSize(width: 420, height: 360)
            return s
        }
    }

    /// Where a block is: how far in, inside which quotes (their bars), and how deep in lists.
    private struct Context {
        var indent: CGFloat = 0
        var textBlocks: [NSTextBlock] = []
        var listDepth = 0
        var quoted = false
    }

    /// The text as attributed text with headings, quotes, lists, code, tables and images.
    /// `images` are the crops by figure id.
    /// With `sourceRanges` (one per block), each block's text is marked with its range in the
    /// Markdown (`sourceRangeKey`), for the preview to keep its place in step with the text.
    static func attributed(_ blocks: [DocumentText.Block], images: [String: CGImage], title: String,
                           style: Style = Style(), sourceRanges: [NSRange]? = nil) -> NSAttributedString {
        let renderer = AttributedRenderer(images: images, style: style)
        if !title.isEmpty {
            renderer.paragraph([.text(title)], base: renderer.font(renderer.body.withSize(style.bodySize * 1.65), bold: true, italic: false),
                               context: Context(), after: 14)
        }
        for (index, block) in blocks.enumerated() {
            let start = renderer.out.length
            renderer.render(block, context: Context())
            if let source = sourceRanges?[safe: index], renderer.out.length > start {
                renderer.out.addAttribute(sourceRangeKey, value: NSValue(range: source),
                                          range: NSRange(location: start, length: renderer.out.length - start))
            }
        }
        return renderer.out
    }

    /// A block's range in the Markdown it was rendered from (an `NSValue` of an `NSRange`).
    static let sourceRangeKey = NSAttributedString.Key("ScanmanSourceRange")

    private final class AttributedRenderer {
        let out = NSMutableAttributedString()
        let images: [String: CGImage]
        let style: Style
        let body: NSFont
        let mono: NSFont

        init(images: [String: CGImage], style: Style) {
            self.images = images
            self.style = style
            body = TextPDFExporter.bodyFont(size: style.bodySize)
            mono = NSFont.monospacedSystemFont(ofSize: style.bodySize * 0.88, weight: .regular)
        }

        func font(_ base: NSFont, bold: Bool, italic: Bool) -> NSFont {
            var f = base
            if bold { f = NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
            if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
            return f
        }

        func color(_ c: NSColor) -> [NSAttributedString.Key: Any] {
            var a: [NSAttributedString.Key: Any] = [.foregroundColor: c]
            if style.forPDF { a[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = c.cgColor }
            return a
        }

        func paragraphStyle(_ context: Context, before: CGFloat = 0, after: CGFloat = 8, hanging: CGFloat = 0,
                            alignment: NSTextAlignment = .natural, extraBlocks: [NSTextBlock] = []) -> NSParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.lineHeightMultiple = 1.25
            p.paragraphSpacingBefore = before
            p.paragraphSpacing = after
            p.alignment = alignment
            p.firstLineHeadIndent = context.indent
            p.headIndent = context.indent + hanging
            if hanging > 0 {
                p.tabStops = [NSTextTab(textAlignment: .left, location: context.indent + hanging)]
                p.defaultTabInterval = hanging
            }
            p.textBlocks = context.textBlocks + extraBlocks
            return p
        }

        /// Inline content in `base`, with emphasis, code, links and line breaks.
        func inlineText(_ inlines: [DocumentText.Inline], base: NSFont, textColor: NSColor,
                        bold: Bool = false, italic: Bool = false, underline: Bool = false, strike: Bool = false,
                        link: URL? = nil) -> NSAttributedString {
            let result = NSMutableAttributedString()
            func attributes(_ f: NSFont, color c: NSColor) -> [NSAttributedString.Key: Any] {
                var a = color(link != nil ? style.linkColor : c)
                a[.font] = f
                if underline || link != nil { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                if strike { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if let link { a[.link] = link }
                return a
            }
            for inline in inlines {
                switch inline {
                case .text(let s), .html(let s):
                    result.append(NSAttributedString(string: s, attributes: attributes(font(base, bold: bold, italic: italic), color: textColor)))
                case .code(let s):
                    var a = attributes(NSFont.monospacedSystemFont(ofSize: base.pointSize * 0.88, weight: bold ? .bold : .regular), color: textColor)
                    a[.backgroundColor] = style.codeBackground
                    result.append(NSAttributedString(string: s, attributes: a))
                case .emphasis(let c):
                    result.append(inlineText(c, base: base, textColor: textColor, bold: bold, italic: true, underline: underline, strike: strike, link: link))
                case .strong(let c):
                    result.append(inlineText(c, base: base, textColor: textColor, bold: true, italic: italic, underline: underline, strike: strike, link: link))
                case .strikethrough(let c):
                    result.append(inlineText(c, base: base, textColor: textColor, bold: bold, italic: italic, underline: underline, strike: true, link: link))
                case .underline(let c):
                    result.append(inlineText(c, base: base, textColor: textColor, bold: bold, italic: italic, underline: true, strike: strike, link: link))
                case .link(let destination, let c):
                    let url = RichExport.isSafeLink(destination) ? URL(string: destination) : nil
                    result.append(inlineText(c, base: base, textColor: textColor, bold: bold, italic: italic, underline: underline, strike: strike, link: url ?? link))
                case .image(let description, let target):
                    if let id = RichExport.figureID(target), let image = images[id] {
                        result.append(RichExport.inlineImage(image, name: id, maxSize: CGSize(width: style.maxImageSize.width, height: base.pointSize * 6)))
                    } else {
                        result.append(NSAttributedString(string: description, attributes: attributes(font(base, bold: bold, italic: true), color: style.secondaryColor)))
                    }
                case .softBreak, .lineBreak:
                    // Line breaks inside a paragraph don't start a new one.
                    result.append(NSAttributedString(string: "\u{2028}", attributes: attributes(base, color: textColor)))
                }
            }
            return result
        }

        func paragraph(_ inlines: [DocumentText.Inline], base: NSFont, context: Context, before: CGFloat = 0, after: CGFloat = 8,
                       prefix: String? = nil, hanging: CGFloat = 0, alignment: NSTextAlignment = .natural,
                       textColor: NSColor? = nil, extraBlocks: [NSTextBlock] = []) {
            let textColor = textColor ?? (context.quoted ? style.secondaryColor : style.textColor)
            let p = paragraphStyle(context, before: before, after: after, hanging: hanging, alignment: alignment, extraBlocks: extraBlocks)
            let start = out.length
            if let prefix {
                var a = color(textColor)
                a[.font] = base
                out.append(NSAttributedString(string: prefix + "\t", attributes: a))
            }
            out.append(inlineText(inlines, base: base, textColor: textColor))
            var end = color(textColor)
            end[.font] = base
            out.append(NSAttributedString(string: "\n", attributes: end))
            out.addAttribute(.paragraphStyle, value: p, range: NSRange(location: start, length: out.length - start))
        }

        func render(_ blocks: [DocumentText.Block], context: Context, tight: Bool = false) {
            for block in blocks { render(block, context: context, tight: tight) }
        }

        func render(_ block: DocumentText.Block, context: Context, tight: Bool = false, prefix: String? = nil, hanging: CGFloat = 0) {
            let after: CGFloat = tight ? 3 : 8
            switch block {
            case .paragraph(let inlines):
                paragraph(inlines, base: body, context: context, after: after, prefix: prefix, hanging: hanging)
            case .heading(let level, let inlines):
                let scale: [CGFloat] = [1.45, 1.25, 1.1, 1.0, 0.95, 0.9]
                let size = style.bodySize * scale[min(max(level, 1), 6) - 1]
                paragraph(inlines, base: font(body.withSize(size), bold: true, italic: level >= 5), context: context,
                          before: 10, after: 6, prefix: prefix, hanging: hanging)
            case .quote(let inner):
                if let prefix { paragraph([], base: body, context: context, after: 2, prefix: prefix, hanging: hanging) }
                let bar = NSTextBlock()
                bar.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
                bar.setBorderColor(style.tableBorder, for: .minX)
                bar.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
                bar.setWidth(2, type: .absoluteValueType, for: .margin, edge: .minX)
                bar.setValue(100, type: .percentageValueType, for: .width)
                var inside = context
                inside.indent = 0
                inside.textBlocks.append(bar)
                inside.quoted = true
                // The bar's block is indented by the context's indent.
                bar.setWidth(context.indent + 2, type: .absoluteValueType, for: .margin, edge: .minX)
                render(inner, context: inside, tight: tight)
            case .list(let list):
                if let prefix { paragraph([], base: body, context: context, after: 2, prefix: prefix, hanging: hanging) }
                let bullets = ["•", "◦", "▪"]
                let hang: CGFloat = list.ordered ? 22 : 16
                for (i, item) in list.items.enumerated() {
                    var marker = list.ordered ? "\(list.start + i)." : bullets[context.listDepth % bullets.count]
                    if let checked = item.checked { marker = checked ? "☑" : "☐" }
                    var inside = context
                    inside.listDepth += 1
                    let first = item.blocks.first ?? .paragraph([])
                    render(first, context: context, tight: true, prefix: marker, hanging: hang)
                    inside.indent = context.indent + hang
                    render(Array(item.blocks.dropFirst()), context: inside, tight: true)
                }
                // Space after the list.
                if let last = out.string.last, last == "\n", out.length > 0 {
                    let range = NSRange(location: out.length - 1, length: 1)
                    if let p = out.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle,
                       let copy = p.mutableCopy() as? NSMutableParagraphStyle, context.listDepth == 0 {
                        copy.paragraphSpacing = 8
                        var effective = NSRange()
                        _ = out.attribute(.paragraphStyle, at: range.location, effectiveRange: &effective)
                        out.addAttribute(.paragraphStyle, value: copy, range: effective)
                    }
                }
            case .code(_, let text):
                if let prefix { paragraph([], base: body, context: context, after: 2, prefix: prefix, hanging: hanging) }
                let box = NSTextBlock()
                box.backgroundColor = style.codeBackground
                box.setWidth(6, type: .absoluteValueType, for: .padding)
                box.setWidth(context.indent, type: .absoluteValueType, for: .margin, edge: .minX)
                box.setValue(100, type: .percentageValueType, for: .width)
                var inside = context
                inside.indent = 0
                let p = paragraphStyle(inside, after: after, extraBlocks: [box])
                var a = color(context.quoted ? style.secondaryColor : style.textColor)
                a[.font] = mono
                a[.paragraphStyle] = p
                let shown = text.replacingOccurrences(of: "\t", with: "    ").replacingOccurrences(of: "\n", with: "\u{2028}")
                out.append(NSAttributedString(string: shown + "\n", attributes: a))
            case .rule:
                let line = NSTextBlock()
                line.setWidth(0.75, type: .absoluteValueType, for: .border, edge: .maxY)
                line.setBorderColor(style.tableBorder, for: .maxY)
                line.setWidth(context.indent, type: .absoluteValueType, for: .margin, edge: .minX)
                line.setWidth(6, type: .absoluteValueType, for: .margin, edge: .maxY)
                line.setValue(100, type: .percentageValueType, for: .width)
                var inside = context
                inside.indent = 0
                var a = color(style.textColor)
                a[.font] = NSFont.systemFont(ofSize: 4)
                a[.paragraphStyle] = paragraphStyle(inside, before: 4, after: 10, extraBlocks: [line])
                out.append(NSAttributedString(string: "\u{00A0}\n", attributes: a))
            case .image(let description, let target):
                if let id = RichExport.figureID(target), let image = images[id] {
                    out.append(RichExport.imageParagraph(image, name: id, style: style))
                } else if RichExport.figureID(target) == nil {
                    paragraph([.image(description: description, target: target)], base: body, context: context, after: after)
                }
            case .table(let table):
                out.append(tableText(table, context: context))
            case .pageMarker(let number):
                paragraph([.text(String(localized: "— Page \(number) —"))], base: NSFont.systemFont(ofSize: style.bodySize * 0.78),
                          context: Context(), before: 4, after: 10, alignment: .center, textColor: style.secondaryColor)
            case .html(let raw):
                paragraph([.code(raw)], base: body, context: context, after: after, prefix: prefix, hanging: hanging)
            }
        }

        /// A table as AppKit text-table cells (laid out by TextKit 1, so the PDF draws it).
        func tableText(_ table: DocumentText.Table, context: Context) -> NSAttributedString {
            let result = NSMutableAttributedString()
            let rows = (table.header.isEmpty ? [] : [table.header]) + table.rows
            let columns = max(rows.map(\.count).max() ?? 0, table.alignments.count)
            guard columns > 0 else { return result }
            let textTable = NSTextTable()
            textTable.numberOfColumns = columns
            textTable.collapsesBorders = true
            textTable.setContentWidth(100, type: .percentageValueType)
            textTable.setWidth(context.indent, type: .absoluteValueType, for: .margin, edge: .minX)
            let bold = NSFontManager.shared.convert(body, toHaveTrait: .boldFontMask)
            for (r, row) in rows.enumerated() {
                let header = !table.header.isEmpty && r == 0
                for c in 0..<columns {
                    let block = NSTextTableBlock(table: textTable, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
                    block.setWidth(4, type: .absoluteValueType, for: .padding)
                    block.setWidth(0.5, type: .absoluteValueType, for: .border)
                    block.setBorderColor(style.tableBorder)
                    if header { block.backgroundColor = style.tableHeaderBackground }
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.textBlocks = context.textBlocks + [block]
                    switch table.alignments[safe: c] ?? .none {
                    case .center: paragraph.alignment = .center
                    case .right: paragraph.alignment = .right
                    default: paragraph.alignment = .natural
                    }
                    let cell = NSMutableAttributedString(attributedString:
                        inlineText(c < row.count ? row[c] : [], base: header ? bold : body, textColor: style.textColor, bold: header))
                    var end = color(style.textColor)
                    end[.font] = body
                    cell.append(NSAttributedString(string: "\n", attributes: end))
                    cell.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: cell.length))
                    result.append(cell)
                }
            }
            // Space after the table.
            let after = NSMutableParagraphStyle()
            after.paragraphSpacing = 6
            after.textBlocks = context.textBlocks
            result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 4), .paragraphStyle: after]))
            return result
        }
    }

    /// An image inside a line of text, at most `maxSize`.
    static func inlineImage(_ image: CGImage, name: String, maxSize: CGSize) -> NSAttributedString {
        let size = CGSize(width: image.width, height: image.height)
        let scale = min(1, maxSize.width / size.width, maxSize.height / size.height)
        let shown = CGSize(width: size.width * scale, height: size.height * scale)
        let attachment = NSTextAttachment()
        attachment.image = NSImage(cgImage: image, size: shown)
        attachment.bounds = CGRect(origin: .zero, size: shown)
        let result = NSMutableAttributedString(attachment: attachment)
        result.addAttribute(figureIDKey, value: name, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// The figure id of an image's attachment character, for the preview to find and select it.
    static let figureIDKey = NSAttributedString.Key("ScanmanFigureID")

    /// An image on its own centred line, scaled to fit, embedded as a JPEG file.
    static func imageParagraph(_ image: CGImage, name: String, style: Style) -> NSAttributedString {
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
        result.addAttribute(figureIDKey, value: name, range: NSRange(location: 0, length: result.length))
        result.append(NSAttributedString(string: "\n"))
        result.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: result.length))
        return result
    }
}
