import Foundation

/// The Markdown the text is written in: headings, list items, emphasis and image placeholders
/// that stand on their own line (`![description](figure:ID)`). Plain text is valid Markdown,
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

    /// The figure id of a placeholder line (`![…](figure:ID)`), if it is one.
    static func figureID(inLine line: String) -> String? {
        guard let target = image(inLine: line)?.target, target.hasPrefix(figureScheme) else { return nil }
        let id = target.dropFirst(figureScheme.count)
        return id.isEmpty ? nil : String(id)
    }

    /// The placeholder line for a figure.
    static func placeholder(id: String, description: String) -> String {
        let alt = description.replacingOccurrences(of: "]", with: ")").replacingOccurrences(of: "\n", with: " ")
        return "![\(alt)](\(figureScheme)\(id))"
    }

    /// A line that stands as a block of its own: a heading or an image. Never joined with
    /// the lines around it.
    static func isStandalone(_ line: String) -> Bool {
        headingLevel(line) != nil || isImageLine(line)
    }

    /// A list item's marker and text: ("•", "omenat") for "- omenat", ("2.", "toinen") for
    /// "2. toinen". Bullets become "•".
    static func listParts(_ line: String) -> (marker: String, text: String, ordered: Bool) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let match = trimmed.firstMatch(of: #/^(?<marker>[-–•*+]|\d{1,3}[.)])\s+/#) else { return ("•", trimmed, false) }
        let marker = String(match.marker)
        let text = String(trimmed[match.range.upperBound...])
        let ordered = marker.first?.isNumber == true
        return (ordered ? marker : "•", text, ordered)
    }
}
