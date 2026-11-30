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

    /// Where source page `number` (1-based) starts, between blocks; the rest is the text's
    /// Markdown, parsed as CommonMark with GitHub's extensions (`MarkdownBlocks`).
    /// Without `markPageBreaks` (the exports made from the text), the page marker lines are
    /// left out altogether and the text flows over the page boundaries.
    static func blocks(of text: String, markPageBreaks: Bool) -> [Block] {
        markPageBreaks ? sourcedBlocks(of: text, markPageBreaks: true).map(\.block)
                       : MarkdownBlocks.parse(removingPageMarkers(text))
    }

    /// The text without its page marker lines, as if they had never been there: no blank
    /// line is left in their place, and a paragraph cut by one flows on.
    static func removingPageMarkers(_ text: String) -> String {
        var out: [String] = []
        let lines = text.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            guard page(ofMarkerLine: line) == nil else { continue }
            // A blank line after a marker whose line before it was blank too would double it.
            let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if blank, index > 0, page(ofMarkerLine: lines[index - 1]) != nil,
               out.last.map({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? true {
                continue
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    /// `blocks(of:markPageBreaks:)` with the range of `text` (UTF-16, as in `NSString`) each
    /// block was made from: its lines, without the last line break. The preview uses them to
    /// keep its place in step with the Markdown.
    static func sourcedBlocks(of text: String, markPageBreaks: Bool) -> [(block: Block, source: NSRange)] {
        let lines = text.components(separatedBy: "\n")
        var starts: [Int] = []
        var location = 0
        for line in lines {
            starts.append(location)
            location += (line as NSString).length + 1
        }
        func range(_ first: Int, _ last: Int) -> NSRange {
            let last = min(max(last, first), lines.count - 1)
            return NSRange(location: starts[first], length: starts[last] + (lines[last] as NSString).length - starts[first])
        }
        var blocks: [(block: Block, source: NSRange)] = []
        var segment: [String] = []
        var segmentStart = 0
        func flush() {
            if !segment.isEmpty {
                for (block, span) in MarkdownBlocks.parseWithLines(segment.joined(separator: "\n")) {
                    blocks.append((block, range(segmentStart + span.lowerBound, segmentStart + span.upperBound)))
                }
            }
            segment = []
        }
        for (index, line) in lines.enumerated() {
            if let page = page(ofMarkerLine: line) {
                flush()
                if markPageBreaks { blocks.append((.pageMarker(page), range(index, index))) }
            } else {
                if segment.isEmpty { segmentStart = index }
                segment.append(line)
            }
        }
        flush()
        return blocks
    }
}
