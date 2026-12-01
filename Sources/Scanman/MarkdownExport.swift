import Foundation

/// The Markdown export: the document text as a Markdown file next to its images folder.
extension RichExport {
    /// The Markdown file's text: the document text as written, with image tags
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
            // An image tag line whose image can't be cut out is left out.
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
}
