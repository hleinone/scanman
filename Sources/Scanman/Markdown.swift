import Foundation

/// The Markdown the text is written in: headings, list items, emphasis and image tags that
/// stand on their own line (`![description](figure:ID)`). Plain text is valid Markdown,
/// so text from before is unchanged. Pure, unit tested.
enum Markdown {
    /// Image targets that point at a figure on a page, resolved to files only on export.
    static let figureScheme = "figure:"

    /// "# Title" → 1 … "###### Title" → 6.
    static func headingLevel(_ line: String) -> Int? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        return rest.isEmpty || rest.first == " " ? hashes : nil
    }

    /// The heading's text without the hashes.
    static func headingText(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces).drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
    }

    /// "- item", "* item", "+ item", "• item", "– item", "1. item", "2) item".
    static func isListItem(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces)
            .range(of: #"^([-–•*+]|\d{1,3}[.)])\s"#, options: .regularExpression) != nil
    }

    /// An image on its own line: `![description](target)`.
    static func image(inLine line: String) -> (description: String, target: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let match = trimmed.wholeMatch(of: #/!\[(?<alt>[^\]]*)\]\((?<target>[^)\s]+)\)/#) else { return nil }
        return (String(match.alt), String(match.target))
    }

    static func isImageLine(_ line: String) -> Bool { image(inLine: line) != nil }

    /// The figure id of an image target (`figure:ID`), if it is one.
    static func figureID(target: String) -> String? {
        guard target.hasPrefix(figureScheme) else { return nil }
        let id = target.dropFirst(figureScheme.count)
        return id.isEmpty ? nil : String(id)
    }

    /// The figure id of an image tag line (`![…](figure:ID)`), if it is one.
    static func figureID(inLine line: String) -> String? {
        image(inLine: line).flatMap { figureID(target: $0.target) }
    }

    // MARK: Image tags

    /// The image tag line for a figure.
    static func tag(id: String, description: String) -> String {
        let alt = description.replacingOccurrences(of: "]", with: ")").replacingOccurrences(of: "\n", with: " ")
        return "![\(alt)](\(figureScheme)\(id))"
    }

    /// The figure ids of the image tags in `text`.
    static func tagIDs(in text: String) -> Set<String> {
        Set(text.components(separatedBy: "\n").compactMap(figureID(inLine:)))
    }

    /// Whether `text` has an image tag for figure `id`.
    static func hasTag(_ id: String, in text: String) -> Bool {
        text.components(separatedBy: "\n").contains { figureID(inLine: $0) == id }
    }

    /// `text` without the image tag lines of figure `id`.
    static func removingTags(_ id: String, from text: String) -> String {
        text.components(separatedBy: "\n").filter { figureID(inLine: $0) != id }.joined(separator: "\n")
    }

    /// `lines` with `line` inserted before line `index` (or at the end), as text.
    static func inserting(_ line: String, at index: Int, into lines: [String]) -> String {
        var lines = lines
        lines.insert(line, at: min(max(index, 0), lines.count))
        return lines.joined(separator: "\n")
    }

    // MARK: Blocks

    /// A line that stands as a block of its own: a heading or an image. Never joined with
    /// the lines around it.
    static func isStandalone(_ line: String) -> Bool {
        headingLevel(line) != nil || isImageLine(line)
    }

    /// A row of a pipe table: "| a | b |".
    static func isTableLine(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count >= 2 && t.hasPrefix("|") && t.hasSuffix("|")
    }

    /// A pipe table's separator row: "| --- | :---: |".
    static func isTableSeparator(_ line: String) -> Bool {
        guard isTableLine(line) else { return false }
        let cells = tableCells(line)
        return !cells.isEmpty && cells.allSatisfy { $0.range(of: #"^:?-{3,}:?$"#, options: .regularExpression) != nil }
    }

    /// A pipe-table row's cells, trimmed, with escaped pipes unescaped.
    static func tableCells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in t {
            if escaped { current.append(ch); escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "|" { cells.append(current.trimmingCharacters(in: .whitespaces)); current = "" } else { current.append(ch) }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// A one-line summary of Markdown text for lists: no image tags or table rules,
    /// table cells as plain words, and no heading hashes or emphasis marks.
    static func plainSnippet(_ text: String) -> String {
        text.components(separatedBy: "\n").compactMap { line -> String? in
            if isImageLine(line) || isTableSeparator(line) { return nil }
            if isTableLine(line) { return tableCells(line).filter { !$0.isEmpty }.joined(separator: " ") }
            if headingLevel(line) != nil { return headingText(line) }
            return line
        }
        .map { $0.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "<u>", with: "").replacingOccurrences(of: "</u>", with: "") }
        .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        .joined(separator: " ")
    }
}
