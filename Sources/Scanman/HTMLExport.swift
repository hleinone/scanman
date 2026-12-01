import Foundation

/// The website export: the document text as a web page (index.html) next to its images folder.
extension RichExport {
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
        if let id = Markdown.figureID(target: target) { return resolved[id].map { "\(imagesFolderName)/\($0.fileName)" } }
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

    /// A standalone web page; images point at the crops in the images folder. `metadata`
    /// gives the page's title, language and details in its <head>.
    static func html(_ blocks: [DocumentText.Block], resolved: [String: ResolvedFigure], metadata: DocumentMetadata) -> String {
        // The title is the page's title only: the document text has its own heading.
        let body = blocksHTML(blocks, resolved: resolved)
        let title = metadata.title
        let lang = DocumentMetadata.languageCode(metadata.language)
        let details = metadata.htmlMetaTags.map { $0 + "\n" }.joined()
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
}
