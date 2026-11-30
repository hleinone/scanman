import Foundation

/// A page's Markdown as plain text, for the invisible text layer of the PDF of the scans:
/// what a reader sees, without Markdown syntax. Made from the shared document model
/// (`DocumentText.blocks`), so it reads the Markdown as the preview and exports do. Pure,
/// unit tested.
enum PlainText {
    static func of(markdown: String) -> String {
        // Page markers are left out (a page's own text has none, but never let one through).
        let blocks = DocumentText.blocks(of: markdown, markPageBreaks: false)
        return blocks.compactMap(block).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func block(_ block: DocumentText.Block) -> String? {
        switch block {
        case .paragraph(let inlines), .heading(_, let inlines):
            return text(inlines)
        case .quote(let inner):
            return inner.compactMap(Self.block).filter { !$0.isEmpty }.joined(separator: "\n\n")
        case .list(let list):
            return list.items.enumerated().map { index, item in
                let marker = list.ordered ? "\(list.start + index)." : "•"
                let content = item.blocks.compactMap(Self.block).filter { !$0.isEmpty }.joined(separator: "\n")
                return marker + " " + content
            }.joined(separator: "\n")
        case .code(_, let code):
            return code
        case .table(let table):
            let rows = (table.header.isEmpty ? [] : [table.header]) + table.rows
            return rows.map { row in row.map { text($0) }.joined(separator: "\t") }
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .joined(separator: "\n")
        case .html(let raw):
            return withoutTags(raw)
        case .image, .rule, .pageMarker:
            return nil
        }
    }

    private static func text(_ inlines: [DocumentText.Inline]) -> String {
        inlines.map { inline -> String in
            switch inline {
            case .text(let s), .code(let s): return s
            case .html(let s): return withoutTags(s)
            case .emphasis(let c), .strong(let c), .strikethrough(let c), .underline(let c), .link(_, let c): return text(c)
            case .image: return ""
            case .softBreak, .lineBreak: return "\n"
            }
        }.joined()
            // A dropped image leaves the spaces around it.
            .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func withoutTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
