import Foundation
import Markdown

// The document model the preview, the web page and the text-only PDF are made from, so the
// three always match. Parsed from the text with swift-markdown (cmark-gfm): CommonMark with
// GitHub's tables, strikethrough, task lists and autolinks.

extension DocumentText {
    /// A block of a document text.
    indirect enum Block: Equatable {
        case paragraph([Inline])
        /// Level 1...6, ATX (`# Title`) or setext (underlined).
        case heading(level: Int, [Inline])
        case quote([Block])
        case list(List)
        case code(language: String?, text: String)
        case rule
        case table(Table)
        /// An image on a line of its own: a figure placeholder (`figure:ID`) or another image.
        case image(description: String, target: String)
        /// Where source page `number` (1-based) starts.
        case pageMarker(Int)
        /// Raw HTML, shown as the text it is.
        case html(String)
    }

    struct List: Equatable {
        var ordered: Bool
        var start: Int = 1
        var items: [ListItem]
    }

    struct ListItem: Equatable {
        /// A task list item's box: true checked, false unchecked, nil for a plain item.
        var checked: Bool?
        var blocks: [Block]
    }

    struct Table: Equatable {
        enum Alignment: Equatable { case none, left, center, right }
        var alignments: [Alignment]
        /// The header row; empty when its cells are all empty (a table without a header).
        var header: [[Inline]]
        var rows: [[[Inline]]]
    }

    /// Inline content.
    indirect enum Inline: Equatable {
        case text(String)
        case code(String)
        case emphasis([Inline])
        case strong([Inline])
        case strikethrough([Inline])
        /// `<u>…</u>`, the one HTML element the text uses.
        case underline([Inline])
        case link(destination: String, [Inline])
        case image(description: String, target: String)
        /// A line break in the text (kept, as the lines of the paper are).
        case softBreak
        /// A hard line break (two spaces or a backslash at the end of the line).
        case lineBreak
        /// Other raw HTML, shown as the text it is.
        case html(String)
    }
}

extension DocumentText.Inline {
    /// The text without formatting.
    var plainText: String {
        switch self {
        case .text(let s), .code(let s), .html(let s): return s
        case .emphasis(let c), .strong(let c), .strikethrough(let c), .underline(let c), .link(_, let c):
            return c.map(\.plainText).joined()
        case .image(let description, _): return description
        case .softBreak, .lineBreak: return "\n"
        }
    }
}

extension Array where Element == DocumentText.Inline {
    var plainText: String { map(\.plainText).joined() }
}

extension DocumentText.Block {
    /// Every image target in the block, in reading order (placeholders included).
    var imageTargets: [String] {
        switch self {
        case .image(_, let target): return [target]
        case .paragraph(let inlines), .heading(_, let inlines): return MarkdownBlocks.imageTargets(inlines)
        case .quote(let blocks): return blocks.flatMap(\.imageTargets)
        case .list(let list): return list.items.flatMap { $0.blocks.flatMap(\.imageTargets) }
        case .table(let table): return (table.header + table.rows.flatMap { $0 }).flatMap(MarkdownBlocks.imageTargets)
        case .code, .rule, .pageMarker, .html: return []
        }
    }
}

enum MarkdownBlocks {
    typealias Block = DocumentText.Block
    typealias Inline = DocumentText.Inline

    static func parse(_ text: String) -> [Block] {
        parseWithLines(text).map(\.block)
    }

    /// The top-level blocks with the lines of `text` (0-based, inclusive) each was made from.
    /// The blocks one paragraph is split into share its lines.
    static func parseWithLines(_ text: String) -> [(block: Block, lines: ClosedRange<Int>)] {
        let (apart, origin) = setApartMapped(text)
        // Straight quotes and dashes stay as typed.
        let document = Document(parsing: apart, options: [.disableSmartOpts])
        func original(_ line: Int) -> Int { origin[min(max(line - 1, 0), origin.count - 1)] }
        var result: [(block: Block, lines: ClosedRange<Int>)] = []
        var last = 0
        for child in document.children {
            var lines = last...last
            if let range = child.range {
                let first = original(range.lowerBound.line)
                lines = first...max(first, original(range.upperBound.line))
            }
            last = lines.upperBound
            for block in block(child) { result.append((block, lines)) }
        }
        return result
    }

    /// The text's own conventions made explicit for the parser: an image placeholder on a line
    /// of its own (not indented) is a block of its own, even right under a list item or a
    /// caption, and a table starts a block of its own. Code is left as it is.
    static func setApart(_ text: String) -> String { setApartMapped(text).text }

    /// `setApart`, with each output line's line in `text` (0-based); an added blank line
    /// counts as the line it was added for.
    static func setApartMapped(_ text: String) -> (text: String, origin: [Int]) {
        var out: [String] = []
        var origin: [Int] = []
        var fence: Character?
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            defer { while origin.count < out.count { origin.append(index) } }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                out.append(line)
                if (trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")) && trimmed.first == open { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = trimmed.first
                out.append(line)
                continue
            }
            let previous = out.last?.trimmingCharacters(in: .whitespaces) ?? ""
            if line == trimmed, Markdown.isImageLine(line) {
                if !previous.isEmpty { out.append("") }
                out.append(line)
                out.append("")
            } else if line == trimmed, Markdown.isTableLine(line), !previous.isEmpty, !Markdown.isTableLine(previous) {
                out.append("")
                out.append(line)
            } else {
                out.append(line)
            }
        }
        return (out.joined(separator: "\n"), origin)
    }

    static func imageTargets(_ inlines: [Inline]) -> [String] {
        inlines.flatMap { inline -> [String] in
            switch inline {
            case .image(_, let target): return [target]
            case .emphasis(let c), .strong(let c), .strikethrough(let c), .underline(let c), .link(_, let c): return imageTargets(c)
            default: return []
            }
        }
    }

    private static func blocks(_ children: MarkupChildren) -> [Block] {
        children.flatMap(block)
    }

    private static func block(_ markup: Markup) -> [Block] {
        switch markup {
        case let p as Paragraph:
            return splittingImageLines(inlines(p.children))
        case let h as Heading:
            return [.heading(level: h.level, inlines(h.children))]
        case let q as BlockQuote:
            return [.quote(blocks(q.children))]
        case let l as UnorderedList:
            return [.list(.init(ordered: false, items: l.listItems.map(item)))]
        case let l as OrderedList:
            return [.list(.init(ordered: true, start: Int(l.startIndex), items: l.listItems.map(item)))]
        case let c as CodeBlock:
            var code = c.code
            if code.hasSuffix("\n") { code.removeLast() }
            return [.code(language: c.language.flatMap { $0.isEmpty ? nil : $0 }, text: code)]
        case is ThematicBreak:
            return [.rule]
        case let t as Table:
            return [.table(table(t))]
        case let h as HTMLBlock:
            var raw = h.rawHTML
            if raw.hasSuffix("\n") { raw.removeLast() }
            return [.html(raw)]
        default:
            return blocks(markup.children)
        }
    }

    private static func item(_ item: ListItem) -> DocumentText.ListItem {
        let checked: Bool? = item.checkbox.map { $0 == .checked }
        return .init(checked: checked, blocks: blocks(item.children))
    }

    private static func table(_ t: Table) -> DocumentText.Table {
        let alignments: [DocumentText.Table.Alignment] = t.columnAlignments.map {
            switch $0 {
            case .left: .left
            case .center: .center
            case .right: .right
            case nil: .none
            }
        }
        func cells(_ container: Markup) -> [[Inline]] {
            container.children.compactMap { $0 as? Table.Cell }.map { inlines($0.children) }
        }
        var header = cells(t.head)
        if header.allSatisfy({ $0.plainText.trimmingCharacters(in: .whitespaces).isEmpty }) { header = [] }
        let rows = t.body.children.map(cells)
        return .init(alignments: alignments, header: header, rows: rows)
    }

    /// A paragraph whose lines include an image standing alone on its line: the image becomes
    /// a block of its own, and the lines around it paragraphs of their own (the text puts
    /// figure placeholders on their own lines, often right next to a caption).
    private static func splittingImageLines(_ inlines: [Inline]) -> [Block] {
        var lines: [[Inline]] = [[]]
        for inline in inlines {
            if inline == .softBreak || inline == .lineBreak {
                lines[lines.count - 1].append(inline)
                lines.append([])
            } else {
                lines[lines.count - 1].append(inline)
            }
        }
        func standaloneImage(_ line: [Inline]) -> (String, String)? {
            let content = line.filter { item in
                if item == .softBreak || item == .lineBreak { return false }
                if case .text(let s) = item, s.trimmingCharacters(in: .whitespaces).isEmpty { return false }
                return true
            }
            guard content.count == 1, case .image(let d, let t) = content[0] else { return nil }
            return (d, t)
        }
        guard lines.contains(where: { standaloneImage($0) != nil }) else { return [.paragraph(inlines)] }
        var out: [Block] = []
        var current: [Inline] = []
        func flush() {
            while let last = current.last, last == .softBreak || last == .lineBreak { current.removeLast() }
            if !current.isEmpty { out.append(.paragraph(current)) }
            current = []
        }
        for line in lines {
            if let (d, t) = standaloneImage(line) {
                flush()
                out.append(.image(description: d, target: t))
            } else {
                current += line
            }
        }
        flush()
        return out
    }

    // MARK: Inlines

    private static func inlines(_ children: MarkupChildren, linking: Bool = true) -> [Inline] {
        underlined(children.flatMap(inline), linking: linking)
    }

    private static func inline(_ markup: Markup) -> [Inline] {
        switch markup {
        case let t as Text: return [.text(t.string)]
        case let c as InlineCode: return [.code(c.code)]
        case let e as Emphasis: return [.emphasis(inlines(e.children))]
        case let s as Strong: return [.strong(inlines(s.children))]
        case let s as Strikethrough: return [.strikethrough(inlines(s.children))]
        case let l as Link: return [.link(destination: l.destination ?? "", inlines(l.children, linking: false))]
        case let i as Image: return [.image(description: i.plainText, target: i.source ?? "")]
        case is SoftBreak: return [.softBreak]
        case is LineBreak: return [.lineBreak]
        case let h as InlineHTML: return [.html(h.rawHTML)]
        case let s as SymbolLink: return [.code(s.destination ?? "")]
        default: return markup.children.flatMap(inline)
        }
    }

    /// `<u>` … `</u>` (separate HTML pieces to the parser) around inlines become underline.
    private static func underlined(_ items: [Inline], linking: Bool) -> [Inline] {
        var out: [Inline] = []
        var i = 0
        while i < items.count {
            if case .html(let raw) = items[i], raw.lowercased() == "<u>",
               let close = items[(i + 1)...].firstIndex(where: { if case .html(let r) = $0 { return r.lowercased() == "</u>" }; return false }) {
                out.append(.underline(Array(items[(i + 1)..<close])))
                i = close + 1
            } else {
                out.append(items[i])
                i += 1
            }
        }
        // Text pieces next to each other are one; web addresses in text become links (GitHub's
        // autolinks: "https://…", "www.…").
        var merged: [Inline] = []
        for item in out {
            if case .text(let b) = item, case .text(let a)? = merged.last {
                merged[merged.count - 1] = .text(a + b)
            } else {
                merged.append(item)
            }
        }
        guard linking else { return merged }
        return merged.flatMap { item -> [Inline] in
            guard case .text(let s) = item else { return [item] }
            return autolinked(s)
        }
    }

    private static let addressPattern = try! NSRegularExpression(pattern: #"\b(?:https?://|www\.)[^\s<>]+"#)

    static func autolinked(_ text: String) -> [Inline] {
        let ns = text as NSString
        var out: [Inline] = []
        var location = 0
        for match in addressPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var range = match.range
            // Trailing punctuation belongs to the sentence, as does an unmatched ")".
            while range.length > 0 {
                let last = ns.substring(with: NSRange(location: NSMaxRange(range) - 1, length: 1))
                let address = ns.substring(with: range)
                if ".,:;!?\"'".contains(last) || (last == ")" && address.filter({ $0 == "(" }).count < address.filter({ $0 == ")" }).count) {
                    range.length -= 1
                } else {
                    break
                }
            }
            guard range.length > 4 else { continue }
            if range.location > location { out.append(.text(ns.substring(with: NSRange(location: location, length: range.location - location)))) }
            let address = ns.substring(with: range)
            out.append(.link(destination: address.hasPrefix("www.") ? "http://" + address : address, [.text(address)]))
            location = NSMaxRange(range)
        }
        if location < ns.length { out.append(.text(ns.substring(from: location))) }
        return out.isEmpty ? [.text(text)] : out
    }
}
