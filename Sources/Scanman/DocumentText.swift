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
    /// The pages, in order, when the lines were joined: marker line N is page `pageIDs[N-1]`
    /// even after pages are moved. Nil for a document joined before this was kept (then the
    /// pages' current order).
    var pageIDs: [UUID]? = nil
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

    /// The document text split at its page marker lines into each page's part, by page id:
    /// the text before the first marker is page 1's, the text after marker N is page N's (by
    /// `pageIDs`, the pages in their order when joined). A page whose marker the user deleted
    /// has no part (its text is in the page before it); a marker of a page no longer there
    /// adds its text to the page before it. A paragraph that continues on the next page is
    /// in the part where the joining put it.
    static func pageSlices(of text: String, pageIDs: [UUID]) -> [UUID: String] {
        var slices: [UUID: [String]] = [:]
        var current: UUID? = pageIDs.first
        for line in text.components(separatedBy: "\n") {
            if let number = page(ofMarkerLine: line) {
                if let id = pageIDs[safe: number - 1] {
                    current = id
                    if slices[id] == nil { slices[id] = [] }
                }
                continue
            }
            if let current { slices[current, default: []].append(line) }
        }
        return slices.mapValues { $0.joined(separator: "\n").trimmingCharacters(in: .newlines) }
    }

    /// A document text split into its pages' sections, to add or remove whole pages.
    private struct Sections {
        /// Each section's page and its lines (after its marker line; the first has none).
        var sections: [(id: UUID?, lines: [String])]

        init(_ text: String, pageIDs: [UUID]) {
            sections = [(pageIDs.first, [])]
            for line in text.components(separatedBy: "\n") {
                if let number = page(ofMarkerLine: line) {
                    sections.append((pageIDs[safe: number - 1], []))
                } else {
                    sections[sections.count - 1].lines.append(line)
                }
            }
        }

        /// The text again, markers numbered by `pageIDs` (a marker of no known page keeps its
        /// place without a number change: it's dropped only with its section).
        func text(pageIDs: [UUID]) -> String {
            var lines: [String] = []
            for (index, section) in sections.enumerated() {
                if index > 0 {
                    let number = section.id.flatMap { pageIDs.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                    lines.append(markerLine(page: number))
                }
                lines += section.lines
            }
            return lines.joined(separator: "\n")
        }
    }

    /// The document text with new pages' sections added, each after the section of the page
    /// before it in `pageOrder` (the pages' current order), with a marker; at the start for a
    /// page before all the others. `pageIDs` are the pages in the document (its markers'
    /// numbering), `newPages` the pages to add with their (joined) text. Returns the text and
    /// the document's pages after, with every marker numbered by them.
    static func addingPages(_ newPages: [(id: UUID, text: String)], to text: String, pageIDs: [UUID],
                            pageOrder: [UUID]) -> (text: String, pageIDs: [UUID]) {
        var parsed = Sections(text, pageIDs: pageIDs)
        var ids = pageIDs
        for page in newPages where !ids.contains(page.id) {
            let body = page.text.trimmingCharacters(in: .newlines)
            let lines = ["", body, ""]
            let before = pageOrder.prefix { $0 != page.id }.last { ids.contains($0) }
            if let before, let index = ids.firstIndex(of: before) {
                ids.insert(page.id, at: index + 1)
                // After the last section of that page, or of the page before it in the document.
                let after = parsed.sections.lastIndex { $0.id == before }
                    ?? parsed.sections.lastIndex { s in s.id.map { ids.firstIndex(of: $0) ?? 0 < index } ?? false }
                    ?? 0
                // A blank line closes the section before.
                if parsed.sections[after].lines.last?.isEmpty == false { parsed.sections[after].lines.append("") }
                parsed.sections.insert((page.id, lines), at: after + 1)
            } else {
                // Before every page: it becomes the first section, the old first one gets a marker.
                ids.insert(page.id, at: 0)
                if parsed.sections[0].lines.first?.isEmpty == false { parsed.sections[0].lines.insert("", at: 0) }
                parsed.sections.insert((page.id, [body, ""]), at: 0)
            }
        }
        return (parsed.text(pageIDs: ids), ids)
    }

    /// The document text without the sections (and markers) of `removed` pages, and the
    /// document's pages after, every marker numbered by them.
    static func removingPages(_ removed: Set<UUID>, from text: String, pageIDs: [UUID]) -> (text: String, pageIDs: [UUID]) {
        var parsed = Sections(text, pageIDs: pageIDs)
        parsed.sections.removeAll { $0.id.map(removed.contains) ?? false }
        if parsed.sections.isEmpty { parsed.sections = [(nil, [])] }
        let ids = pageIDs.filter { !removed.contains($0) }
        var result = parsed.text(pageIDs: ids)
        // The new first section's leading blank lines go.
        while result.hasPrefix("\n") { result.removeFirst() }
        return (result, ids)
    }

    /// Where the marker line of page `number` starts (UTF-16 offset); 0 for page 1, nil when
    /// the text has no marker for it.
    static func markerOffset(page number: Int, in text: String) -> Int? {
        if number <= 1 { return 0 }
        var offset = 0
        for line in text.components(separatedBy: "\n") {
            if page(ofMarkerLine: line) == number { return offset }
            offset += (line as NSString).length + 1
        }
        return nil
    }

    /// The document text with page `number`'s part (between its marker and the next one)
    /// replaced by `replacement`, the markers kept; nil when the page has no marker.
    static func replacingPageSlice(page number: Int, in text: String, with replacement: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        let start: Int
        if number <= 1 {
            start = 0
        } else if let marker = lines.firstIndex(where: { page(ofMarkerLine: $0) == number }) {
            start = marker + 1
        } else {
            return nil
        }
        let end = lines[start...].firstIndex { page(ofMarkerLine: $0) != nil } ?? lines.count
        let body = replacement.trimmingCharacters(in: .newlines)
        // A blank line keeps it apart from the marker after it, as joining does.
        var new = body.isEmpty ? [] : body.components(separatedBy: "\n")
        if end < lines.count, !new.isEmpty { new.append("") }
        if start > 0, !new.isEmpty, new.first?.isEmpty == false { new.insert("", at: 0) }
        lines.replaceSubrange(start..<end, with: new)
        return lines.joined(separator: "\n")
    }

    /// Whether joining put the start of a page's own text (`pageText`) at the end of the part
    /// before its marker (`previousPart`): a paragraph continued across the page break, so the
    /// page's part of the document doesn't start where its own text does. Compared by letters
    /// and digits only, so joined lines and hyphenation don't matter.
    static func paragraphContinuesFromPrevious(pageText: String, previousPart: String) -> Bool {
        func letters(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let start = letters(pageText.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "")
        guard start.count >= 8 else { return false }
        let lastParagraph = previousPart.components(separatedBy: "\n\n").last { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        return letters(lastParagraph).contains(String(start.prefix(24)))
    }

    /// The text around page `number`'s marker to check: from the start of the last paragraph
    /// before it to the end of the first paragraph after it (UTF-16 range), or nil.
    static func boundaryRange(page number: Int, in text: String) -> NSRange? {
        guard number > 1, let marker = markerOffset(page: number, in: text) else { return nil }
        let ns = text as NSString
        let before = ns.substring(to: marker).trimmingCharacters(in: .newlines)
        let paragraphStart = (before as NSString).range(of: "\n\n", options: .backwards)
        let start = paragraphStart.location == NSNotFound ? 0 : NSMaxRange(paragraphStart)
        let markerLine = ns.lineRange(for: NSRange(location: marker, length: 0))
        var location = NSMaxRange(markerLine)
        // Past blank lines, then to the end of the paragraph.
        while location < ns.length, ns.character(at: location) == 0x0A { location += 1 }
        let rest = ns.range(of: "\n\n", options: [], range: NSRange(location: location, length: ns.length - location))
        let end = rest.location == NSNotFound ? ns.length : rest.location
        return NSRange(location: start, length: max(end - start, 0))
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
