import Foundation
import CryptoKit

/// The set's text as one document, made by joining lines over all pages. Saved in the set's
/// manifest with a fingerprint of the page texts it was made from, so the app can tell when
/// pages have changed since.
struct JoinedDocument: Codable, Equatable {
    /// Paragraphs separated by blank lines, with page marker lines (`DocumentText.markerLine`).
    var text: String
    /// `DocumentText.fingerprint` of the pages when the lines were joined.
    var fingerprint: String
    var joinedAt: Date = Date()
    /// True once the user has edited the joined text, so joining again would lose something.
    var edited: Bool = false
}

/// Page markers and helpers for the joined document text. Pure, unit tested.
enum DocumentText {
    /// Starts a page marker line. A private-use character, so it never appears in real text;
    /// the editor shows the line as "— Page 4 —".
    static let markerPrefix: Character = "\u{E000}"

    /// The marker line for the start of source page `page` (1-based), e.g. "\u{E000}4".
    static func markerLine(page: Int) -> String { "\(markerPrefix)\(page)" }

    /// The page number if `line` is a marker line.
    static func page(ofMarkerLine line: String) -> Int? {
        guard line.first == markerPrefix else { return nil }
        return Int(line.dropFirst().filter(\.isNumber))
    }

    /// The pages' texts one after another, line by line, with a marker line before each page
    /// after the first.
    static func combine(pages: [String]) -> String {
        pages.enumerated().map { index, text in
            index == 0 ? text : markerLine(page: index + 1) + "\n" + text
        }.joined(separator: "\n")
    }

    /// Fingerprint of the page texts and their order, to notice changes after joining.
    static func fingerprint(pages: [(id: UUID, text: String)]) -> String {
        var hasher = SHA256()
        for page in pages {
            hasher.update(data: Data(page.id.uuidString.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: Data(page.text.utf8))
            hasher.update(data: Data([0]))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Pieces of a document text for exporting.
    enum Block: Equatable {
        /// A paragraph; "\n" inside it is a line break kept from the text.
        case paragraph(String)
        /// Where source page `number` (1-based) starts.
        case pageMarker(Int)
        /// A Markdown heading, level 1...6, without the hashes.
        case heading(level: Int, text: String)
        /// A list item as written, marker included ("- omenat", "2. toinen").
        case listItem(String)
        /// An image placeholder: its description and target (`figure:ID` or a path).
        case image(description: String, target: String)
        /// A Markdown pipe table: its rows of cells, the first one the header if `hasHeader`.
        case table(rows: [[String]], hasHeader: Bool)
    }

    /// Paragraphs (split at blank lines and marker lines), Markdown headings, list items and
    /// images, and page markers.
    static func blocks(of text: String, markPageBreaks: Bool) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var tableLines: [String] = []
        func endTable() {
            guard !tableLines.isEmpty else { return }
            // "| head |" + "| --- |" + rows; an empty header row means there's no header.
            var rows = tableLines.filter { !Markdown.isTableSeparator($0) }.map(Markdown.tableCells)
            let separated = tableLines.count >= 2 && Markdown.isTableSeparator(tableLines[1])
            var hasHeader = separated
            if separated, rows.first?.allSatisfy(\.isEmpty) == true { rows.removeFirst(); hasHeader = false }
            blocks.append(.table(rows: rows, hasHeader: hasHeader))
            tableLines = []
        }
        func endParagraph() {
            endTable()
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        for raw in text.components(separatedBy: "\n") {
            if let page = page(ofMarkerLine: raw) {
                endParagraph()
                if markPageBreaks { blocks.append(.pageMarker(page)) }
                continue
            }
            let line = raw.trimmingCharacters(in: .whitespaces)
            if Markdown.isTableLine(line) {
                if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
                tableLines.append(line)
                continue
            }
            endTable()
            if line.isEmpty {
                endParagraph()
            } else if let level = Markdown.headingLevel(line) {
                endParagraph()
                blocks.append(.heading(level: level, text: Markdown.headingText(line)))
            } else if let image = Markdown.image(inLine: line) {
                endParagraph()
                blocks.append(.image(description: image.description, target: image.target))
            } else if Markdown.isListItem(line) {
                endParagraph()
                blocks.append(.listItem(line))
            } else {
                paragraph.append(line)
            }
        }
        endParagraph()
        return blocks
    }

    /// Plain text for the .txt export: markers become "--- Page 4 ---" lines.
    static func plainText(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            page(ofMarkerLine: line).map { String(localized: "--- Page \($0) ---") } ?? line
        }.joined(separator: "\n") + "\n"
    }
}
