import AppKit

/// The document text as attributed text, for the Markdown preview and the PDF from the
/// document text: headings, quotes, lists, code, tables and images.
extension RichExport {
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
    static func attributed(_ blocks: [DocumentText.Block], images: [String: CGImage],
                           style: Style = Style(), sourceRanges: [NSRange]? = nil) -> NSAttributedString {
        let renderer = AttributedRenderer(images: images, style: style)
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
                    if let id = Markdown.figureID(target: target), let image = images[id] {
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
                if let id = Markdown.figureID(target: target), let image = images[id] {
                    out.append(RichExport.imageParagraph(image, name: id, style: style))
                } else if Markdown.figureID(target: target) == nil {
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
